import SwiftUI

/// Smart weights: a starting weight from five answers, then double progression from logged sets.
/// Mirrors web/weights.js (tested by Tests/weights.mjs). General guidance, not medical advice.
struct WeightProfile: Codable, Equatable {
    var goal = "muscle", level = "new", sex = "other"
    var bodyweight = 70.0, step = 2.0
    var range: ClosedRange<Int> { goal == "strength" ? 4...6 : goal == "endurance" ? 12...20 : 8...12 }

    static var saved: WeightProfile? {
        get { UserDefaults.standard.data(forKey: "weightProfile").flatMap { try? JSONDecoder().decode(WeightProfile.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "weightProfile") }
    }
}

struct WeightSuggestion { let kg: Double?; let reps: ClosedRange<Int>; let action: String; let why: String }

enum Weights {
    private static let patterns: [(String, String, Double, Bool)] = [   // name, regex, 1RM×bodyweight, lower body
        ("hinge", "romanian|stiff.?leg|hip thrust|glute bridge|pull.?through|good morning", 1.2, true),
        ("deadlift", "deadlift|rack pull", 1.5, true), ("legpress", "leg press|hack squat", 2.0, true),
        ("squat", "squat", 1.25, true), ("lunge", "lunge|split|step.?up", 0.6, true),
        ("legext", "leg extension|leg curl|hamstring curl", 0.6, true), ("calf", "calf", 1.0, true),
        ("overhead", "shoulder press|overhead press|military|arnold|push press|standing.*press|seated.*(dumbbell|barbell) press$", 0.6, false),
        ("bench", "bench press|chest press|floor press|incline.*press|decline.*press|dumbbell press", 1.0, false),
        ("row", "row", 0.8, false), ("pulldown", "pulldown|pull-down|pullover", 0.8, false),
        ("fly", "fly|flye|crossover|pec deck", 0.35, false), ("raise", "raise|rear delt|face pull", 0.18, false),
        ("curl", "curl", 0.4, false), ("triceps", "tricep|extension|pushdown|kickback|skull|dip", 0.4, false), ("shrug", "shrug", 1.2, false)]
    private static let unloaded: Set<String> = ["body only", "bands", "other", "foam roll", "medicine ball", "exercise ball"]
    private static let lowerMuscles: Set<String> = ["quadriceps", "hamstrings", "glutes", "calves", "adductors", "abductors"]

    static func perHand(_ l: Lift) -> Bool { ["dumbbell", "kettlebells"].contains(l.equipment) }
    private static func step(_ l: Lift, _ p: WeightProfile) -> Double {
        perHand(l) ? max(1, p.step) : l.equipment == "barbell" ? max(2.5, p.step * 2) : max(2.5, p.step)
    }

    static func start(_ l: Lift, _ p: WeightProfile) -> Double? {
        guard !unloaded.contains(l.equipment) else { return nil }
        let match = patterns.first { l.name.range(of: $0.1, options: [.regularExpression, .caseInsensitive]) != nil }
        let lower = match?.3 ?? lowerMuscles.contains(l.primaryMuscles.first ?? "")
        let name = match?.0 ?? "other"
        let level = ["new": 0.55, "some": 0.8, "experienced": 1.0][p.level] ?? 0.8
        let sex = p.sex == "female" ? (lower ? 0.75 : 0.6) : p.sex == "male" ? 1 : (lower ? 0.87 : 0.8)
        var orm = p.bodyweight * (match?.2 ?? (lower ? 0.6 : 0.3)) * level * sex
        if perHand(l) { orm *= l.name.range(of: "one.?arm|single|alternat", options: [.regularExpression, .caseInsensitive]) != nil ? 0.45 : 0.4 }
        if l.equipment == "cable", ["fly", "raise", "curl", "triceps", "other"].contains(name) { orm *= 0.7 }
        if l.equipment == "kettlebells" { orm *= 0.9 }
        let reps = Double(p.range.lowerBound + p.range.upperBound) / 2
        let s = step(l, p)
        let kg = max(s, (orm / (1 + (reps.rounded() + 2) / 30) * 0.9 / s + 1e-9).rounded(.down) * s)
        return l.equipment == "barbell" ? max(20, kg) : kg
    }

