package io.github.ashishpapanai.repwave.wear

import android.content.Context
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import org.json.JSONObject

/** A set the phone asked the watch to start. */
data class StartRequest(val exercise: String, val cue: String, val kg: Double, val sent: Long)

/**
 * Talks to the RepWave phone app over the Wear OS Data Layer (same protocol as the Apple Watch link):
 *  phone → watch  message /repwave/start  {exercise, cue, kg, sent}
 *  watch → phone  message /repwave/live   {exercise, reps, phase, bpm}
 *  watch → phone  data item /repwave/set/<id> {id, timestamp, exercise, reps, weight_kg, rpe, hr_avg, hr_max}
 * Sets are data items, so they reach the phone even if it was out of range when saved.
 */
object Link {
    val start = MutableStateFlow<StartRequest?>(null)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun receiveStart(json: String) {
        val o = runCatching { JSONObject(json) }.getOrNull() ?: return
        val sent = o.optLong("sent", System.currentTimeMillis())
        if (System.currentTimeMillis() - sent > 120_000) return      // stale
        start.value = StartRequest(o.optString("exercise"), o.optString("cue"), o.optDouble("kg", 0.0), sent)
    }

    fun sendLive(context: Context, exercise: String, reps: Int, phase: String, bpm: Int?) = scope.launch {
        val body = JSONObject().put("exercise", exercise).put("reps", reps).put("phase", phase).apply { bpm?.let { put("bpm", it) } }
        runCatching {
            val nodes = Wearable.getNodeClient(context).connectedNodes.await()
            for (n in nodes) Wearable.getMessageClient(context).sendMessage(n.id, "/repwave/live", body.toString().toByteArray()).await()
        }
    }

    fun sendSet(context: Context, set: JSONObject) = scope.launch {
        runCatching {
            val req = PutDataMapRequest.create("/repwave/set/" + set.getString("id")).apply {
                dataMap.putString("json", set.toString())
            }.asPutDataRequest().setUrgent()
            Wearable.getDataClient(context).putDataItem(req).await()
        }
    }
}
