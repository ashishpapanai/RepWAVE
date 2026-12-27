import Foundation

/// Personal bests, history and barbell plates (same rules as web/progress.js). Warm-ups never count.
enum Progress {
    static func e1rm(_ e: Entry) -> Double { e.weight_kg * (1 + Double(min(e.reps, 12)) / 30) }
    private static func work(_ list: [Entry], _ name: String) -> [Entry] { list.filter { $0.exercise == name && $0.warmup != true && $0.reps > 0 } }

    struct Day: Identifiable { let day: Date; let best: Entry; let volume: Double; var id: Date { day } }

    /// Best set of each workout for one exercise, oldest first.
    static func history(_ list: [Entry], _ name: String) -> [Day] {
        let cal = Calendar.current
        return Dictionary(grouping: work(list, name)) { cal.startOfDay(for: $0.timestamp) }.map { day, sets in
            Day(day: day, best: sets.max { a, b in a.weight_kg > 0 || b.weight_kg > 0 ? e1rm(a) < e1rm(b) : a.reps < b.reps }!,
                volume: sets.reduce(0) { $0 + $1.weight_kg * Double($1.reps) })
        }.sorted { $0.day < $1.day }
    }

    /// A short label when `set` beats the earlier sets of its exercise, else nil. The first time isn't a record.
    static func newBest(_ earlier: [Entry], _ set: Entry) -> String? {
        guard set.warmup != true, set.reps > 0 else { return nil }
        let before = work(earlier.filter { $0.id != set.id }, set.exercise)
        guard !before.isEmpty else { return nil }
        let kg = set.weight_kg
        if kg > 0 {
            if kg > before.map(\.weight_kg).max()! { return "Heaviest: \(kg.formatted()) kg" }
            if e1rm(set) > before.map(e1rm).max()! + 0.01 { return "Est. 1RM \(Int(e1rm(set).rounded())) kg" }
            let same = before.filter { $0.weight_kg == kg }
            if let top = same.map(\.reps).max(), set.reps > top { return "\(set.reps) reps at \(kg.formatted()) kg" }
            return nil
        }
        return set.reps > before.map(\.reps).max()! ? "\(set.reps) reps" : nil
    }

    /// Plates for each side of a 20 kg bar.
    static func plates(_ total: Double, bar: Double = 20) -> [Double] {
        var side = ((total - bar) / 2 * 100).rounded() / 100, out: [Double] = []
        for p in [25, 20, 15, 10, 5, 2.5, 1.25] { while side >= p - 1e-9 { out.append(p); side = ((side - p) * 100).rounded() / 100 } }
        return out
    }

    /// Warm-up weights: about 50%, then 70% (then 85%) of the working weight, to 2.5 kg.
    static func warmKg(_ kg: Double, _ n: Int) -> Double { kg > 0 ? (kg * [0.5, 0.7, 0.85][min(n, 2)] / 2.5).rounded() * 2.5 : 0 }
}
