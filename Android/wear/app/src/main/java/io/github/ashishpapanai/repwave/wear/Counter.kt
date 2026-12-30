package io.github.ashishpapanai.repwave.wear

import kotlin.math.pow

/**
 * Rep counter, a line-for-line port of Zepp/page/counter.js (used by the web app and phone):
 * per axis, smooth the motion, track its energy, and count a rep when the most active axis rises
 * above `height` and falls back below 55% of it, at least `gap` seconds after the last rep.
 * After three reps a new one has to fit the set: at least 0.55 of the usual strength, and not sooner than
 * 0.6 of the usual time between reps. That drops small wobbles and the second jolt of the same rep.
 * `raw` = the input still contains gravity (TYPE_ACCELEROMETER), which is how it counts best: the way
 * gravity swings as the forearm turns is the clearest rep signal there is.
 */
class Counter(private val height: Double, private val gap: Double, private val raw: Boolean = true) {
    private class Axis { var smooth = 0.0; var energy = 0.0; var peak = 0.0; var time = 0.0 }
    private var previous = -100.0
    private var last = -100.0
    private var axes = List(3) { Axis() }
    private var gravity = DoubleArray(3)
    /** Strength of the last 7 reps, and the times between them. */
    private var peaks = listOf<Double>()
    private var gaps = listOf<Double>()
    private fun usual(list: List<Double>) = if (list.size < 3) 0.0 else list.sorted()[list.size / 2]
    var reps = 0
        private set
    /** Most active axis, its energy, and how strong the last rep was (for SetEnd). */
    var best = 0
        private set
    var energy = 0.0
        private set
    var repPeak = 0.0
        private set
    val threshold get() = height

    /** t in seconds, x/y/z in g. */
    fun push(t: Double, x: Double, y: Double, z: Double) {
        if (t <= previous) return
        val dt = t - previous
        if (dt > 0.25) { axes = List(3) { Axis() }; gravity = doubleArrayOf(x, y, z) }
        previous = t
        var best = 0
        val values = doubleArrayOf(x, y, z)
        for (i in 0..2) {
            val a = axes[i]
            if (raw) { gravity[i] += (1 - 0.975.pow(dt * 50)) * (values[i] - gravity[i]); values[i] -= gravity[i] }
            a.smooth += (1 - 0.8.pow(dt * 50)) * (values[i] - a.smooth)
            a.energy += (1 - 0.993.pow(dt * 50)) * (a.smooth * a.smooth - a.energy)
            if (a.smooth >= height && a.smooth > a.peak) { a.peak = a.smooth; a.time = t }
            if (a.energy > axes[best].energy) best = i
        }
        this.best = best; energy = axes[best].energy
        axes.forEachIndexed { i, a ->
            if (a.peak > 0 && a.smooth < 0.55 * height) {
                val since = a.time - last
                if (i == best && since >= maxOf(gap, 0.6 * usual(gaps)) && a.peak >= 0.55 * usual(peaks)) {
                    reps++; last = a.time; repPeak = a.peak
                    peaks = (peaks + a.peak).takeLast(7)
                    if (since < 8) gaps = (gaps + since).takeLast(7)
                }
                a.peak = 0.0
            }
        }
    }
}

/**
 * Ends a set without a tap, and decides which reps belong to it. The set is the steady run of similar
 * reps: at least 0.7 of the usual strength, with pauses up to 2.5 rep-times. It is over when nothing has
 * joined that run for 2.2 rep-times (6 to 8 s; always 8 s before the fourth rep), either because the arm
 * went still ("idle") or because it is doing something else, like racking the weight ("different").
 * `kept` counts live, and becomes the size of the run when the set ends, so stray movements before or
 * after the set are dropped. Before the first rep it waits, so you can get into position.
 * Same rule as SetEnd in Zepp/page/counter.js, tested in Tests/setend.mjs.
 */
class SetEnd {
    enum class Reason { Idle, Different }
    private class Run(val count: Int, val end: Double, val gap: Double)
    private val times = mutableListOf<Double>()
    private val peaks = mutableListOf<Double>()
    private var run = Run(0, 0.0, 0.0)
    private var seen = 0
    var kept = 0
        private set

    fun check(t: Double, c: Counter): Reason? {
        if (c.reps > seen) {
            seen = c.reps
            times.add(t); peaks.add(c.repPeak)
            kept = times.size
            run = steadyRun()
        }
        if (times.isEmpty()) return null
        val limit = if (times.size < 4) 8.0 else minOf(8.0, maxOf(6.0, 2.2 * run.gap))
        if (t - run.end < limit) return null
        kept = run.count
        return if (run.end == times.last()) Reason.Idle else Reason.Different
    }

    /** The longest stretch of similar reps without a long pause, plus neighbouring stretches of 3 or more. */
    private fun steadyRun(): Run {
        val n = times.size
        if (n < 4) return Run(n, times.last(), 0.0)
        val usual = median(peaks)
        val strong = times.filterIndexed { i, _ -> peaks[i] >= 0.7 * usual }
        if (strong.size < 3) return Run(n, times.last(), 0.0)
        val gap = median(strong.zipWithNext { a, b -> b - a })
        val runs = mutableListOf(mutableListOf(strong[0]))
        for (i in 1 until strong.size) {
            if (strong[i] - strong[i - 1] > 2.5 * gap) runs.add(mutableListOf())
            runs.last().add(strong[i])
        }
        var from = 0
        for (i in runs.indices) if (runs[i].size > runs[from].size) from = i
        var to = from
        while (from > 0 && runs[from - 1].size >= 3) from--
        while (to < runs.size - 1 && runs[to + 1].size >= 3) to++
        val count = (from..to).sumOf { runs[it].size }
        return if (count < 4) Run(n, times.last(), gap) else Run(count, runs[to].last(), gap)
    }
    private fun median(list: List<Double>) = list.sorted()[list.size / 2]
}
