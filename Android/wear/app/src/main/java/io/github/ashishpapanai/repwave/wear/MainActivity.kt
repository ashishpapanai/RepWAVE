package io.github.ashishpapanai.repwave.wear

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.material.*
import kotlinx.coroutines.delay
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.util.UUID

private val Pink = Color(0xFFFF375F)
private val Green = Color(0xFF30D158)
private val Orange = Color(0xFFFF9F0A)
private val Sunset = Brush.horizontalGradient(listOf(Color(0xFFFF7A18), Color(0xFFFF2D55), Color(0xFF5B21E6)))
private val DEFAULTS = listOf("Dumbbell Bicep Curl", "Dumbbell Bench Press", "Side Lateral Raise", "Dumbbell Shoulder Press", "Goblet Squat", "One-Arm Dumbbell Row")

enum class Phase { Ready, Countdown, Recording, Review, Rest }

/** Same screens as the Apple Watch app: exercises → ready → counting → review → rest. */
class MainActivity : ComponentActivity(), SensorEventListener {
    private lateinit var sensors: SensorManager
    private var counter: Counter? = null
    private var t0 = 0L
    private val reps = mutableIntStateOf(0)
    private val bpm = mutableStateOf<Int?>(null)
    private val beats = mutableListOf<Int>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        sensors = getSystemService(SENSOR_SERVICE) as SensorManager
        if (checkSelfPermission(Manifest.permission.BODY_SENSORS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(Manifest.permission.BODY_SENSORS), 1)
        setContent { MaterialTheme { App() } }
    }

    override fun onResume() {
        super.onResume()
        sensors.getDefaultSensor(Sensor.TYPE_HEART_RATE)?.let { sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
    }
    override fun onPause() { super.onPause(); sensors.unregisterListener(this) }

    private fun startCounting(threshold: Double, cooldown: Double) {
        counter = Counter(threshold, cooldown); reps.intValue = 0; beats.clear(); t0 = 0L
        sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)?.let { sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME) }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
    private fun stopCounting() {
        sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)?.let { sensors.unregisterListener(this, it) }
        counter = null
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun onSensorChanged(e: SensorEvent) {
        when (e.sensor.type) {
            Sensor.TYPE_HEART_RATE -> if (e.values[0] > 0) { bpm.value = e.values[0].toInt(); if (counter != null) beats += e.values[0].toInt() }
            Sensor.TYPE_LINEAR_ACCELERATION -> counter?.let { c ->
                if (t0 == 0L) t0 = e.timestamp
                val g = 9.80665
                val before = c.reps
                c.push((e.timestamp - t0) / 1e9, e.values[0] / g, e.values[1] / g, e.values[2] / g)
                if (c.reps != before) { reps.intValue = c.reps; buzz(30) }
            }
        }
    }
    override fun onAccuracyChanged(s: Sensor?, a: Int) {}

