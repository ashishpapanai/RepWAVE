import SwiftUI
import WebKit
import HealthKit

#if !APPSTORE
/// Check the post, tap once, done. Strava's website does the work behind this screen (see StravaPoster);
/// it is only shown for signing in or if something has to be finished by hand.
struct StravaSheet: View {
    let w: WorkoutSession
    let image: UIImage?
    @StateObject private var poster: StravaPoster
    @State private var title: String
    @State private var calories: WorkoutCalories?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(w: WorkoutSession, image: UIImage?) {
        self.w = w; self.image = image
        _title = State(initialValue: w.stravaTitle)
        _poster = StateObject(wrappedValue: StravaPoster(activity: StravaLog.posted(w.stravaKey)) { StravaLog.save($0, $1) })
    }

    private var showsWeb: Bool {
        switch poster.phase { case .signIn, .byHand: true; default: false }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // Always in the window: iOS pauses web pages that aren't.
                WebPage(web: poster.web).ignoresSafeArea(edges: .bottom).accessibilityHidden(!showsWeb)
                if !showsWeb { cover.background(Color(.systemGroupedBackground)) }
            }
            .safeAreaInset(edge: .top, spacing: 0) { banner }
            .navigationTitle("Strava").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if case .signIn = poster.phase { ToolbarItem(placement: .primaryAction) { Button("Continue") { poster.continueAfterSignIn() } } }
                if case .byHand = poster.phase { ToolbarItem(placement: .primaryAction) { Button("Try again") { send() } } }
            }
        }
        .task { calories = await WorkoutCalories.of(w) }
        .onChange(of: poster.phase) { _, now in if case .done = now { StravaLog.finish(w.stravaKey) } }
        .onDisappear { poster.cancel() }
    }

    @ViewBuilder private var banner: some View {
        let text: String? = switch poster.phase {
        case .signIn: "Sign in with your email and keep Remember me ticked, so you stay signed in. If Strava refuses, wait before trying again: it limits sign-ins. Google sign-in may not work here."
        case .byHand(let why): why
        default: nil
        }
        if let text {
            Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal).padding(.vertical, 10).background(.bar)
        }
    }

    @ViewBuilder private var cover: some View {
        switch poster.phase {
        case .working(let step):
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(step).font(.headline)
                Text("Keep this screen open.").font(.footnote).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done(let photo):
            ContentUnavailableView {
                Label("On Strava", systemImage: "checkmark.circle.fill")
            } description: {
                Text(photo ? title : "The workout is posted, but Strava didn't keep the picture. You can add it from Photos in the Strava app.")
            } actions: {
                if let url = poster.activityURL { Button("View on Strava") { openURL(url) }.buttonStyle(.borderedProminent) }
            }
        case .limit:
            ContentUnavailableView {
                Label("Strava's upload limit reached", systemImage: "hourglass")
            } description: { Text(StravaLog.limitNote + " Your workout stays here.") }
        case .duplicate(let id):
            ContentUnavailableView {
                Label("Already on Strava", systemImage: "doc.on.doc")
            } description: {
                Text("Strava has an activity at this time." + (id == nil ? "" : " You can replace its title, sport and description with this workout, and add the picture if it has none. To fill in Strava's exercise log too, delete it on Strava and post again."))
            } actions: {
                if let id {
                    Button("Update that activity") { poster.update(id) }.buttonStyle(.borderedProminent)
                    Button("I deleted it, post again") { poster.retry() }
                    Button("View it first") { openURL(URL(string: "https://www.strava.com/activities/\(id)")!) }
                }
            }
        default:
            Form {
                Section("Title") { TextField("Title", text: $title, axis: .vertical) }
                Section("Description") { Text(description).font(.callout) }
                if let image {
                    Section("Picture") { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260).clipShape(RoundedRectangle(cornerRadius: 10)).frame(maxWidth: .infinity) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    Button { send() } label: { Text(poster.activity == nil ? "Post to Strava" : "Update on Strava").bold().frame(maxWidth: .infinity).padding(.vertical, 6) }
                        .buttonStyle(.borderedProminent).tint(Color(red: 0.99, green: 0.3, blue: 0.01))
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    if poster.activity == nil {
                        Text("Uses your default Strava privacy setting.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Updating changes the title, description and picture. To fill in Strava's exercise log, delete the activity on Strava, then post again.").font(.caption).foregroundStyle(.secondary)
                        Button("I deleted it, post as new") { StravaLog.save(w.stravaKey, nil); poster.forget() }.font(.caption)
                    }
                }.padding().background(.bar)
            }
        }
    }

    private var description: String { w.stravaText(calories: calories) }

    private func send() {
        var post = w.stravaPost(calories: calories, image: image)
        post.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        poster.start(post)
    }
}