    /// Suggestion for the next session, from sets logged before today.
    static func suggest(_ l: Lift, _ entries: [Entry], _ p: WeightProfile) -> WeightSuggestion? {
        let r = p.range
        if unloaded.contains(l.equipment) { return WeightSuggestion(kg: nil, reps: r, action: "bodyweight", why: "Bodyweight: add reps, then slow the tempo or try a harder variation.") }
        let today = Calendar.current.startOfDay(for: .now)
        let mine = entries.filter { $0.exercise.caseInsensitiveCompare(l.name) == .orderedSame && $0.weight_kg > 0 && $0.timestamp < today }
        guard let latest = mine.max(by: { $0.timestamp < $1.timestamp }) else {
            return start(l, p).map { WeightSuggestion(kg: $0, reps: r, action: "start", why: "Starting weight from your answers. Adjust if the first set feels too easy or too hard.") }
        }
        let session = mine.filter { Calendar.current.isDate($0.timestamp, inSameDayAs: latest.timestamp) }
        let kg = session.map(\.weight_kg).max() ?? latest.weight_kg
        let top = session.filter { $0.weight_kg == kg }
        let minReps = top.map(\.reps).min() ?? 0, maxRpe = top.map(\.rpe).max() ?? 7.5
        let s = step(l, p)
        let fmt = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...1))) }
        if minReps >= r.upperBound && maxRpe <= 8.5 {
            return WeightSuggestion(kg: kg + s, reps: r, action: "up", why: "You hit \(r.upperBound)+ reps on every set at \(fmt(kg)) kg. Time to go up.")
        }
        if minReps < r.lowerBound || maxRpe >= 10 {
            let down = max(s, min(kg - s, (kg * 0.9 / s).rounded() * s))
            return WeightSuggestion(kg: down, reps: r, action: "down", why: minReps < r.lowerBound
                ? "\(minReps) reps is below your \(r.lowerBound)–\(r.upperBound) range. A bit lighter builds back up."
                : "That was to failure. Go a little lighter and keep 1–2 reps in reserve.")
        }
        return WeightSuggestion(kg: kg, reps: r, action: "keep", why: "Stay at \(fmt(kg)) kg and aim for \(min(r.upperBound, minReps + 1))+ reps on each set.")
    }

    static func label(_ s: WeightSuggestion, _ l: Lift) -> String {
        guard let kg = s.kg else { return "bodyweight" }
        return kg.formatted(.number.precision(.fractionLength(0...1))) + " kg" + (perHand(l) ? " each" : "")
    }
}

/// The five questions.
struct WeightSetup: View {
    @Environment(\.dismiss) private var dismiss
    @State private var p = WeightProfile.saved ?? WeightProfile()
    let onSave: (WeightProfile) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section { Text("Five quick questions to pick your starting weights. Repwave then adjusts them from the sets you log. Stays on this iPhone.").font(.subheadline) }
                Picker("1. Your goal", selection: $p.goal) {
                    Text("Get stronger · 4–6 reps").tag("strength"); Text("Build muscle · 8–12 reps").tag("muscle"); Text("Tone and endurance · 12–20 reps").tag("endurance")
                }.pickerStyle(.inline)
                Picker("2. How long have you been lifting?", selection: $p.level) {
                    Text("New · under 6 months").tag("new"); Text("A while · 6 months–2 years").tag("some"); Text("Experienced · 2+ years").tag("experienced")
                }.pickerStyle(.inline)
                Section("3. Body weight") {
                    Stepper("\(p.bodyweight.formatted(.number.precision(.fractionLength(0...1)))) kg", value: $p.bodyweight, in: 30...250, step: 0.5)
                }
                Section {
                    Picker("Sex", selection: $p.sex) { Text("Woman").tag("female"); Text("Man").tag("male"); Text("Prefer not to say").tag("other") }.pickerStyle(.segmented)
                } header: { Text("4. Sex") } footer: { Text("Used only for typical strength levels.") }
                Section("5. Smallest weight jump you have") {
                    Picker("Step", selection: $p.step) { Text("1 kg").tag(1.0); Text("2 kg").tag(2.0); Text("2.5 kg").tag(2.5) }.pickerStyle(.segmented)
                }
                Section { Text("General guidance for healthy adults, not medical advice. Always pick a weight you can control with good form.").font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("Smart weights").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { WeightProfile.saved = p; onSave(p); dismiss() }.bold() }
            }
        }
    }
}
