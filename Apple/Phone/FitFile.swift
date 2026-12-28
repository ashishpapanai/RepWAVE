import Foundation

/// The workout as a Garmin FIT file. Strava fills its own exercise log (exercises, sets, reps, weight,
/// muscle map) from the "set" records in a FIT file; a .tcx has no place for them.
/// FitExercises.json maps catalog names to FIT's exercise category and the closest exercise in it. It only uses
/// FIT's original exercise numbers: Strava shows ones Garmin added later (such as row 36, "row") as unknown.
struct FitFile {
    enum Kind: UInt8 {
        case enumeration = 0x00, uint8 = 0x02, uint16 = 0x84, uint32 = 0x86, uint32z = 0x8C
        var size: Int { switch self { case .enumeration, .uint8: 1; case .uint16: 2; case .uint32, .uint32z: 4 } }
        var invalid: UInt32 { switch self { case .enumeration, .uint8: 0xFF; case .uint16: 0xFFFF; case .uint32: 0xFFFF_FFFF; case .uint32z: 0 } }
    }
    struct Field { let number: UInt8, kind: Kind, value: Double?
        init(_ number: UInt8, _ kind: Kind, _ value: Double?) { self.number = number; self.kind = kind; self.value = value }
        init(_ number: UInt8, _ kind: Kind, _ value: Int) { self.init(number, kind, Double(value)) }
    }

    private var body = Data()
    private var layouts: [String] = []

    /// One record. Its layout is defined the first time it is used (this file needs fewer than 16).
    mutating func add(_ message: UInt16, _ fields: [Field]) {
        let layout = "\(message):" + fields.map { "\($0.number)/\($0.kind.rawValue)" }.joined(separator: ",")
        let local: Int
        if let i = layouts.firstIndex(of: layout) { local = i } else {
            local = layouts.count
            precondition(local < 16)
            layouts.append(layout)
            body.append(contentsOf: [0x40 | UInt8(local), 0, 0])
            put(UInt32(message), 2)
            body.append(UInt8(fields.count))
            for f in fields { body.append(contentsOf: [f.number, UInt8(f.kind.size), f.kind.rawValue]) }
        }
        body.append(UInt8(local))
        for f in fields {
            let v = f.value.map { $0.rounded() }
            put(v.flatMap { $0 >= 0 && $0 < Double(f.kind.invalid == 0 ? UInt32.max : f.kind.invalid) ? UInt32($0) : nil } ?? f.kind.invalid, f.kind.size)
        }
    }
    private mutating func put(_ v: UInt32, _ size: Int) { for i in 0..<size { body.append(UInt8(truncatingIfNeeded: v >> (8 * UInt32(i)))) } }