/// Which workouts are on Strava, by day (kept on this phone).
enum StravaLog {
    private static let d = UserDefaults.standard
    static let limitNote = "Strava only takes a certain number of uploads a day. Try again in about 24 hours; trying sooner may use up more of them."
    static func posted(_ key: String) -> String? { d.string(forKey: "strava." + key) }
    static func save(_ key: String, _ id: String?) { d.set(id, forKey: "strava." + key); d.set(false, forKey: "stravaDone." + key) }
    /// Title, text and picture are on Strava too, not only the file.
    static func finished(_ key: String) -> Bool { d.bool(forKey: "stravaDone." + key) }
    static func finish(_ key: String) { d.set(true, forKey: "stravaDone." + key) }
    /// Strava already had something at that time (another app's copy): left alone by "Post all".
    static func skipped(_ key: String) -> Bool { d.bool(forKey: "stravaSkip." + key) }
    static func skip(_ key: String) { d.set(true, forKey: "stravaSkip." + key) }
}

extension WorkoutSession {
    /// In UTC, so it can be a day off, but workouts already posted are remembered by it: don't change it.
    var stravaKey: String { day.formatted(.iso8601.year().month().day()) }
    var waitsForStrava: Bool { !StravaLog.finished(stravaKey) && !StravaLog.skipped(stravaKey) }
    func stravaPost(calories: WorkoutCalories?, image: UIImage?) -> StravaPoster.Post {
        .init(key: stravaKey, title: stravaTitle, text: stravaText(calories: calories), file: fit(calories: calories), photo: image?.jpegData(compressionQuality: 0.85))
    }
}

/// Every workout that isn't on Strava yet, posted one after another with a single tap.
struct StravaAllSheet: View {
    let workouts: [WorkoutSession]   // newest first
    @StateObject private var poster = StravaPoster { StravaLog.save($0, $1) }
    @State private var off: Set<Date> = []
    @State private var queue: [WorkoutSession] = []
    @State private var next = 0
    @State private var posted = 0
    @State private var existing = 0
    @State private var noPhoto = 0
    @State private var finished = false
    @State private var limited = false
    @Environment(\.dismiss) private var dismiss

