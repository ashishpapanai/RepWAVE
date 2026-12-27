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
        axes.forEachIndexed { i, a ->
            if (a.peak > 0 && a.smooth < 0.55 * height) {
                if (i == best && a.time - last >= gap) { reps++; last = a.time }
                a.peak = 0.0
            }
        }
    }
}