    var data: Data {
        func le(_ v: UInt32, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * UInt32($0))) } }
        var out = Data([14, 0x10] + le(2132, 2) + le(UInt32(body.count), 4) + Array(".FIT".utf8))
        out.append(contentsOf: le(UInt32(Self.crc(out)), 2))
        out.append(body)
        out.append(contentsOf: le(UInt32(Self.crc(out)), 2))
        return out
    }
    static func crc(_ data: Data) -> UInt16 {
        var c: UInt16 = 0
        for b in data { c ^= UInt16(b); for _ in 0..<8 { c = c & 1 == 1 ? (c >> 1) ^ 0xA001 : c >> 1 } }
        return c
    }
    /// Seconds since FIT's epoch, 31 December 1989 UTC.
    static func time(_ d: Date) -> Double { (d.timeIntervalSince1970 - 631_065_600).rounded() }

    // MARK: Exercises

    static let exercises: [String: [Int]] = {
        guard let url = Bundle.main.url(forResource: "FitExercises", withExtension: "json"), let d = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [Int]].self, from: d)) ?? [:]
    }()
    /// [category, exercise], or nil when nothing fits (Strava shows it as unknown).
    static func exercise(_ name: String) -> [Int]? {
        if let e = exercises[name] { return e }
        let said = words(name)
        if let e = common.first(where: { said.isSuperset(of: $0.0) && ($0.2 || said.count == $0.0.count) }) { return e.1 }
        if let lift = Lift.find(name), let e = exercises[lift.name] { return e }
        return closest(name)
    }

    /// Your own names ("Incline DB press machine"): the catalog exercise that shares the most words, as long as the
    /// movement itself (curl, row, press…) is one of them.
    static func closest(_ name: String) -> [Int]? {
        let mine = words(name), moves = mine.intersection(movements)
        guard !moves.isEmpty else { return nil }
        var best: (score: Double, name: String)?
        for other in exercises.keys {
            let theirs = words(other)
            guard !theirs.isDisjoint(with: moves) else { continue }
            let shared = theirs.intersection(mine)
            let score = Double(shared.count) + Double(shared.intersection(moves).count) - 0.3 * Double(theirs.count - shared.count)
            if best == nil || score > best!.score || (score == best!.score && other < best!.name) { best = (score, other) }
        }
        return best.flatMap { exercises[$0.name] }
    }
    /// Everyday names that are too general for the catalog, or missing from it. true: extra words are fine.
    private static let common: [(Set<String>, [Int], Bool)] = [
        (["bench", "press"], [0, 1], false), (["bicep", "curl"], [7, 37], false), (["curl"], [7, 37], false),
        (["shoulder", "press"], [24, 15], false), (["overhead", "press"], [24, 14], false), (["overhead", "shoulder", "press"], [24, 14], false),
        (["row"], [23, 2], false), (["squat"], [28, 6], false), (["deadlift"], [8, 0], false), (["fly"], [9, 2], false), (["chest", "fly"], [9, 2], false),
        (["pec", "dec"], [9, 0], true), (["pec", "fly"], [9, 0], true), (["butterfly", "fly"], [9, 0], false), (["machine", "fly"], [9, 0], true),
        (["hip", "thrust"], [10, 1], true), (["nordic"], [15, 0], true), (["chest", "supported", "row"], [23, 19], true),
    ]
    private static let movements: Set<String> = ["curl", "row", "press", "squat", "deadlift", "raise", "fly", "pulldown", "pullup", "chinup", "pushup", "dip", "lunge",
        "extension", "crunch", "situp", "plank", "shrug", "pushdown", "kickback", "pullover", "thrust", "bridge", "swing", "clean", "snatch", "jerk", "twist", "stepup",
        "crossover", "adduction", "abduction", "thruster", "carry", "walk", "neck"]
    static func words(_ name: String) -> Set<String> {
        var s = " " + name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined() + " "
        for (a, b) in [(" ohp ", " overhead shoulder press "), (" rdl ", " romanian deadlift "), (" db ", " dumbbell "), (" bb ", " barbell "), (" kb ", " kettlebell "), (" pec deck ", " butterfly fly "),
                       (" lat pull ", " lat pulldown "), (" pull down", " pulldown"), (" push down", " pushdown"), (" pull up", " pullup"), (" chin up", " chinup"), (" push up", " pushup"),
                       (" sit up", " situp"), (" step up", " stepup"), (" cross over", " crossover"), (" dead lift", " deadlift")] { s = s.replacingOccurrences(of: a, with: b) }
        let same = ["flye": "fly", "flyes": "fly", "flies": "fly", "flys": "fly", "biceps": "bicep", "triceps": "tricep", "presses": "press", "crunches": "crunch", "press": "press"]
        return Set(s.split(separator: " ").map { w in
            let w = String(w)
            return same[w] ?? (w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : w)
        })
    }
}