    private var chosen: [WorkoutSession] { workouts.filter { !off.contains($0.day) } }
    private var showsWeb: Bool {
        switch poster.phase { case .signIn, .byHand: !finished; default: false }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                WebPage(web: poster.web).ignoresSafeArea(edges: .bottom).accessibilityHidden(!showsWeb)
                if !showsWeb { cover.background(Color(.systemGroupedBackground)) }
            }
            .safeAreaInset(edge: .top, spacing: 0) { if showsWeb { banner } }
            .navigationTitle("Post all to Strava").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(queue.isEmpty || finished ? "Close" : "Stop") { dismiss() } }
                if showsWeb {
                    ToolbarItem(placement: .primaryAction) {
                        if case .signIn = poster.phase { Button("Continue") { poster.retry() } } else {
                            Menu("Next") {
                                Button("Try again") { poster.retry() }
                                Button("Skip this workout") { next += 1; poster.retry() }
                            }
                        }
                    }
                }
            }
        }
        .onDisappear { poster.cancel(); UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var banner: some View {
        let text = if case .byHand(let why) = poster.phase { "\(queue.indices.contains(next) ? queue[next].stravaTitle + ": " : "")\(why)" }
            else { "Sign in with your email and keep Remember me ticked, so you stay signed in. If Strava refuses, wait before trying again: it limits sign-ins. Google sign-in may not work here." }
        return Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal).padding(.vertical, 10).background(.bar)
    }

    @ViewBuilder private var cover: some View {
        if finished {
            ContentUnavailableView {
                Label("\(posted) on Strava", systemImage: limited ? "hourglass" : "checkmark.circle.fill")
            } description: {
                Text([limited ? "\(StravaLog.limitNote)\n\(queue.count - next) left: use Post all again then." : nil,
                      existing > 0 ? "\(existing) skipped: Strava already had an activity at that time." : nil,
                      noPhoto > 0 ? "\(noPhoto) posted without the picture: Strava didn't keep it." : nil].compactMap { $0 }.joined(separator: "\n"))
            }
        } else if !queue.isEmpty {
            VStack(spacing: 14) {
                ProgressView(value: Double(next), total: Double(queue.count)).padding(.horizontal, 40)
                Text("Workout \(min(next + 1, queue.count)) of \(queue.count)").font(.headline)
                if queue.indices.contains(next) { Text(queue[next].stravaTitle).font(.subheadline) }
                if case .working(let step) = poster.phase { Text(step).font(.footnote).foregroundStyle(.secondary) }
                Text("Keep RepWave open. The screen stays on.").font(.footnote).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                Section {
                    ForEach(workouts) { w in
                        Toggle(isOn: Binding { !off.contains(w.day) } set: { if $0 { off.remove(w.day) } else { off.insert(w.day) } }) {
                            VStack(alignment: .leading) {
                                Text(w.stravaTitle)
                                Text("\(w.start.formatted(.dateTime.day().month().year())) · \(w.exercises.count) exercises").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: { Text("Workouts Strava already has at the same time, from Motra for example, are skipped and not changed.") }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    Button { begin() } label: { Text("Post \(chosen.count) workout\(chosen.count == 1 ? "" : "s")").bold().frame(maxWidth: .infinity).padding(.vertical, 6) }
                        .buttonStyle(.borderedProminent).tint(Color(red: 0.99, green: 0.3, blue: 0.01)).disabled(chosen.isEmpty)
                    Text("Uses your default Strava privacy setting. Followers may see each one in their feed.").font(.caption).foregroundStyle(.secondary)
                }.padding().background(.bar)
            }
        }
    }

    private func begin() {
        queue = chosen.reversed()   // oldest first, so the feed is in order
        UIApplication.shared.isIdleTimerDisabled = true
        poster.run { await work() }
    }
    private func work() async {
        while queue.indices.contains(next), !Task.isCancelled {
            let w = queue[next], calories = await WorkoutCalories.of(w)
            let result = await poster.deliver(w.stravaPost(calories: calories, image: w.card(height: 506)), activity: StravaLog.posted(w.stravaKey))
            guard !Task.isCancelled else { return }
            switch result {
            case .done(let photo): StravaLog.finish(w.stravaKey); posted += 1; if !photo { noPhoto += 1 }
            case .limit: limited = true
            case .duplicate: existing += 1; StravaLog.skip(w.stravaKey)
            default: return   // needs a hand: Try again and Skip carry on from here
            }
            if limited { break }
            next += 1
        }
        finished = true
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

private struct WebPage: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

#endif

/// Active calories the watch saved with the workout; otherwise a rough figure from body weight and time.
struct WorkoutCalories {
    let kcal: Int, estimated: Bool

    @MainActor static func of(_ w: WorkoutSession) async -> WorkoutCalories? {
        if HKHealthStore.isHealthDataAvailable() {
            let store = HKHealthStore(), energy = HKQuantityType(.activeEnergyBurned)
            try? await store.requestAuthorization(toShare: [], read: [.workoutType(), energy])
            let q = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: w.start.addingTimeInterval(-600), end: w.end))], sortDescriptors: [SortDescriptor(\.startDate)])
            let mine = Bundle.main.bundleIdentifier ?? ""
            let kcal = ((try? await q.result(for: store)) ?? [])
                .filter { $0.sourceRevision.source.bundleIdentifier.hasPrefix(mine) }
                .compactMap { $0.statistics(for: energy)?.sumQuantity()?.doubleValue(for: .kilocalorie()) }.reduce(0, +)
            if kcal >= 1 { return .init(kcal: Int(kcal.rounded()), estimated: false) }
        }
        // 3.5 MET: resistance training, several exercises, 8-15 reps (Compendium of Physical Activities).
        guard let data = UserDefaults.standard.data(forKey: "weightProfile"), let p = try? JSONDecoder().decode(WeightProfile.self, from: data) else { return nil }
        return .init(kcal: Int((3.5 * p.bodyweight * Double(w.minutes) / 60).rounded()), estimated: true)
    }
}
