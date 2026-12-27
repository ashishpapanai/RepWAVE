package io.github.ashishpapanai.repwave.wear

import kotlin.math.pow

/**
 * Rep counter, a line-for-line port of Zepp/page/counter.js (used by the web app and phone):
 * per axis, smooth the motion, track its energy, and count a rep when the most active axis rises
 * above `height` and falls back below 55% of it, at least `gap` seconds after the last rep.
 * `raw` = the input still contains gravity (TYPE_ACCELEROMETER), which is filtered out first.
 */
class Counter(private val height: Double, private val gap: Double, private val raw: Boolean = false) {
    private class Axis { var smooth = 0.0; var energy = 0.0; var peak = 0.0; var time = 0.0 }
    private var previous = -100.0
    private var last = -100.0
    private var axes = List(3) { Axis() }
    private var gravity = DoubleArray(3)
    var reps = 0
        private set
    /** Most active axis, its energy, and the axis of the last rep (for SetEnd). */
    var best = 0
        private set
    var energy = 0.0
        private set
    var repAxis = 0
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
            a.energy += (1 - 0.98.pow(dt * 50)) * (a.smooth * a.smooth - a.energy)
            if (a.smooth >= height && a.smooth > a.peak) { a.peak = a.smooth; a.time = t }
            if (a.energy > axes[best].energy) best = i
        }
        this.best = best; energy = axes[best].energy
        axes.forEachIndexed { i, a ->
            if (a.peak > 0 && a.smooth < 0.55 * height) {
                if (i == best && a.time - last >= gap) { reps++; last = a.time; repAxis = i }
                a.peak = 0.0
            }
        }
    }
}

/**
 * Ends a set without a tap (same rule as SetEnd in Zepp/page/counter.js, tested in Tests/setend.mjs):
 * no rep for 2.2 rep-times (2.5 to 8 s), or the arm moving mostly along a different axis than the reps
 * for 1.5 rep-times. Reps counted during that different movement are dropped; `kept` is what to save.
 */
class SetEnd {
    enum class Reason { Idle, Different }
    private val times = mutableListOf<Double>()
    private val axes = mutableListOf<Int>()
    private var offSince: Double? = null
    private var seen = 0
    var kept = 0
        private set

    private fun usual(): Int? {
        if (times.size < 3) return null
        val count = IntArray(3); axes.forEach { count[it]++ }
        return count.indices.maxBy { count[it] }
    }

    fun check(t: Double, c: Counter): Reason? {
        val usual = usual()
        if (c.reps > seen) {
            seen = c.reps
            if (usual == null || c.repAxis == usual) { times += t; axes += c.repAxis; kept = times.size; offSince = null }
        }
        val last = times.lastOrNull() ?: return null
        if (times.size == 1) return if (t - last >= 8) Reason.Idle else null
        val gaps = (maxOf(1, times.size - 5) until times.size).map { times[it] - times[it - 1] }.sorted()
        val beat = gaps[gaps.size / 2]
        if (t - last >= minOf(8.0, maxOf(2.5, 2.2 * beat))) return Reason.Idle
        val moving = c.energy > (0.35 * c.threshold).pow(2)
        if (usual != null && c.best != usual && moving) {
            val since = offSince ?: t.also { offSince = it }
            if (t - since >= maxOf(1.5, 1.5 * beat)) return Reason.Different
        } else offSince = null
        return null
    }
}