extension WorkoutSession {
    func fit(calories: WorkoutCalories? = nil) -> Data {
        var f = FitFile()
        let t0 = FitFile.time(start)
        // A set runs from its timestamp for about 3 s a rep, but never into the next one. Sets logged
        // together by hand (same minute) are laid end to end.
        var spans: [(set: Entry, from: Double, to: Double)] = [], cursor = t0
        for (i, s) in sets.enumerated() {
            let from = max(FitFile.time(s.timestamp), cursor)
            var length = min(120, max(15, Double(s.reps) * 3))
            if i + 1 < sets.count { let gap = FitFile.time(sets[i + 1].timestamp) - from; if gap >= 5 { length = min(length, gap) } }
            spans.append((s, from, from + length)); cursor = from + length
        }
        let t1 = max(FitFile.time(end), cursor, t0 + 60), ms = (t1 - t0) * 1000
        let beats = sets.compactMap(\.hr_avg), avg = beats.isEmpty ? nil : beats.reduce(0, +) / Double(beats.count)
        let peak = (sets.compactMap(\.hr_max) + beats).max()
        let kcal = calories.map { Double($0.kcal) }

        f.add(0, [.init(0, .enumeration, 4), .init(1, .uint16, 255), .init(2, .uint16, 0), .init(3, .uint32z, t0), .init(4, .uint32, t0)])   // file_id: activity
        f.add(49, [.init(0, .uint16, 100)])   // file_creator: version 1.00
        f.add(21, [.init(253, .uint32, t0), .init(0, .enumeration, 0), .init(1, .enumeration, 0)])   // timer start
        // No "record" messages: with sets Strava doesn't need any, but a handful (heart rate once per set)
        // makes it read the file as a sensor recording and refuse it: "too few data points".
        f.add(23, [.init(253, .uint32, t0), .init(0, .uint8, 0), .init(2, .uint16, 255), .init(3, .uint32z, t0), .init(4, .uint16, 0), .init(5, .uint16, 100)])   // device_info
        var index = 0, last: Double?
        func set(_ from: Double, _ to: Double, _ e: Entry?) {
            let ex = e.flatMap { FitFile.exercise($0.exercise) }
            f.add(225, [.init(254, .uint32, to), .init(0, .uint32, (to - from) * 1000), .init(3, .uint16, e.map { Double($0.reps) }),
                        .init(4, .uint16, e.map { $0.weight_kg * 16 }), .init(5, .uint8, e == nil ? 0 : 1), .init(6, .uint32, from),
                        .init(7, .uint16, e.map { _ in Double(ex?.first ?? 65534) }), .init(8, .uint16, ex.flatMap { $0.count > 1 ? Double($0[1]) : nil }),
                        .init(9, .uint16, e.map { _ in 1 }), .init(10, .uint16, index)])
            index += 1
        }
        for s in spans {
            if let last, s.from - last >= 1 { set(last, s.from, nil) }   // rest
            set(s.from, s.to, s.set)
            last = s.to
        }
        f.add(21, [.init(253, .uint32, t1), .init(0, .enumeration, 0), .init(1, .enumeration, 4)])   // timer stop
        f.add(19, [.init(254, .uint16, 0), .init(253, .uint32, t1), .init(0, .enumeration, 9), .init(1, .enumeration, 1), .init(2, .uint32, t0),
                   .init(7, .uint32, ms), .init(8, .uint32, ms), .init(11, .uint16, kcal), .init(15, .uint8, avg), .init(16, .uint8, peak),
                   .init(25, .enumeration, 10), .init(39, .enumeration, 20)])   // lap: training, strength
        f.add(18, [.init(254, .uint16, 0), .init(253, .uint32, t1), .init(0, .enumeration, 8), .init(1, .enumeration, 1), .init(2, .uint32, t0),
                   .init(5, .enumeration, 10), .init(6, .enumeration, 20), .init(7, .uint32, ms), .init(8, .uint32, ms), .init(11, .uint16, kcal),
                   .init(16, .uint8, avg), .init(17, .uint8, peak), .init(25, .uint16, 0), .init(26, .uint16, 1)])   // session
        f.add(34, [.init(253, .uint32, t1), .init(0, .uint32, ms), .init(1, .uint16, 1), .init(2, .enumeration, 0), .init(3, .enumeration, 26),
                   .init(4, .enumeration, 1), .init(5, .uint32, t1 + Double(TimeZone.current.secondsFromGMT(for: start)))])   // activity
        return f.data
    }

    /// The FIT file in a temporary place, for the share sheet.
    func fitFile(calories: WorkoutCalories? = nil) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RepWave \(day.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())).fit")
        return (try? fit(calories: calories).write(to: url, options: .atomic)) != nil ? url : nil
    }
}
