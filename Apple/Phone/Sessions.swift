import Foundation

/// A workout is one day's sets, grouped into exercises with their sets (same rule as web/sessions.js,
/// Apple Health, Strava and the share image).
struct WorkoutSession: Identifiable {
    let day: Date
    let sets: [Entry]                       // oldest first
    var id: Date { day }
    var exercises: [(name: String, sets: [Entry])] {
        var order: [String] = [], by: [String: [Entry]] = [:]
        for s in sets { if by[s.exercise] == nil { order.append(s.exercise) }; by[s.exercise, default: []].append(s) }
        return order.map { ($0, by[$0]!) }
    }
    var start: Date { sets.first!.timestamp }
    var end: Date { sets.last!.timestamp.addingTimeInterval(120) }
    var minutes: Int { max(1, Int(end.timeIntervalSince(start) / 60)) }
    /// Working sets: warm-ups are listed but don't count toward totals.
    var work: [Entry] { sets.filter { $0.warmup != true } }
    var reps: Int { work.reduce(0) { $0 + $1.reps } }
    var volume: Int { Int(work.reduce(0) { $0 + $1.weight_kg * Double($1.reps) }.rounded()) }

    static func group(_ entries: [Entry]) -> [WorkoutSession] {
        let cal = Calendar.current
        return Dictionary(grouping: entries) { cal.startOfDay(for: $0.timestamp) }
            .map { WorkoutSession(day: $0.key, sets: $0.value.sorted { $0.timestamp < $1.timestamp }) }
            .sorted { $0.day > $1.day }
    }

    /// This calendar week: sessions, sets and kg lifted.
    static func week(_ entries: [Entry], now: Date = .now) -> (sessions: Int, sets: Int, volume: Int) {
        let cal = Calendar.current
        guard let w = cal.dateInterval(of: .weekOfYear, for: now) else { return (0, 0, 0) }
        let list = entries.filter { w.contains($0.timestamp) && $0.warmup != true }
        return (Set(list.map { cal.startOfDay(for: $0.timestamp) }).count, list.count,
                Int(list.reduce(0) { $0 + $1.weight_kg * Double($1.reps) }.rounded()))
    }

    /// How hard each muscle worked, 0...1 (1 = the most-worked one). Main muscles count fully, helpers half.
    var muscleLoad: [String: Double] {
        var load: [String: Double] = [:]
        for s in work {
            guard let lift = Lift.lookup(s.exercise) ?? Lift.find(s.exercise) else { continue }
            lift.primaryMuscles.forEach { load[$0, default: 0] += 1 }
            lift.secondaryMuscles.forEach { load[$0, default: 0] += 0.5 }
        }
        let top = load.values.max() ?? 0
        return top > 0 ? load.mapValues { $0 / top } : [:]
    }

    /// Text for Strava and sharing: the exercises, totals and a "Muscles worked" chart.
    var summary: String {
        let date = start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let lines = exercises.map { e -> String in
            let e = (name: e.name, sets: e.sets.filter { $0.warmup != true })
            let kg = Array(Set(e.sets.map(\.weight_kg).filter { $0 > 0 })).sorted().map { $0.formatted() }
            return "\(e.name): \(e.sets.count) × \(e.sets.map { String($0.reps) }.joined(separator: "/")) reps" + (kg.isEmpty ? "" : " @ " + kg.joined(separator: "/") + " kg")
        }
        let chart = muscleLoad.sorted { $0.value > $1.value }.prefix(5).map { m, v -> String in
            let n = max(1, Int((v * 5).rounded()))
            return BodyFigure.label(m).padding(toLength: 11, withPad: " ", startingAt: 0) + " " + String(repeating: "●", count: n) + String(repeating: "○", count: 5 - n)
        }
        var text = "Strength workout · \(date)\n" + lines.joined(separator: "\n") + "\n\(work.count) sets"
        if volume > 0 { text += " · \(volume.formatted()) kg total volume" }
        if !chart.isEmpty { text += "\n\nMuscles worked\n" + chart.joined(separator: "\n") }
        return text + "\nTracked with RepWave"
    }

    /// Main muscle groups, most-worked first: at most three, for a title.
    var topMuscles: [String] {
        let groups = ["lats": "Back", "middle back": "Back", "lower back": "Back", "traps": "Back", "quadriceps": "Legs", "hamstrings": "Legs",
                      "glutes": "Legs", "calves": "Legs", "adductors": "Legs", "abductors": "Legs"]
        var best: [String: Double] = [:]
        for (m, v) in muscleLoad where v >= 0.5 { let g = groups[m] ?? BodyFigure.label(m); best[g] = max(best[g] ?? 0, v) }
        return best.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3).map(\.key)
    }

    /// "Wednesday Afternoon: Chest, Shoulders & Triceps"
    var stravaTitle: String {
        let hour = Calendar.current.component(.hour, from: start), m = topMuscles
        let when = start.formatted(Date.FormatStyle(locale: Locale(identifier: "en")).weekday(.wide)) + (hour < 12 ? " Morning" : hour < 17 ? " Afternoon" : " Evening")
        guard let last = m.last else { return when + " Strength" }
        return when + ": " + (m.count == 1 ? last : m.dropLast().joined(separator: ", ") + " & " + last)
    }

    /// The Strava description: totals, then every exercise set by set.
    func stravaText(calories: WorkoutCalories?) -> String {
        var top: [String] = []
        if volume > 0 { top.append("TVL: \(volume.formatted()) kg") }
        top.append("Duration: " + (minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"))
        if let c = calories { top.append("Calories: \(c.estimated ? "~" : "")\(c.kcal)") }
        let beats = sets.compactMap(\.hr_avg)
        if !beats.isEmpty {
            let peak = (sets.compactMap(\.hr_max) + beats).max()!
            top.append("Heart rate: avg \(Int((beats.reduce(0, +) / Double(beats.count)).rounded())), max \(Int(peak.rounded())) bpm")
        }
        top.append("Exercises: \(exercises.count)")
        if !topMuscles.isEmpty { top.append("Muscles: " + topMuscles.joined(separator: ", ")) }
        let list = exercises.map { e -> String in
            var n = 0
            return ([e.name] + e.sets.map { s in
                let what = "\(s.reps) reps" + (s.weight_kg > 0 ? " x \(s.weight_kg.formatted()) kg" : "")
                if s.warmup == true { return "Warm-up: " + what }
                n += 1
                return "Set \(n): " + what
            }).joined(separator: "\n")
        }
        return ([top.joined(separator: "\n")] + list + ["Tracked with RepWave"]).joined(separator: "\n\n")
    }
}
