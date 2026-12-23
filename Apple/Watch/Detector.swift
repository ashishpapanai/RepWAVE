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
        for i in axes.indices where axes[i].peak > 0 && axes[i].filtered < threshold * 0.55 {
            if dominant == i && axes[i].time - last >= cooldown {
                reps += 1
                last = axes[i].time
            }
            axes[i].peak = 0
        }
    }
}
