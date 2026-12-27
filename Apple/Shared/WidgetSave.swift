import Foundation

extension WidgetData {
    /// Recomputes streak and this week from the log, then refreshes the widgets and complications.
    /// `readiness` and `focus` come from the iPhone's recovery estimate.
    static func save(entries: [Entry], readiness: Int? = nil, focus: String? = nil) {
        var w = load()
        let cal = Calendar.current
        let days = Set(entries.filter { $0.warmup != true }.map { cal.startOfDay(for: $0.timestamp) })
        var streak = 0, d = cal.startOfDay(for: .now)
        if !days.contains(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        while days.contains(d) { streak += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        let week = cal.dateInterval(of: .weekOfYear, for: .now)
        let list = entries.filter { $0.warmup != true && (week?.contains($0.timestamp) ?? false) }
        w.streak = streak
        w.weekSessions = Set(list.map { cal.startOfDay(for: $0.timestamp) }).count
        w.weekSets = list.count
        w.weekKg = Int(list.reduce(0) { $0 + $1.weight_kg * Double($1.reps) })
        if let readiness { w.readiness = readiness }
        if let focus { w.focus = focus }
        w.updated = .now
        write(w)
    }
}
