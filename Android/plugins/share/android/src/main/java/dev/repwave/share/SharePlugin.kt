package dev.repwave.share

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Base64
import android.view.WindowManager
import androidx.activity.OnBackPressedCallback
import androidx.core.content.FileProvider
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.File

/** Strava posts (see StravaPoster), the share sheet and saving pictures: Android's web view has none of these. */
@CapacitorPlugin(name = "RepWaveShare")
class SharePlugin : Plugin() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var poster: StravaPoster? = null
    private var job: Job? = null
    private var post: StravaPoster.Post? = null
    private val back = object : OnBackPressedCallback(false) {
        override fun handleOnBackPressed() {
            // Strava's page is in front: go back there. While it works in the background, stay.
            poster?.let { if (it.waiting) it.back() }
        }
    }

    override fun load() { activity.runOnUiThread { activity.onBackPressedDispatcher.addCallback(activity, back) } }
    override fun handleOnDestroy() { scope.cancel(); poster?.destroy(); poster = null }

    /**
     * Posts one workout to Strava. Resolves with {phase: done | duplicate | limit | skipped | closed, activity, photo}.
     * Sends "stravaStep" {text} on the way, and "stravaActivity" {key, id} as soon as the activity exists or is gone.
     */
    @PluginMethod
    fun post(call: PluginCall) {
        val key = call.getString("key"); val title = call.getString("title"); val file = call.getString("file")
        if (key == null || title == null || file == null) { call.reject("key, title and file are required"); return }
        val p = StravaPoster.Post(key, title, call.getString("text") ?: "", file, call.getString("photo"), call.getBoolean("canSkip") ?: false)
        scope.launch {
            if (job?.isActive == true) { call.reject("Another workout is being posted"); return@launch }
            job = scope.launch {
                try {
                    post = p
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    back.isEnabled = true
                    val s = poster ?: StravaPoster(activity,
                        onStep = { notifyListeners("stravaStep", JSObject().put("text", it)) },
                        onActivity = { k, id -> notifyListeners("stravaActivity", JSObject().put("key", k).put("id", id)) },
                        fileFor = { photo -> runCatching { handOver(photo) }.getOrNull() },
                    ).also { poster = it }
                    val r = s.deliver(p, call.getString("activity"))
                    call.resolve(JSObject().put("phase", r.phase).put("activity", r.activity).put("photo", r.photo))
                } catch (e: CancellationException) {
                    call.resolve(JSObject().put("phase", "closed"))
                    throw e
                } catch (e: Exception) { call.reject(e.message ?: "Couldn't post to Strava")
                } finally {
                    back.isEnabled = false
                    activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
            }
        }
    }

    /** Stops a post that is running and lets go of Strava's page. */
    @PluginMethod
    fun finish(call: PluginCall) {
        scope.launch {
            job?.cancel(); job?.join()
            poster?.destroy(); poster = null; post = null
            call.resolve()
        }
    }

    /** Opens an activity in the Strava app, or the browser. */
    @PluginMethod
    fun view(call: PluginCall) {
        val id = call.getString("activity")
        if (id == null || !id.all(Char::isDigit)) { call.reject("activity is required"); return }
        try { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.strava.com/activities/$id"))); call.resolve() }
        catch (e: ActivityNotFoundException) { call.reject("No app can open Strava") }
    }

    /** Share sheet for {text} and/or a file {name, type, data: base64}. */
    @PluginMethod
    fun share(call: PluginCall) {
        try {
            val send = Intent(Intent.ACTION_SEND).setType(call.getString("type") ?: "text/plain")
            call.getString("text")?.let { send.putExtra(Intent.EXTRA_TEXT, it) }
            call.getString("data")?.let {
                val uri = shared(call.getString("name") ?: "repwave", it)
                send.putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                send.clipData = ClipData.newRawUri(null, uri)
            }
            activity.startActivity(Intent.createChooser(send, null))
            call.resolve()
        } catch (e: Exception) { call.reject(e.message ?: "Couldn't share") }
    }

    /** Saves a picture {name, type, data: base64} to the phone's gallery. */
    @PluginMethod
    fun savePicture(call: PluginCall) {
        val data = call.getString("data"); val type = call.getString("type") ?: "image/png"
        if (data == null || !type.startsWith("image/")) { call.reject("A picture is required"); return }
        if (Build.VERSION.SDK_INT < 29) { call.reject("Use Share image to save it on this Android version"); return }
        scope.launch(Dispatchers.IO) {
            val store = context.contentResolver
            var uri: Uri? = null
            try {
                uri = store.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, call.getString("name") ?: "repwave.png")
                    put(MediaStore.Images.Media.MIME_TYPE, type)
                    put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/RepWave")
                }) ?: throw IllegalStateException("Couldn't save the picture")
                (store.openOutputStream(uri) ?: throw IllegalStateException("Couldn't save the picture")).use { it.write(Base64.decode(data, Base64.DEFAULT)) }
                call.resolve()
            } catch (e: Exception) {
                uri?.let { runCatching { store.delete(it, null, null) } }
                call.reject(e.message ?: "Couldn't save the picture")
            }
        }
    }

    private fun handOver(photo: Boolean): Uri? = post?.let { p ->
        if (photo) p.photo?.let { shared("repwave.jpg", it) } else shared("repwave.fit", p.file)
    }
    /** A file other apps can read once it is shared with them (Capacitor's own FileProvider covers the cache folder). */
    private fun shared(name: String, base64: String): Uri {
        val folder = File(context.cacheDir, "shared").apply { mkdirs() }
        val file = File(folder, File(name).name)
        file.writeBytes(Base64.decode(base64, Base64.DEFAULT))
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
    }
}