    private fun buzz(ms: Long) = (getSystemService(VIBRATOR_SERVICE) as? Vibrator)?.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))

    private fun saveSet(exercise: String, reps: Int, kg: Double, rpe: Double, started: Instant) {
        val set = JSONObject().put("id", UUID.randomUUID().toString()).put("timestamp", started.toString())
            .put("exercise", exercise).put("reps", reps).put("weight_kg", kg).put("rpe", rpe)
        if (beats.isNotEmpty()) set.put("hr_avg", beats.average().toInt()).put("hr_max", beats.max())
        val prefs = getSharedPreferences("repwave", Context.MODE_PRIVATE)
        val all = JSONArray(prefs.getString("sets", "[]")).put(set)
        prefs.edit().putString("sets", all.toString()).apply()
        Link.sendSet(this, set)
    }
    private fun lastWeight(exercise: String): Pair<Double, Double>? {
        val all = JSONArray(getSharedPreferences("repwave", Context.MODE_PRIVATE).getString("sets", "[]"))
        for (i in all.length() - 1 downTo 0) { val s = all.getJSONObject(i); if (s.getString("exercise") == exercise) return s.optDouble("weight_kg") to s.optDouble("rpe", 8.0) }
        return null
    }

    @Composable
    private fun App() {
        var exercise by remember { mutableStateOf<String?>(null) }
        var autoStart by remember { mutableStateOf(false) }
        var startKg by remember { mutableDoubleStateOf(0.0) }
        val request by Link.start.collectAsState()
        LaunchedEffect(request) { request?.let { exercise = it.exercise; startKg = it.kg; autoStart = true; Link.start.value = null } }
        val current = exercise
        if (current == null) Home { exercise = it; autoStart = false; startKg = 0.0 }
        else SetScreen(current, autoStart, startKg) { exercise = null }
    }

    @Composable
    private fun Home(open: (String) -> Unit) {
        ScalingLazyColumn(Modifier.fillMaxSize()) {
            item { Text("RepWave", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Color.White.copy(alpha = .9f)) }
            item { ListHeader { Text("Start a set") } }
            items(DEFAULTS) { name ->
                Chip(onClick = { open(name) }, label = { Text(name, maxLines = 2) }, colors = ChipDefaults.secondaryChipColors(), modifier = Modifier.fillMaxWidth())
            }
            item { Text("Start from your phone: Train › Start on watch", fontSize = 11.sp, textAlign = TextAlign.Center, color = Color.Gray, modifier = Modifier.padding(8.dp)) }
        }
    }

    @Composable
    private fun SetScreen(name: String, autoStart: Boolean, startKg: Double, back: () -> Unit) {
        var phase by remember { mutableStateOf(Phase.Ready) }
        var threshold by remember { mutableDoubleStateOf(0.4) }
        var count by remember { mutableIntStateOf(3) }
        var kg by remember { mutableDoubleStateOf(if (startKg > 0) startKg else lastWeight(name)?.first ?: 0.0) }
        var rpe by remember { mutableDoubleStateOf(lastWeight(name)?.second ?: 8.0) }
        var auto by remember { mutableIntStateOf(0) }
        var rest by remember { mutableIntStateOf(0) }
        var started by remember { mutableStateOf(Instant.now()) }
        val r by reps; val hr by bpm

        fun begin() { phase = Phase.Countdown; count = 3 }
        LaunchedEffect(Unit) { if (autoStart) begin() }
        LaunchedEffect(phase, r) { Link.sendLive(this@MainActivity, name, r, phase.name.lowercase(), hr) }
        LaunchedEffect(phase) {
            when (phase) {
                Phase.Countdown -> { while (count > 0) { buzz(15); delay(1000); count-- }; started = Instant.now(); startCounting(threshold, 0.8); buzz(80); phase = Phase.Recording }
                Phase.Review -> { auto = 5; while (auto > 0) { delay(1000); if (phase != Phase.Review || auto == 0) return@LaunchedEffect; auto-- }
                    if (r > 0) { saveSet(name, r, kg, rpe, started); rest = 60; phase = Phase.Rest } }
                Phase.Rest -> { while (rest > 0) { delay(1000); if (phase != Phase.Rest) return@LaunchedEffect; rest-- }; buzz(200); begin() }
                else -> {}
            }
        }
        DisposableEffect(Unit) { onDispose { stopCounting(); Link.sendLive(this@MainActivity, name, 0, "done", null) } }

        ScalingLazyColumn(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            item { Text(name, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, color = Color.White.copy(alpha = .75f)) }
            when (phase) {
                Phase.Ready -> {
                    item { Text("Peak ${"%.2f".format(threshold)} g", fontSize = 13.sp) }
                    item { Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(onClick = { threshold = (threshold - 0.05).coerceAtLeast(0.05) }, colors = ButtonDefaults.secondaryButtonColors()) { Text("−") }
                        Button(onClick = { threshold = (threshold + 0.05).coerceAtMost(1.0) }, colors = ButtonDefaults.secondaryButtonColors()) { Text("+") } } }
                    item { Chip(onClick = { begin() }, label = { Text("Start set", fontWeight = FontWeight.Bold) }, colors = ChipDefaults.primaryChipColors(backgroundColor = Green, contentColor = Color.Black), modifier = Modifier.fillMaxWidth()) }
                    item { Chip(onClick = { reps.intValue = 0; started = Instant.now(); phase = Phase.Review }, label = { Text("Log manually") }, colors = ChipDefaults.secondaryChipColors(), modifier = Modifier.fillMaxWidth()) }
                    item { CompactChip(onClick = back, label = { Text("Back") }) }
                }
                Phase.Countdown -> item { Text("$count", fontSize = 64.sp, fontWeight = FontWeight.Bold, color = Pink) }
                Phase.Recording -> {
                    item { Text("$r", fontSize = 64.sp, fontWeight = FontWeight.Bold, color = Green) }
                    hr?.let { item { Text("♥ $it bpm", color = Pink, fontSize = 14.sp) } }
                    item { Chip(onClick = { stopCounting(); phase = Phase.Review }, label = { Text("End set", fontWeight = FontWeight.Bold) },
                        colors = ChipDefaults.primaryChipColors(backgroundColor = Orange.copy(alpha = .25f), contentColor = Orange), modifier = Modifier.fillMaxWidth()) }
                }
                Phase.Review -> {
                    item { Stepper("${r} reps", { auto = 0; reps.intValue = (r - 1).coerceAtLeast(0) }, { auto = 0; reps.intValue = r + 1 }) }
                    item { Stepper("${"%.1f".format(kg)} kg", { auto = 0; kg = (kg - 0.5).coerceAtLeast(0.0) }, { auto = 0; kg += 0.5 }) }
                    item { Stepper("RPE ${"%.1f".format(rpe)}", { auto = 0; rpe = (rpe - 0.5).coerceAtLeast(1.0) }, { auto = 0; rpe = (rpe + 0.5).coerceAtMost(10.0) }) }
                    item { Chip(onClick = { auto = 0; saveSet(name, r, kg, rpe, started); rest = 60; phase = Phase.Rest }, enabled = r > 0,
                        label = { Text(if (auto > 0) "Save set · $auto" else "Save set", fontWeight = FontWeight.Bold) },
                        colors = ChipDefaults.primaryChipColors(backgroundColor = Green, contentColor = Color.Black), modifier = Modifier.fillMaxWidth()) }
                    item { CompactChip(onClick = { auto = 0; phase = Phase.Ready }, label = { Text("Discard") }) }
                }
                Phase.Rest -> {
                    item { Text("Rest", fontSize = 13.sp) }
                    item { Text("%d:%02d".format(rest / 60, rest % 60), fontSize = 44.sp, fontWeight = FontWeight.Bold) }
                    item { Box(Modifier.fillMaxWidth().background(Sunset, RoundedCornerShape(50)).padding(1.dp)) {
                        Chip(onClick = { begin() }, label = { Text("Start now", fontWeight = FontWeight.Bold) },
                            colors = ChipDefaults.primaryChipColors(backgroundColor = Color.Transparent, contentColor = Color.White), modifier = Modifier.fillMaxWidth()) } }
                    item { CompactChip(onClick = { phase = Phase.Ready }, label = { Text("Stop resting") }) }
                    item { CompactChip(onClick = back, label = { Text("Finish workout") }) }
                }
            }
        }
    }

    @Composable
    private fun Stepper(label: String, minus: () -> Unit, plus: () -> Unit) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(label, fontSize = 15.sp)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = minus, colors = ButtonDefaults.secondaryButtonColors(), modifier = Modifier.size(44.dp)) { Text("−") }
                Button(onClick = plus, colors = ButtonDefaults.secondaryButtonColors(), modifier = Modifier.size(44.dp)) { Text("+") }
            }
        }
    }
}
