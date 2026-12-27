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

    /// A Garmin TCX file that Strava's upload page (strava.com/upload) accepts: time and the summary,
    /// with average heart rate at each set when the watch measured it. Same format as web/share.js.
    var tcx: String {
        let iso = ISO8601DateFormatter()
        let end = max(self.end, start.addingTimeInterval(300))
        func esc(_ t: String) -> String { t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        var points = "          <Trackpoint><Time>\(iso.string(from: start))</Time><DistanceMeters>0</DistanceMeters></Trackpoint>\n"
        for s in sets { if let hr = s.hr_avg { points += "          <Trackpoint><Time>\(iso.string(from: s.timestamp))</Time><DistanceMeters>0</DistanceMeters><HeartRateBpm><Value>\(Int(hr))</Value></HeartRateBpm></Trackpoint>\n" } }
        points += "          <Trackpoint><Time>\(iso.string(from: end))</Time><DistanceMeters>0</DistanceMeters></Trackpoint>\n"
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
          <Activities>
            <Activity Sport="Other">
              <Id>\(iso.string(from: start))</Id>
              <Lap StartTime="\(iso.string(from: start))">
                <TotalTimeSeconds>\(Int(end.timeIntervalSince(start)))</TotalTimeSeconds>
                <DistanceMeters>0</DistanceMeters>
                <Calories>0</Calories>
                <Intensity>Active</Intensity>
                <TriggerMethod>Manual</TriggerMethod>
                <Track>
        \(points)        </Track>
              </Lap>
              <Notes>\(esc(summary))</Notes>
            </Activity>
          </Activities>
        </TrainingCenterDatabase>

        """
    }

    /// The TCX written to a temporary file, ready for the share sheet.
    var tcxFile: URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RepWave \(day.formatted(.iso8601.year().month().day())).tcx")
        return (try? tcx.write(to: url, atomically: true, encoding: .utf8)) != nil ? url : nil
    }
}
