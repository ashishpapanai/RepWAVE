import Foundation

/// Counts reps from acceleration in g that still contains gravity (Core Motion's gravity + userAcceleration):
/// the way gravity swings as the forearm turns is the clearest rep signal there is.
/// After three reps a new one has to fit the set: at least 0.55 of the usual strength, and not sooner than
/// 0.6 of the usual time between reps. That drops small wobbles and the second jolt of the same rep.
/// Same rule as Counter in Zepp/page/counter.js, with raw = true.
struct Detector {
    private struct Axis {
        var filtered = 0.0
        var energy = 0.0
        var peak = 0.0
        var time = 0.0
    }
    private var axes = Array(repeating: Axis(), count: 3)
    private var gravity = [0.0, 0.0, 0.0]
    private var last = -Double.infinity
    private var previous: Double?
    /// Strength of the last 7 reps, and the times between them.
    private var peaks: [Double] = []
    private var gaps: [Double] = []
    private(set) var reps = 0
    /// Most active axis right now, its energy, and how strong the last rep was (for SetEnd).
    private(set) var best = 0
    private(set) var energy = 0.0
    private(set) var repPeak = 0.0
    let threshold: Double

    let cooldown: Double
    init(threshold: Double = 0.2, cooldown: Double = 1.1) { self.threshold = threshold; self.cooldown = cooldown }

    mutating func push(_ t: Double, _ x: Double, _ y: Double, _ z: Double) {
        if let previous, t <= previous { return }
        let dt = previous.map { t - $0 } ?? .infinity
        if dt > 0.25 { axes = Array(repeating: Axis(), count: 3); gravity = [x, y, z] }
        previous = t
        let steps = min(dt, 1) * 50   // the filters are set for 50 Hz
        let slow = 1 - pow(0.975, steps), smooth = 1 - pow(0.8, steps), long = 1 - pow(0.993, steps)
        for (i, v) in [x,y,z].enumerated() {
            var a = axes[i]
            gravity[i] += slow * (v - gravity[i])
            a.filtered += smooth * (v - gravity[i] - a.filtered)
            a.energy += long * (a.filtered * a.filtered - a.energy)   // about 3 s, so the main axis stays put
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
            let since = axes[i].time - last
            if dominant == i && since >= max(cooldown, 0.6 * Self.usual(gaps)) && axes[i].peak >= 0.55 * Self.usual(peaks) {
                reps += 1
                peaks = (peaks + [axes[i].peak]).suffix(7)
                if since < 8 { gaps = (gaps + [since]).suffix(7) }
                last = axes[i].time
                repPeak = axes[i].peak
            }
            axes[i].peak = 0
        }
    }
    private static func usual(_ list: [Double]) -> Double { list.count < 3 ? 0 : list.sorted()[list.count / 2] }
}

/// Ends a set without a tap, and decides which reps belong to it. The set is the steady run of similar
/// reps: at least 0.7 of the usual strength, with pauses up to 2.5 rep-times. It is over when nothing has
/// joined that run for 2.2 rep-times (6 to 8 s; always 8 s before the fourth rep), either because the arm
/// went still ("idle") or because it is doing something else, like racking the weight ("different").
/// `kept` counts live, and becomes the size of the run when the set ends, so stray movements before or
/// after the set are dropped. Before the first rep it waits, so you can get into position.
/// Same rule as SetEnd in Zepp/page/counter.js, tested in Tests/setend.mjs.
struct SetEnd {
    enum Reason { case idle, different }
    private var times: [Double] = []
    private var peaks: [Double] = []
    private var seen = 0
    private var run = (count: 0, end: 0.0, gap: 0.0)
    private(set) var kept = 0

    mutating func check(_ t: Double, _ d: Detector) -> Reason? {
        if d.reps > seen {
            seen = d.reps
            times.append(t); peaks.append(d.repPeak)
            kept = times.count
            run = steadyRun()
        }
        guard let last = times.last, t - run.end >= (times.count < 4 ? 8 : min(8, max(6, 2.2 * run.gap))) else { return nil }
        kept = run.count
        return run.end == last ? .idle : .different
    }

    /// The longest stretch of similar reps without a long pause, plus neighbouring stretches of 3 or more.
    private func steadyRun() -> (count: Int, end: Double, gap: Double) {
        let n = times.count, last = times[n - 1]
        guard n >= 4 else { return (n, last, 0) }
        let usual = Self.median(peaks), strong = times.indices.filter { peaks[$0] >= 0.7 * usual }.map { times[$0] }
        guard strong.count >= 3 else { return (n, last, 0) }
        let gap = Self.median(zip(strong.dropFirst(), strong).map { $0 - $1 })
        var runs = [[strong[0]]]
        for i in 1..<strong.count {
            if strong[i] - strong[i - 1] > 2.5 * gap { runs.append([]) }
            runs[runs.count - 1].append(strong[i])
        }
        var from = 0
        for i in runs.indices where runs[i].count > runs[from].count { from = i }
        var to = from
        while from > 0, runs[from - 1].count >= 3 { from -= 1 }
        while to < runs.count - 1, runs[to + 1].count >= 3 { to += 1 }
        let count = runs[from...to].reduce(0) { $0 + $1.count }
        return count < 4 ? (n, last, gap) : (count, runs[to].last!, gap)
    }
    private static func median(_ list: [Double]) -> Double { list.sorted()[list.count / 2] }
}
