import Foundation

/// Session building and swaps, shared by every engine (Apple Intelligence, Qwen, Claude, GPT).
/// The model picks numbers that index a shortlist of real catalog exercises; code only builds the
/// shortlist from the equipment you have and checks the answer. Mirrors web/ai-plan.js.
enum Planner {
    static let reps = [5, 6, 8, 10, 12, 15, 20]
    static let sets = [2, 3, 4]
    static let gear: [(label: String, values: [String])] = [("Bodyweight", ["body only"]), ("Dumbbells", ["dumbbell"]), ("Bands", ["bands"]),
        ("Kettlebells", ["kettlebells"]), ("Barbell", ["barbell", "e-z curl bar"]), ("Cable", ["cable"]), ("Machines", ["machine"])]

    struct Item: Identifiable, Equatable {
        let id = UUID()
        var lift: Lift
        var sets: Int
        var reps: Int
        /// Rest after each set (seconds, nil = usual), warm-up sets before it, and superset group.
        var rest: Int? = nil
        var warmup = 0
        var group: Int? = nil
        static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.lift.name == b.lift.name && a.rest == b.rest && a.warmup == b.warmup && a.group == b.group }
    }

    static func slots(_ minutes: Int) -> Int { [20: 3, 30: 4, 45: 5, 60: 6][minutes] ?? max(2, min(8, minutes / 8)) }
    static func minutes(_ items: [Item]) -> Double { items.reduce(0) { $0 + 1 + Double($1.sets) * ($1.reps <= 6 ? 2.6 : 2) } }
    private static func gearName(_ e: String) -> String { e == "body only" ? "bodyweight" : e }
    private static func line(_ l: Lift, _ i: Int) -> String { "\(i + 1). \(l.name) (\(l.primaryMuscles.first ?? ""); \(gearName(l.equipment)))" }

    /// Spread across muscles, up to `size`, beginner and sensor-countable first.
    static func shortlist(_ all: [Lift], gear: Set<String>, request: String, size: Int) -> [Lift] {
        let words = request.lowercased()
        let named = Set(all.flatMap(\.primaryMuscles)).filter { m in
            ([m] + (synonyms[m] ?? [])).contains { words.contains($0) }
        }
        let ok = all.filter { gear.contains($0.equipment) && $0.level != "expert" && !$0.primaryMuscles.isEmpty
            && (named.isEmpty || named.contains($0.primaryMuscles[0])) }
        var by: [String: [Lift]] = [:]
        for l in ok { by[l.primaryMuscles[0], default: []].append(l) }
        for (m, list) in by {
            by[m] = list.map { l in (Double(l.profile != "manual" ? 2 : 0) + (l.level == "beginner" ? 1 : 0) + Double.random(in: 0..<1.5), l) }
                .sorted { $0.0 > $1.0 }.map(\.1)
        }
        var out: [Lift] = [], round = 0
        let muscles = by.keys.sorted()
        while out.count < size {
            var added = false
            for m in muscles { if let l = by[m]?[safe: round], out.count < size { out.append(l); added = true } }
            if !added { break }
            round += 1
        }
        return out
    }

    static func planPrompt(_ request: String, _ pool: [Lift], minutes: Int) -> (system: String, user: String) {
        let n = slots(minutes)
        let system = "You are a strength coach. Build one workout from the numbered exercises only. Pick \(n - 1) to \(n) exercises that match the request, big compound lifts first, no two the same. Give each sets (2-4) and reps (5-20): fewer reps for heavy compound lifts, more for small muscles. Reply with JSON only, for example {\"items\":[{\"n\":7,\"sets\":4,\"reps\":6},{\"n\":2,\"sets\":3,\"reps\":10},{\"n\":12,\"sets\":3,\"reps\":15}]}."
        let user = "Request: \(request.isEmpty ? "a balanced full-body workout" : request)\nTime: \(minutes) minutes\nExercises:\n" +
            pool.enumerated().map { line($1, $0) }.joined(separator: "\n")
        return (system, user)
    }

    static func numbers(_ n: Int) -> String { (1...max(1, n)).map { "\"\($0)\"" }.joined(separator: " | ") }

    static func planGrammar(_ n: Int, max: Int) -> String {
        var tail = ""
        for _ in 1..<Swift.max(1, max) { tail = "(\",\" item \(tail))?" }
        return """
        root ::= "{\\"items\\":[" item \(tail) "]}"
        item ::= "{\\"n\\":" num ",\\"sets\\":" sets ",\\"reps\\":" reps "}"
        num ::= \(numbers(n))
        sets ::= \(sets.map { "\"\($0)\"" }.joined(separator: " | "))
        reps ::= \(reps.map { "\"\($0)\"" }.joined(separator: " | "))
        """
    }

    struct RawItem: Decodable { let n: Int; let sets: Int; let reps: Int }
    struct RawPlan: Decodable { let items: [RawItem] }

    static func parsePlan(_ raw: [RawItem], _ pool: [Lift], minutes: Int) throws -> [Item] {
        var seen = Set<String>(), items: [Item] = []
        for r in raw where pool.indices.contains(r.n - 1) && sets.contains(r.sets) && reps.contains(r.reps) {
            let l = pool[r.n - 1]
            if seen.insert(l.name).inserted { items.append(Item(lift: l, sets: r.sets, reps: r.reps)) }
        }
        guard !items.isEmpty else { throw Problem("The model picked no usable exercises. Try again.") }
        while items.count > 1 && Planner.minutes(items) > Double(minutes) * 1.15 { items.removeLast() }
        return items
    }

    static func parsePlan(json text: String, _ pool: [Lift], minutes: Int) throws -> [Item] {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let plan = try? JSONDecoder().decode(RawPlan.self, from: Data(text[start...end].utf8)) else {
            throw Problem("The model gave an incomplete plan. Try again.")
        }
        return try parsePlan(plan.items, pool, minutes: minutes)
    }

    static func swapOptions(_ lift: Lift, gear: Set<String>, size: Int = 12) -> [Lift] {
        guard let m = lift.primaryMuscles.first else { return [] }
        let alt = Set(lift.alternatives)
        return Lift.all.filter { $0.name != lift.name && $0.primaryMuscles.first == m && $0.level != "expert" }
            .map { l -> (Double, Lift) in
                (Double(alt.contains(l.name) ? 3 : 0) + Double(gear.contains(l.equipment) ? 4 : 0) + (l.equipment == lift.equipment ? 1 : 0)
                 + 0.5 * Double(Set(l.secondaryMuscles).intersection(lift.secondaryMuscles).count) + (l.level == "beginner" ? 0.3 : 0), l)
            }
            .sorted { $0.0 > $1.0 }.prefix(size).map(\.1)
    }

    static func swapPrompt(_ reason: String, _ lift: Lift, _ options: [Lift]) -> (system: String, user: String) {
        ("You are a strength coach. Choose the 3 best replacement exercises from the numbered list for the reason given. Reply with three different numbers, best first.",
         "Replace: \(lift.name) (\(lift.primaryMuscles.first ?? ""); \(gearName(lift.equipment)))\nReason: \(reason.isEmpty ? "I want a different exercise" : reason)\nOptions:\n" +
            options.enumerated().map { line($1, $0) }.joined(separator: "\n"))
    }
    static func swapGrammar(_ n: Int) -> String { "root ::= num \",\" num \",\" num\nnum ::= \(numbers(n))" }
    static func pick(_ numbers: [Int], _ options: [Lift]) -> [Lift] {
        var out: [Lift] = []
        for n in numbers where options.indices.contains(n - 1) && !out.contains(where: { $0.name == options[n - 1].name }) { out.append(options[n - 1]) }
        return Array(out.prefix(3))
    }


    // MARK: Smart plan (no AI): best catalog exercise per chosen muscle. Mirrors plan() in web/app.js.
    static let groups: [(String, [(String, String)])] = [
        ("Push", [("chest", "Chest"), ("shoulders", "Shoulders"), ("triceps", "Triceps")]),
        ("Pull", [("lats", "Lats"), ("middle back", "Middle back"), ("traps", "Traps"), ("biceps", "Biceps"), ("forearms", "Forearms")]),
        ("Legs", [("quadriceps", "Quads"), ("hamstrings", "Hamstrings"), ("glutes", "Glutes"), ("calves", "Calves"), ("adductors", "Adductors"), ("abductors", "Abductors")]),
        ("Core", [("abdominals", "Abs"), ("lower back", "Lower back")])]
    static let order = groups.flatMap { $0.1.map(\.0) }
    static let presets: [(String, [String])] = [
        ("Full body", ["quadriceps", "chest", "lats", "shoulders", "hamstrings", "middle back", "biceps", "triceps"]),
        ("Upper", ["chest", "lats", "shoulders", "middle back", "biceps", "triceps"]),
        ("Lower", ["quadriceps", "hamstrings", "glutes", "calves", "adductors"]),
        ("Push", ["chest", "shoulders", "triceps"]), ("Pull", ["lats", "middle back", "biceps", "traps", "forearms"]),
        ("Arms", ["biceps", "triceps", "forearms"]), ("Core", ["abdominals", "lower back"])]

    static func smart(_ muscles: [String], gear: Set<String>, minutes: Int, sets: Int) -> (items: [Item], notes: [String]) {
        let n = slots(minutes)
        let isPreset = presets.contains { $0.1 == muscles }
        let ordered = isPreset ? muscles : muscles.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
        guard !ordered.isEmpty else { return ([], []) }
        var chosen: [Lift] = [], missing: [String] = []
        for i in 0..<n {
            let m = ordered[i % ordered.count]
            let best = Lift.all.filter { $0.primaryMuscles.first == m && gear.contains($0.equipment) && $0.level != "expert" && !chosen.map(\.name).contains($0.name) }
                .map { l in (Double(l.profile != "manual" ? 2 : 0) + (l.level == "beginner" ? 1 : 0)
                             + 0.6 * Double(l.secondaryMuscles.filter(muscles.contains).count) + Double.random(in: 0..<2.5), l) }
                .max { $0.0 < $1.0 }?.1
            if let best { chosen.append(best) } else if !missing.contains(m) { missing.append(m) }
        }
        var notes: [String] = []
        if !missing.isEmpty { notes.append("No \(missing.joined(separator: ", ")) exercise with your equipment.") }
        if ordered.count > n { notes.append("\(n) exercises fit in \(minutes) min, so \(ordered.dropFirst(n).joined(separator: ", ")) left out. Choose more time to include them.") }
        return (chosen.map { l in Item(lift: l, sets: sets, reps: compound(l) ? 8 : 12) }, notes)
    }
    private static func compound(_ l: Lift) -> Bool { !l.secondaryMuscles.isEmpty && ["barbell", "dumbbell", "body only", "kettlebells", "machine"].contains(l.equipment) && l.secondaryMuscles.count >= 2 }

    static let synonyms: [String: [String]] = [
        "chest": ["pec", "push"], "shoulders": ["delt", "shoulder", "push", "upper"], "triceps": ["tricep", "push", "arm", "upper"],
        "biceps": ["bicep", "curl", "pull", "arm", "upper"], "lats": ["lat", "back", "pull", "upper"], "middle back": ["back", "row", "pull", "upper"],
        "lower back": ["lower back"], "forearms": ["grip", "forearm"], "traps": ["trap"], "quadriceps": ["quad", "leg", "squat", "lower"],
        "hamstrings": ["hamstring", "leg", "lower"], "glutes": ["glute", "butt", "leg", "lower"], "calves": ["calf", "calves", "leg"],
        "abdominals": ["abs", "core"], "adductors": ["inner thigh"], "abductors": ["outer thigh"]]
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
