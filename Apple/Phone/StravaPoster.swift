#if !APPSTORE   // The App Store build shares the workout file instead (see ExportSheet).
import Foundation
import WebKit

/// Posts a workout through Strava's own website, in a web view the person signed in to (no API keys):
/// 1. the .fit goes into the upload page, 2. title and sport are set and saved, 3. the activity's edit page
/// gets the description and the picture, 4. the edit page is read again to check what Strava kept.
/// If a page isn't what we expect it stops and shows Strava's page, so nothing is claimed that didn't happen.
@MainActor
final class StravaPoster: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    struct Post { var key: String, title: String, text: String, file: Data, photo: Data? }
    enum Phase: Equatable {
        case ready, working(String), signIn
        case byHand(String)              // Strava's page is shown to finish there
        case duplicate(String?)          // Strava already has this workout (its id, when it says)
        case limit                       // Strava takes no more uploads for now
        case done(photo: Bool)
    }
    private struct Stop: Error { let phase: Phase }
    /// The remembered activity is no longer on Strava (deleted there).
    private struct Gone: Error {}

    @Published private(set) var phase = Phase.ready
    /// The Strava activity, once it exists. Posting again then updates it instead of adding another.
    @Published private(set) var activity: String?
    let web: WKWebView
    private let base: URL
    /// Called with a post's key when its activity is created, chosen or found to be gone (nil).
    private let onActivity: (String, String?) -> Void
    private var post: Post?
    private var task: Task<Void, Never>?
    private var loadError: String?
    /// The page Strava actually answered with. `web.url` already changes while a page is only requested.
    private var arrived: URL?
    /// The answer to the last page load. Strava keeps the address of a missing page, so the address alone says nothing.
    private var status = 200
    private var mobile = false

    init(activity: String? = nil, base: URL = URL(string: "https://www.strava.com")!, onActivity: @escaping (String, String?) -> Void = { _, _ in }) {
        self.activity = activity
        self.base = base
        self.onActivity = onActivity
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1100, height: 900))
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
    }

    var activityURL: URL? { activity.map { base.appending(path: "activities/\($0)") } }

    /// Posts one workout, or updates `activity` when it is already on Strava. Ends in done, duplicate or byHand.
    @discardableResult
    func deliver(_ post: Post, activity id: String?) async -> Phase {
        self.post = post
        activity = id
        do {
            var new = activity == nil
            if new { try await upload(post) }
            do { try await details(post) } catch is Gone {
                if new { try await Task.sleep(for: .seconds(3)) }   // just created: Strava may need a moment
                else { setActivity(nil); new = true; try await upload(post) }
                do { try await details(post) } catch is Gone {
                    throw Stop(phase: .byHand("The workout was uploaded, but Strava can't open it for editing yet. Tap Try again in a minute."))
                }
            }
        } catch let stop as Stop { phase = stop.phase
        } catch { if !Task.isCancelled { phase = .byHand("Something went wrong: \(error.localizedDescription)") } }
        return phase
    }
    func start(_ post: Post) { run { await self.deliver(post, activity: self.activity) } }
    /// Runs work that `cancel` can stop; `retry` runs it again (after signing in or saving by hand).
    func run(_ work: @escaping () async -> Void) {
        task?.cancel()
        again = work
        task = Task { await work() }
    }
    private var again: (() async -> Void)?
    func retry() { if let again { run(again) } }
    func cancel() { task?.cancel(); web.stopLoading() }
    /// The person chose to update the activity Strava already had.
    func update(_ id: String) { setActivity(id); retry() }
    /// Post as a new activity (after deleting the old one on Strava).
    func forget() { setActivity(nil) }

    private func setActivity(_ id: String?) { activity = id; if let post { onActivity(post.key, id) } }

    // MARK: Steps

    private func upload(_ post: Post) async throws {
        phase = .working("Opening Strava…")
        try await open("upload/select", expecting: { $0.hasPrefix("/upload") })
        phase = .working("Uploading the workout…")
        let fit = post.file.base64EncodedString()
        guard try await js(Self.attach, ["selector": "#uploadFile input[type=file]", "b64": fit, "name": "repwave.fit", "type": "application/octet-stream"]) == "ok" else {
            throw Stop(phase: .byHand("Strava's upload page looks different. Choose the file there to add your workout."))
        }
        let state = try await poll(seconds: 90, Self.uploadState) { $0 != "wait" }
        if state == "limit" { throw Stop(phase: .limit) }
        if state?.hasPrefix("error:") == true {
            let parts = state!.dropFirst(6).split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if parts.last?.localizedCaseInsensitiveContains("duplicate") == true { throw Stop(phase: .duplicate(parts[0].isEmpty ? nil : parts[0])) }
            throw Stop(phase: .byHand("Strava says: \(parts.last ?? "upload failed")"))
        }
        guard state == "ready" else { throw Stop(phase: .byHand("Strava is taking long to read the workout. Save it here when it appears.")) }
        guard try await js(Self.saveUpload, ["title": post.title, "text": post.text]) == "ok" else {
            throw Stop(phase: .byHand("Tap Save & View on Strava's page to finish."))
        }
        phase = .working("Saving on Strava…")
        for i in 0..<300 {
            if let id = Self.activityID(arrived?.path()) { setActivity(id); return }
            if i % 10 == 9, arrived?.path().hasPrefix("/upload") == true, (try? await js(Self.saveFailed)) == "yes" { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Stop(phase: .byHand("Strava didn't confirm the save. Check the page below."))
    }

    private func details(_ post: Post) async throws {
        guard let id = activity else { return }
        phase = .working("Adding exercises…")
        let edit = "/activities/\(id)/edit"
        try await openEdit(edit)
        let filled = try await js(Self.fillEdit, ["title": post.title, "text": post.text])
        if filled == "missing", await pageMissing() { throw Gone() }
        guard filled == "ok" else {
            throw Stop(phase: .byHand("The workout is on Strava, but its description could not be filled in."))
        }
        if let photo = post.photo, try await js(Self.mediaCount) == "0" {
            phase = .working("Adding the picture…")
            if try await js(Self.attach, ["selector": "[data-react-class=MediaUploader] input[type=file]", "b64": photo.base64EncodedString(), "name": "repwave.jpg", "type": "image/jpeg"]) == "ok" {
                _ = try await js(Self.photoSettled)
            }
        }
        phase = .working("Saving on Strava…")
        guard try await js(Self.saveEdit) == "ok" else { throw Stop(phase: .byHand("Tap Save on Strava's page to finish.")) }
        var left = false
        for _ in 0..<300 where !left {
            try await Task.sleep(for: .milliseconds(100))
            left = arrived?.path().hasSuffix("/edit") == false   // answered; no need to wait for the whole page
        }
        guard left else { throw Stop(phase: .byHand("Strava didn't confirm the save. Tap Save on the page below.")) }

        phase = .working("Checking…")
        let kept = try await js(Self.check, ["path": edit, "title": post.title, "text": post.text]) ?? ""
        guard kept.hasPrefix("ok") else {
            throw Stop(phase: .byHand("Strava didn't keep the title or description. Check them on the page below."))
        }
        let media = Int(kept.dropFirst(2)) ?? 0
        phase = .done(photo: post.photo == nil || media > 0)
    }

    private func openEdit(_ path: String) async throws {
        try await open(String(path.dropFirst()), expecting: { $0 == path }, elsewhere: { Gone() })
        if await pageMissing() { throw Gone() }
    }

    // MARK: Pages

    /// Loads a page (desktop layout) and waits for it. Shows the sign-in page first when Strava asks for it.
    private func open(_ path: String, expecting ok: (String) -> Bool, elsewhere: (() -> Error)? = nil) async throws {
        let resume = phase
        load(path, mobile: false)
        var ticks = 0, lost = false
        while true {
            try await Task.sleep(for: .milliseconds(100))
            if phase == .signIn, ticks % 5 == 0 {
                _ = try? await web.callAsyncJavaScript(Self.rememberMe, arguments: [:], in: nil, contentWorld: .defaultClient)
                // Signing in can end on Strava's "page not found": carry on to the page we wanted.
                if !lost, !web.isLoading, await pageMissing() { lost = true; phase = resume; ticks = 0; load(path, mobile: false); continue }
            }
            if let e = loadError, phase != .signIn { throw Stop(phase: .byHand("Couldn't reach Strava: \(e)")) }
            ticks += 1
            if ticks > 450, phase != .signIn { throw Stop(phase: .byHand("Strava is not responding.")) }
            // Signing in changes pages without a full load, so there the address bar counts.
            guard let url = phase == .signIn && !web.isLoading ? web.url : arrived, url.host() == base.host() else { continue }
            let here = url.path()
            if !mobile, ok(here) {
                if elsewhere == nil, await pageMissing() { throw Stop(phase: .byHand("Strava's upload page is missing. Try again later.")) }
                phase = resume; return
            }
            if here.hasPrefix("/login") || here.hasPrefix("/register") || here.hasPrefix("/session") {
                if phase != .signIn { phase = .signIn; load("login", mobile: true) }   // the phone layout fits the screen
            } else if phase == .signIn {
                if Self.signedInPaths.contains(where: { here == $0 || here.hasPrefix($0 + "/") }) { phase = resume; ticks = 0; load(path, mobile: false) }
            } else if let elsewhere { throw elsewhere() }
            else { throw Stop(phase: .byHand("Strava opened a different page than expected.")) }
        }
    }
    private static let signedInPaths = ["/", "/dashboard", "/onboarding", "/athlete", "/athletes", "/feed", "/upload"]

    /// "I'm signed in" button, when Strava lands on a page we don't recognise.
    func continueAfterSignIn() { retry() }

    private func load(_ path: String, mobile: Bool) {
        self.mobile = mobile
        loadError = nil
        arrived = nil
        status = 200
        web.load(URLRequest(url: base.appending(path: path)))
    }

    private func pageMissing() async -> Bool {
        if status == 404 || status == 410 { return true }
        return (try? await web.callAsyncJavaScript(Self.notFound, arguments: [:], in: nil, contentWorld: .defaultClient)) as? String == "yes"
    }

    static func activityID(_ path: String?) -> String? {
        guard let p = path?.split(separator: "/"), p.count >= 2, p[0] == "activities", p[1].allSatisfy(\.isNumber) else { return nil }
        return String(p[1])
    }

    private func js(_ script: String, _ args: [String: Any] = [:]) async throws -> String? {
        try Task.checkCancellation()
        return try await web.callAsyncJavaScript(script, arguments: args, in: nil, contentWorld: .defaultClient) as? String
    }
    private func poll(seconds: Double, _ script: String, until done: (String) -> Bool) async throws -> String? {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if let r = try await js(script), done(r) { return r }
            try await Task.sleep(for: .milliseconds(500))
        }
        return nil
    }

    // MARK: Scripts for Strava's pages

    private static let helpers = """
    while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
    const wait = ms => new Promise(r => setTimeout(r, ms))
    const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
    const shown = e => !!e && e.getClientRects().length > 0
    // The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
    const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
    // Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
    const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
    const same = (a, b) => (a || '').replace(/\\s+/g, ' ').trim() === (b || '').replace(/\\s+/g, ' ').trim()

    """
    /// Ticks Strava's "Remember me" once (it can be unticked again). Without it Strava's sign-in ends when the
    /// app closes, and signing in over and over runs into Strava's limit.
    private static let rememberMe = """
    for (const box of document.querySelectorAll('input[type=checkbox][name$="remember_me"]')) {
      if (box.checked) box.dataset.repwave = '1'
      else if (!box.dataset.repwave && document.readyState === 'complete') box.click()
    }
    """
    /// Strava's "Sorry, this one stays red" page, also when it is drawn without a 404 answer.
    private static let notFound = """
    return /page you.re looking for doesn.t exist/i.test(document.body?.innerText || '') ? 'yes' : 'no'
    """
    /// Puts a file into a file field, as if it had been picked there.
    private static let attach = helpers + """
    const input = await until(() => document.querySelector(selector))
    if (!input) return 'missing'
    const bytes = Uint8Array.from(atob(b64), c => c.charCodeAt(0)), data = new DataTransfer()
    data.items.add(new File([bytes], name, {type}))
    input.files = data.files
    input.dispatchEvent(new Event('input', {bubbles: true}))
    input.dispatchEvent(new Event('change', {bubbles: true}))
    return 'ok'
    """
    private static let uploadState = helpers + """
    if (/exceeded[^.]{0,40}\\buploads?\\b|upload limit|too many uploads/i.test(document.body.innerText)) return 'limit'
    const bad = [...document.querySelectorAll('#uploadProgress .message.error, #uploadFile .alert-message.error')].find(shown)
    if (bad) {
      const link = [...bad.querySelectorAll('a')].map(a => a.pathname.match(/^\\/activities\\/(\\d+)/)).find(Boolean)
      return 'error:' + (link ? link[1] : '') + '|' + bad.innerText.trim().slice(0, 200)
    }
    return shown(document.querySelector('#uploadProgress input[name=name]')) && [...document.querySelectorAll('.save-and-view')].some(ready) ? 'ready' : 'wait'
    """
    private static let saveUpload = helpers + """
    const root = document.querySelector('#uploadProgress')
    root.querySelector('.sport-type li[data-value=WeightTraining] a')?.click()
    set(root.querySelector('input[name=name]'), title)
    const about = root.querySelector('[data-react-class=ActivityDescriptionEdit] textarea')
    if (about) set(about, text)
    await wait(300)
    const save = await until(() => [...document.querySelectorAll('.save-and-view')].find(ready))
    if (!save) return 'missing'
    save.click()
    return 'ok'
    """
    private static let saveFailed = helpers + "return [...document.querySelectorAll('.saving-error')].some(shown) ? 'yes' : 'no'"
    private static let fillEdit = helpers + """
    const about = await until(() => document.querySelector('[data-react-class=ActivityDescriptionEdit] textarea'))
    const name = document.querySelector('#activity_name'), sport = document.querySelector('#activity_sport_type')
    if (!about || !name) return 'missing'
    if (sport && [...sport.options].some(o => o.value === 'WeightTraining')) set(sport, 'WeightTraining')
    set(name, title)
    set(about, text)
    const kept = await until(() => same(document.querySelector('input[name="activity[description]"]')?.value, text), 3000)
    return kept ? 'ok' : 'description'
    """
    /// Photos already on the activity, from the edit page's own data.
    private static let mediaCount = """
    try { return String((JSON.parse(document.querySelector('[data-react-class=MediaUploader]').dataset.reactProps).media || []).length) } catch { return '' }
    """
    /// The picture is uploaded in the background: wait for its thumbnail, then for the network to go quiet.
    private static let photoSettled = helpers + """
    const box = document.querySelector('[data-react-class=MediaUploader]')
    const thumb = await until(() => [...box.querySelectorAll('img, video, [style*="background-image"]')].length > 0, 40000)
    let last = -1, quiet = 0
    for (let t = 0; t < 40000 && quiet < 2000; t += 500) {
      const n = performance.getEntriesByType('resource').length
      quiet = n === last && !box.querySelector('[class*=progress i], [class*=spinner i], [class*=loading i]') ? quiet + 500 : 0
      last = n
      await wait(500)
    }
    return thumb ? 'ok' : 'missing'
    """
    private static let saveEdit = helpers + """
    const save = await until(() => [...document.querySelectorAll('.btn-save-activity')].find(ready))
    if (!save) return 'missing'
    save.click()
    return 'ok'
    """
    /// Reads the saved activity again without opening the page: "ok" + the number of photos, or "different".
    private static let check = helpers + """
    const html = await (await fetch(path, {credentials: 'same-origin'})).text()
    const doc = new DOMParser().parseFromString(html, 'text/html')
    const props = c => { try { return JSON.parse(doc.querySelector(`[data-react-class=${c}]`).dataset.reactProps) } catch { return null } }
    const has = v => typeof v === 'string' ? same(v, text) : !!v && typeof v === 'object' && Object.values(v).some(has)
    if (!same(doc.querySelector('#activity_name')?.getAttribute('value'), title) || !has(props('ActivityDescriptionEdit'))) return 'different'
    return 'ok' + (props('MediaUploader')?.media || []).length
    """

    // MARK: Web view

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = mobile ? .mobile : .desktop   // the phone site has no upload page
        return (.allow, preferences)
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse { status = http.statusCode }
        return .allow
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        arrived = webView.url
        // Saved by hand on the upload page: carry on with the description and picture.
        if case .byHand = phase, activity == nil, let id = Self.activityID(arrived?.path()) { setActivity(id); retry() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // -999: replaced by a newer load; 102: handed to something else.
        if ![-999, 102].contains((error as NSError).code) { loadError = error.localizedDescription }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(action.request)   // links that want a new window open in this one
        return nil
    }
}
#endif
