import Foundation

struct Detector {
    private struct Axis {
        var filtered = 0.0
        var energy = 0.0
        var peak = 0.0
        var time = 0.0
    }
    private var axes = Array(repeating: Axis(), count: 3)
    private var last = -Double.infinity
    private var previous: Double?
    private(set) var reps = 0
    /// Most active axis right now, its energy, and the axis the last rep came from (for SetEnd).
    private(set) var best = 0
    private(set) var energy = 0.0
    private(set) var repAxis = 0
    let threshold: Double

    let cooldown: Double
    init(threshold: Double = 0.4, cooldown: Double = 0.8) { self.threshold = threshold; self.cooldown = cooldown }

    mutating func push(_ t: Double, _ x: Double, _ y: Double, _ z: Double) {
        if let previous {
            guard t > previous else { return }
            if t - previous > 0.25 { axes = Array(repeating: Axis(), count: 3) }
        }
        previous = t
        for (i, v) in [x,y,z].enumerated() {
            var a = axes[i]
            a.filtered += 0.2 * (v - a.filtered)
            a.energy = 0.98 * a.energy + 0.02 * a.filtered * a.filtered
            if a.filtered >= threshold && a.filtered > a.peak {
                a.peak = a.filtered
                a.time = t
            }
            axes[i] = a
        }
        let dominant = axes.indices.max { axes[$0].energy < axes[$1].energy }
        best = dominant ?? 0
        energy = axes[best].energy
        for i in axes.indices where axes[i].peak > 0 && axes[i].filtered < threshold * 0.55 {
            if dominant == i && axes[i].time - last >= cooldown {
                reps += 1
                last = axes[i].time
                repAxis = i
            }
            axes[i].peak = 0
        }
    }
}

/// Ends a set without a tap (same rule as SetEnd in Zepp/page/counter.js, tested in Tests/setend.mjs).
/// Learns the rhythm of the reps, then calls the set done when no rep comes for 2.2 rep-times
/// (2.5 to 8 s), or when the arm moves mostly along a different axis than the reps did for 1.5
/// rep-times (e.g. racking the weights or walking off). Reps counted during that different movement
/// are dropped: `kept` is the count to save. Before the first rep it waits.
struct SetEnd {
    enum Reason { case idle, different }
    private var times: [Double] = []
    private var axes: [Int] = []
    private var offSince: Double?
    private var seen = 0
    private(set) var kept = 0

    private var usual: Int? {
        guard times.count >= 3 else { return nil }
        let count = (0..<3).map { a in axes.filter { $0 == a }.count }
        return count.firstIndex(of: count.max()!)
    }

    mutating func check(_ t: Double, _ d: Detector) -> Reason? {
        let usual = self.usual
        if d.reps > seen {
            seen = d.reps
            if usual == nil || d.repAxis == usual { times.append(t); axes.append(d.repAxis); kept = times.count; offSince = nil }
        }
        guard let last = times.last else { return nil }
        if times.count == 1 { return t - last >= 8 ? .idle : nil }
        let gaps = (max(1, times.count - 5)..<times.count).map { times[$0] - times[$0 - 1] }.sorted()
        let beat = gaps[gaps.count / 2]
        if t - last >= min(8, max(2.5, 2.2 * beat)) { return .idle }
        let moving = d.energy > pow(0.35 * d.threshold, 2)
        if let usual, d.best != usual, moving {
            if offSince == nil { offSince = t }
            if t - offSince! >= max(1.5, 1.5 * beat) { return .different }
        } else { offSince = nil }
        return nil
    }
}
