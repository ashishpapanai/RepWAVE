package dev.repwave.share

import android.annotation.SuppressLint
import android.app.Activity
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject

/**
 * Posts a workout through Strava's own website, in a web view the person signed in to (no API keys).
 * Same steps as the iPhone app (Apple/Phone/StravaPoster.swift), which also holds the page scripts:
 * 1. the .fit goes into the upload page, 2. title and sport are set and saved, 3. the activity's edit page
 * gets the description and the picture, 4. the edit page is read again to check what Strava kept.
 * The web view stays behind the app and only comes forward for signing in or finishing by hand.
 * Everything here runs on the main thread.
 */
class StravaPoster(
    private val activity: Activity,
    private val onStep: (String) -> Unit,
    private val onActivity: (key: String, id: String?) -> Unit,
    /** The post's own file or picture, for Strava's file button when finishing by hand. */
    private val fileFor: (photo: Boolean) -> Uri?,
) {
    class Post(val key: String, val title: String, val text: String, val file: String, val photo: String?, val canSkip: Boolean)
    class Result(val phase: String, val activity: String?, val photo: Boolean = false)

    private class ByHand(message: String) : Exception(message)
    private class Duplicate(val id: String?) : Exception()
    /** Strava takes no more uploads for now. */
    private class Limit : Exception()
    /** The remembered activity is no longer on Strava (deleted there). */
    private class Gone : Exception()
    private enum class Choice { CONTINUE, SKIP, CLOSE }

    private val base = "https://www.strava.com"
    private val scripts: Map<String, String> = activity.assets.open("strava-pages.js").bufferedReader().readText()
        .split(Regex("(?m)^//# ")).drop(1).associate { it.substringBefore('\n').trim() to it.substringAfter('\n') }
    private var id: String? = null
    private var step = ""
    private var loadError: String? = null
    private var status = 200
    private var mobile = false
    private var calls = 0
    private var choice: CompletableDeferred<Choice>? = null

    // MARK: Screen

    private val dark = activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    private val ink = if (dark) Color.WHITE else Color.BLACK
    private val web = WebView(activity)
    private val phoneAgent: String = web.settings.userAgentString
    private val desktopAgent = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) " +
        (Regex("Chrome/[\\d.]+").find(phoneAgent)?.value ?: "Chrome/130.0.0.0") + " Safari/537.36"
    private val banner = TextView(activity).apply { setTextColor(ink); textSize = 14f; setPadding(dp(16), dp(4), dp(16), dp(10)) }
    private val skip = button("Skip") { choice?.complete(Choice.SKIP) }
    private val next = button("Continue") { choice?.complete(Choice.CONTINUE) }
    private val screen = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        val bar = LinearLayout(activity).apply { gravity = Gravity.CENTER_VERTICAL }
        bar.addView(button("Close") { close() })
        bar.addView(View(activity), LinearLayout.LayoutParams(0, 1, 1f))
        bar.addView(skip); bar.addView(next)
        addView(bar); addView(banner)
        addView(web, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
    }
    private val root: FrameLayout = activity.findViewById(android.R.id.content)
    /** The web view is in front, waiting for the person. */
    val waiting: Boolean get() = choice != null
    fun close() { choice?.complete(Choice.CLOSE) }
    /** Back: the previous page, or close. */
    fun back() { if (web.canGoBack()) web.goBack() else close() }

    init {
        setUp()
        ViewCompat.setOnApplyWindowInsetsListener(screen) { v, insets ->
            val i = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime())
            v.setPadding(i.left, i.top, i.right, i.bottom)
            insets
        }
        // Behind the app, but in the window: Android pauses pages that aren't.
        root.addView(screen, 0, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        screen.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        ViewCompat.requestApplyInsets(screen)
    }

    private fun dp(v: Int) = (v * activity.resources.displayMetrics.density).toInt()
    private fun button(label: String, tap: () -> Unit) = Button(activity, null, android.R.attr.borderlessButtonStyle).apply {
        text = label; isAllCaps = false; setTextColor(ink); setOnClickListener { tap() }
    }

    private fun ask(message: String, action: String, canSkip: Boolean): CompletableDeferred<Choice> {
        banner.text = message; next.text = action
        skip.visibility = if (canSkip) View.VISIBLE else View.GONE
        screen.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
        screen.setBackgroundColor(if (dark) Color.rgb(28, 28, 30) else Color.WHITE)
        screen.bringToFront()
        return CompletableDeferred<Choice>().also { choice = it }
    }
    private fun hide() {
        choice = null
        screen.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        screen.setBackgroundColor(Color.TRANSPARENT)   // so nothing shows next to the app
        // Everything else goes in front again, in its old order.
        val others = (0 until root.childCount).map { root.getChildAt(it) }.filter { it !== screen }
        others.forEach { it.bringToFront() }
    }
    fun destroy() {
        hide()
        CookieManager.getInstance().flush()   // stay signed in
        web.stopLoading(); root.removeView(screen); screen.removeView(web); web.destroy()
    }

    // MARK: Posting

    /** Posts one workout, or updates `existing` when it is already on Strava. */
    suspend fun deliver(post: Post, existing: String?): Result {
        id = existing
        while (true) {
            val message = try {
                return attempt(post)
            } catch (d: Duplicate) { return Result("duplicate", d.id)
            } catch (_: Limit) { return Result("limit", id)
            } catch (c: Closed) { return Result(if (c.skip) "skipped" else "closed", id)
            } catch (b: ByHand) { b.message ?: "Something went wrong." }
            val wait = ask(message, "Try again", post.canSkip)
            var picked: Choice? = null
            while (picked == null) {
                picked = withTimeoutOrNull(500) { wait.await() }
                // Saved by hand on the upload page: carry on with the description and picture.
                if (picked == null && id == null) activityId(here())?.let { keep(post, it); picked = Choice.CONTINUE }
            }
            hide()
            if (picked != Choice.CONTINUE) return Result(if (picked == Choice.SKIP) "skipped" else "closed", id)
        }
    }
    private class Closed(val skip: Boolean) : Exception()

    private suspend fun attempt(post: Post): Result {
        var new = id == null
        if (new) upload(post)
        try { return details(post) } catch (_: Gone) {}
        if (new) delay(3000)   // just created: Strava may need a moment
        else { keep(post, null); new = true; upload(post) }
        try { return details(post) } catch (_: Gone) {
            throw ByHand("The workout was uploaded, but Strava can't open it for editing yet. Tap Try again in a minute.")
        }
    }

    private fun keep(post: Post, value: String?) { id = value; onActivity(post.key, value) }
    private fun step(text: String) { step = text; onStep(text) }

    private suspend fun upload(post: Post) {
        step("Opening Strava…")
        open("/upload/select", post, mustExist = false) { it.startsWith("/upload") }
        step("Uploading the workout…")
        if (js("attach", "selector" to "#uploadFile input[type=file]", "b64" to post.file, "name" to "repwave.fit", "type" to "application/octet-stream") != "ok")
            throw ByHand("Strava's upload page looks different. Choose the file there: RepWave hands over your workout.")
        val state = poll(90) { js("uploadState")?.takeIf { it != "wait" } }
        if (state == "limit") throw Limit()
        if (state != null && state.startsWith("error:")) {
            val dup = state.removePrefix("error:").substringBefore('|'); val why = state.substringAfter('|', "upload failed")
            if (why.contains("duplicate", ignoreCase = true)) throw Duplicate(dup.ifEmpty { null })
            throw ByHand("Strava says: $why")
        }
        if (state != "ready") throw ByHand("Strava is taking long to read the workout. Save it here when it appears.")
        // No answer can mean the click already opened the next page, so only "missing" stops here.
        if (js("saveUpload", "title" to post.title, "text" to post.text) == "missing") throw ByHand("Tap Save & View on Strava's page to finish.")
        step("Saving on Strava…")
        for (i in 0 until 300) {
            val at = here()
            activityId(at)?.let { keep(post, it); return }
            if (i % 10 == 9 && at?.startsWith("/upload") == true && js("saveFailed") == "yes") break
            delay(100)
        }
        throw ByHand("Strava didn't confirm the save. Check the page below.")
    }

    private suspend fun details(post: Post): Result {
        val edit = "/activities/$id/edit"
        step("Adding exercises…")
        open(edit, post, mustExist = true) { it == edit }
        if (pageMissing()) throw Gone()
        val filled = js("fillEdit", "title" to post.title, "text" to post.text)
        if (filled == "missing" && pageMissing()) throw Gone()
        if (filled != "ok") throw ByHand("The workout is on Strava, but its description could not be filled in.")
        if (post.photo != null && js("mediaCount") == "0") {
            step("Adding the picture…")
            if (js("attach", "selector" to "[data-react-class=MediaUploader] input[type=file]", "b64" to post.photo, "name" to "repwave.jpg", "type" to "image/jpeg") == "ok")
                js("photoSettled")
        }
        step("Saving on Strava…")
        if (js("saveEdit") == "missing") throw ByHand("Tap Save on Strava's page to finish.")
        poll(30) { here()?.takeIf { !it.endsWith("/edit") } } ?: throw ByHand("Strava didn't confirm the save. Tap Save on the page below.")

        step("Checking…")
        val kept = js("check", "path" to edit, "title" to post.title, "text" to post.text) ?: ""
        if (!kept.startsWith("ok")) throw ByHand("Strava didn't keep the title or description. Check them on the page below.")
        return Result("done", id, post.photo == null || (kept.drop(2).toIntOrNull() ?: 0) > 0)
    }

    // MARK: Pages

    /** Loads a page (desktop layout) and waits for it. Shows the sign-in page first when Strava asks for it. */
    private suspend fun open(path: String, post: Post, mustExist: Boolean, ok: (String) -> Boolean) {
        load(path, phone = false)
        var ticks = 0; var lost = false
        var signIn: CompletableDeferred<Choice>? = null
        try {
            while (true) {
                delay(100); ticks++
                if (signIn == null) {
                    loadError?.let { throw ByHand("Couldn't reach Strava: $it") }
                    if (ticks > 450) throw ByHand("Strava is not responding.")
                } else if (signIn.isCompleted) {
                    val picked = signIn.await()
                    if (picked != Choice.CONTINUE) throw Closed(picked == Choice.SKIP)
                    hide(); signIn = null; ticks = 0; load(path, phone = false); continue
                } else if (ticks % 5 == 0) {
                    js("rememberMe")
                    // Signing in can end on Strava's "page not found": carry on to the page we wanted.
                    if (!lost && pageMissing()) { lost = true; hide(); signIn = null; ticks = 0; load(path, phone = false); continue }
                }
                val at = here() ?: continue
                if (!mobile && ok(at)) {
                    if (!mustExist && pageMissing()) throw ByHand("Strava's upload page is missing. Try again later.")
                    CookieManager.getInstance().flush()   // stay signed in
                    return
                }
                if (listOf("/login", "/register", "/session").any { at.startsWith(it) }) {
                    if (signIn == null) {
                        signIn = ask("Sign in with your email and keep Remember me ticked, so you stay signed in. If Strava refuses, wait before trying again: it limits sign-ins. Google sign-in may not work here.", "Continue", post.canSkip)
                        load("/login", phone = true)   // the phone layout fits the screen
                    }
                } else if (signIn != null) {
                    if (at == "/" || signedIn.any { at == it || at.startsWith("$it/") }) { hide(); signIn = null; ticks = 0; load(path, phone = false) }
                } else if (mustExist) throw Gone()
                else throw ByHand("Strava opened a different page than expected.")
            }
        } finally { if (signIn != null) hide() }
    }
    private val signedIn = listOf("/dashboard", "/onboarding", "/athlete", "/athletes", "/feed", "/upload")

    private suspend fun load(path: String, phone: Boolean) {
        evaluate("window.__repwaveOld = 1")   // marks the page being left, see here()
        web.stopLoading()
        mobile = phone; loadError = null; status = 200
        web.settings.userAgentString = if (phone) phoneAgent else desktopAgent   // the phone site has no upload page
        web.loadUrl(base + path)
    }

    /** The path of the Strava page that has arrived, or null while the old page is still showing. */
    private suspend fun here(): String? {
        // Strava's desktop pages need a wide window; WebView has no "desktop site" switch for that.
        val wide = if (mobile) "" else "const v = document.querySelector('meta[name=viewport]'); if (v && v.content !== 'width=1100') v.content = 'width=1100';"
        val at = evaluate("(() => { if (window.__repwaveOld || location.origin !== '$base') return null; $wide return location.pathname })()")
        return JSONArray("[$at]").opt(0) as? String
    }
    private suspend fun pageMissing() = status == 404 || status == 410 || js("notFound") == "yes"

    private fun activityId(path: String?) = path?.let { Regex("^/activities/(\\d+)(/|$)").find(it)?.groupValues?.get(1) }

    private suspend fun <T : Any> poll(seconds: Int, look: suspend () -> T?): T? = withTimeoutOrNull(seconds * 1000L) {
        var found = look()
        while (found == null) { delay(200); found = look() }
        found
    }

    private suspend fun evaluate(code: String): String {
        val out = CompletableDeferred<String>()
        web.evaluateJavascript(code) { out.complete(it ?: "null") }
        return withTimeoutOrNull(5000) { out.await() } ?: "null"
    }

    /** Runs a page script and waits for its answer. null when it failed or the page changed meanwhile. */
    private suspend fun js(name: String, vararg args: Pair<String, String>): String? {
        val slot = "r${++calls}"
        val values = args.joinToString(",") { JSONObject.quote(it.second) }
        evaluate("""(() => { const out = window.__repwave ||= {}; out.$slot = 0;
            (async function (${args.joinToString(",") { it.first }}) {
            ${scripts.getValue(name)}
            })($values).then(v => { out.$slot = [String(v ?? '')] }, e => { out.$slot = [] }) })()""")
        return withTimeoutOrNull(100_000) {
            while (true) {
                val v = JSONArray("[${evaluate("window.__repwave ? window.__repwave.$slot : null")}]").opt(0)
                if (v is JSONArray) return@withTimeoutOrNull if (v.length() > 0) v.getString(0) else null
                if (v !is Number) return@withTimeoutOrNull null
                delay(100)
            }
            @Suppress("UNREACHABLE_CODE") null
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun setUp() {
        CookieManager.getInstance().setAcceptCookie(true)
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            useWideViewPort = true
            loadWithOverviewMode = true
            builtInZoomControls = true
            displayZoomControls = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            allowFileAccess = false
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = request.url.scheme != "https"
            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) loadError = error.description.toString()
            }
            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame) status = response.statusCode
            }
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                loadError = "the page stopped. Close this and post again."
                choice?.complete(Choice.CLOSE)
                return true   // otherwise Android closes the whole app
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(view: WebView, done: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
                done.onReceiveValue(fileFor(view.url?.contains("/upload") != true)?.let { arrayOf(it) })
                return true
            }
        }
    }
}
