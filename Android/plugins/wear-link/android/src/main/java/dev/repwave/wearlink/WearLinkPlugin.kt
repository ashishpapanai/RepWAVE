package dev.repwave.wearlink

import com.getcapacitor.JSArray
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import org.json.JSONObject

/**
 * Link to the RepWave Wear OS app (same protocol as the Apple Watch link):
 *  start(exercise, cue, kg) → message /repwave/start, which opens the watch app and begins the set
 *  "live" events ← message /repwave/live while a set runs
 *  takeSets() ← data items /repwave/set/<id> the watch saved (delivered even after being out of range)
 */
@CapacitorPlugin(name = "WearLink")
class WearLinkPlugin : Plugin(), MessageClient.OnMessageReceivedListener {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun load() { Wearable.getMessageClient(context).addListener(this) }
    override fun handleOnDestroy() { Wearable.getMessageClient(context).removeListener(this) }

    override fun onMessageReceived(e: MessageEvent) {
        if (e.path != "/repwave/live") return
        runCatching { notifyListeners("live", JSObject(String(e.data))) }
    }

    /** {watches: [{id, name, installed}]}: watches connected right now, and whether RepWave is on them. */
    @PluginMethod
    fun status(call: PluginCall) {
        scope.launch {
            try {
                val list = JSArray()
                val withApp = runCatching {
                    Wearable.getCapabilityClient(context).getCapability("repwave_watch", com.google.android.gms.wearable.CapabilityClient.FILTER_ALL).await().nodes.map { it.id }.toSet()
                }.getOrDefault(emptySet())
                for (n in Wearable.getNodeClient(context).connectedNodes.await())
                    list.put(JSObject().put("id", n.id).put("name", n.displayName).put("installed", n.id in withApp))
                call.resolve(JSObject().put("watches", list))
            } catch (e: Exception) { call.resolve(JSObject().put("watches", JSArray()).put("error", e.message)) }
        }
    }

    /** Opens RepWave's Play Store page on the watch, where it installs with one tap. */
    @PluginMethod
    fun installOnWatch(call: PluginCall) {
        scope.launch {
            try {
                val nodes = Wearable.getNodeClient(context).connectedNodes.await()
                if (nodes.isEmpty()) { call.reject("No watch connected."); return@launch }
                val intent = android.content.Intent(android.content.Intent.ACTION_VIEW)
                    .addCategory(android.content.Intent.CATEGORY_BROWSABLE)
                    .setData(android.net.Uri.parse("market://details?id=" + context.packageName))
                val helper = androidx.wear.remote.interactions.RemoteActivityHelper(context)
                // Returns a ListenableFuture (not a Play Services Task): wait for it off the main thread.
                for (n in nodes) kotlinx.coroutines.withContext(Dispatchers.IO) { helper.startRemoteActivity(intent, n.id).get() }
                call.resolve(JSObject().put("opened", nodes.size))
            } catch (e: Exception) { call.reject(e.message ?: "Couldn't open the Play Store on the watch") }
        }
    }

    @PluginMethod
    fun start(call: PluginCall) {
        val body = JSONObject().put("exercise", call.getString("exercise") ?: "").put("cue", call.getString("cue") ?: "")
            .put("kg", call.getDouble("kg") ?: 0.0).put("sent", System.currentTimeMillis())
        scope.launch {
            try {
                val nodes = Wearable.getNodeClient(context).connectedNodes.await()
                if (nodes.isEmpty()) { call.reject("No watch connected. Open RepWave on your Wear OS watch, near this phone."); return@launch }
                for (n in nodes) Wearable.getMessageClient(context).sendMessage(n.id, "/repwave/start", body.toString().toByteArray()).await()
                call.resolve(JSObject().put("sent", nodes.size))
            } catch (e: Exception) { call.reject(e.message ?: "Couldn't reach the watch") }
        }
    }

    /** Returns the sets the watch saved since last time ({sets: [json...]}) and clears them. */
    @PluginMethod
    fun takeSets(call: PluginCall) {
        scope.launch {
            try {
                val client = Wearable.getDataClient(context)
                val items = client.dataItems.await()
                val out = JSArray()
                val done = mutableListOf<android.net.Uri>()
                for (item in items) {
                    val path = item.uri.path ?: continue
                    if (!path.startsWith("/repwave/set/")) continue
                    val json = com.google.android.gms.wearable.DataMapItem.fromDataItem(item).dataMap.getString("json") ?: continue
                    out.put(JSObject(json)); done += item.uri
                }
                items.release()
                for (u in done) client.deleteDataItems(u).await()
                call.resolve(JSObject().put("sets", out))
            } catch (e: Exception) { call.reject(e.message ?: "Couldn't read sets from the watch") }
        }
    }
}
