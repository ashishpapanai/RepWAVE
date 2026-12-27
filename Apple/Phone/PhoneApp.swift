import SwiftUI
import Charts
import UniformTypeIdentifiers

@main
struct RepwavePhone: App {
    @StateObject private var library = Library()
    @State private var tab = "home"
    @State private var autoPlan: [String]?
    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                NavigationStack {
                    HomeScreen(planToday: { autoPlan = Recovery.recovered(library.entries); tab = "coach" }, train: { tab = "exercises" }, planFor: { autoPlan = $0; tab = "coach" })
                }.tabItem { Label("Home", systemImage: "house.fill") }.tag("home")
                NavigationStack { CoachScreen(autoPlan: $autoPlan) }
                    .tabItem { Label("Coach", systemImage: "sparkles") }.tag("coach")
                NavigationStack { Creator() }
                    .tabItem { Label("Exercises", systemImage: "dumbbell") }.tag("exercises")
                NavigationStack { CatalogScreen() }.tabItem { Label("Catalog", systemImage: "books.vertical") }.tag("catalog")
                NavigationStack { History() }
                    .tabItem { Label("Log", systemImage: "clock") }.tag("log")
            }
            .tint(Color(red: 1, green: 0.18, blue: 0.33))
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .top) { LiveSetBanner().animation(.spring, value: library.live) }
            .environmentObject(library)
        }
    }
}

/// "Start on watch": opens RepWave on the Apple Watch and starts this exercise there.
struct StartOnWatchButton: View {
    @EnvironmentObject private var library: Library
    let exercise: Exercise
    var kg: Double = 0
    var body: some View {
        Button { library.startOnWatch(exercise, kg: kg) } label: { Image(systemName: "applewatch.radiowaves.left.and.right") }
            .buttonStyle(.bordered).tint(.pink).accessibilityLabel("Start \(exercise.name) on Apple Watch")
    }
}

/// Follows the set running on the watch: live reps and heart rate, shown above every tab.
struct LiveSetBanner: View {
    @EnvironmentObject private var library: Library
    var body: some View {
        if let live = library.live, Date.now.timeIntervalSince(live.at) < 120 {
            HStack(spacing: 12) {
                Image(systemName: "applewatch").font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(live.exercise).font(.subheadline.bold()).lineLimit(1)
                    Text(label(live)).font(.caption).opacity(0.9)
                }
                Spacer()
                if live.phase == "recording" || live.phase == "review" {
                    Text("\(live.reps)").font(.system(.title, design: .rounded).bold()).monospacedDigit()
                }
                if let bpm = live.bpm { Label("\(Int(bpm))", systemImage: "heart.fill").font(.caption.bold()) }
            }
            .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10)
            .background(LinearGradient(colors: [Color(red: 1, green: 0.48, blue: 0.09), Color(red: 1, green: 0.18, blue: 0.33), Color(red: 0.36, green: 0.13, blue: 0.9)], startPoint: .leading, endPoint: .trailing), in: Capsule())
            .padding(.horizontal).padding(.top, 4)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
    private func label(_ l: LiveSet) -> String {
        switch l.phase { case "recording": "Counting on your watch"; case "review": "Check the count on your watch"; case "rest": "Resting"; default: "Ready on your watch" }
    }
}

struct Creator: View {
    @EnvironmentObject private var library: Library
    @State private var prompt = ""
    @State private var name = ""
    @State private var cue = ""
    @State private var busy = false
    @State private var error = ""

    @State private var provider = Provider.qwen
    @State private var installed = Qwen.installed
    @State private var key = ""
    @State private var hasKey = false
    @AppStorage("claudeModel") private var claudeModel = "claude-opus-5-5"
    @AppStorage("gptModel") private var gptModel = "gpt-4.1-mini"
    private var model: String { provider == .claude ? claudeModel : gptModel }
    private var ready: Bool {
        provider == .qwen ? true : hasKey && key.isEmpty && !model.isEmpty
    }

    private func refreshKey() {
        key = ""
        hasKey = false
        error = ""
        guard provider != .qwen else { return }
        do { hasKey = !(try Vault.read(provider)).isEmpty }
        catch { self.error = error.localizedDescription }
    }

    @ViewBuilder private var settings: some View {
        Picker("Assistant", selection: $provider) {
            ForEach(Provider.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.onChange(of: provider) { _, _ in refreshKey() }
        if provider == .qwen {
            Text("Offline catalog · 585 exercises. Names and cues come from the catalog. Try ‘band curl’ or ‘dumbbell row’.").font(.footnote)
            if installed {
                Text("Qwen2.5 0.5B · Runs on this iPhone")
                Button("Remove model", role: .destructive) {
                    do {
                        try FileManager.default.removeItem(at: Qwen.file)
                        installed = false
                        error = ""
                    } catch { self.error = error.localizedDescription }
                }
            } else {
                Text("Single matches work immediately. Download Qwen from Hugging Face to choose among multiple matches.")
                Button("Download Qwen · 491 MB") {
                    busy = true
                    error = ""
                    Task {
                        defer { busy = false }
                        do { try await Qwen.install(); installed = true }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
        } else {
            Text("Drafting sends your prompt to " + (provider == .claude ? "Anthropic" : "OpenAI") + ". API charges may apply. Workout history and recordings stay out of the request.")
                .font(.footnote)
            TextField("Model ID", text: provider == .claude ? $claudeModel : $gptModel)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField(hasKey ? "Replace saved API key" : "Personal API key", text: $key)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Save key in Keychain") {
                do { try Vault.save(key, for: provider); refreshKey() }
                catch { self.error = error.localizedDescription }
            }.disabled(key.isEmpty)
            if hasKey {
                Button("Remove saved key", role: .destructive) {
                    do { try Vault.remove(provider); refreshKey() }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
    }

    private var title: String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    private var duplicate: Bool {
        library.exercises.contains { $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame }
    }

    var body: some View {
        Form {
            Section("Exercise assistant") {
                settings
                TextField("e.g. A dumbbell row for a small space", text: $prompt, axis: .vertical)
                if busy { ProgressView("Working…") }
                Button(provider == .qwen ? "Search offline catalog" : "Send prompt to " + provider.rawValue) {
                    busy = true
                    error = ""
                    Task { await draft() }
                }.disabled(!ready || prompt.isEmpty || prompt.count > 500)
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            }
            Section("Review or create manually") {
                TextField("Exercise name", text: $name)
                TextField("Technique cue", text: $cue, axis: .vertical)
                if duplicate { Text("Already in your library") }
                Text("Verify the exercise and cue before saving. Small models can suggest incorrect technique or ignore equipment.").font(.caption)
                Button("Save and sync") {
                    do {
                        try library.add(Exercise(name: title, cue: cue))
                        name = ""
                        cue = ""
                        prompt = ""
                        error = ""
                    } catch let failure { error = failure.localizedDescription }
                }.disabled(busy || duplicate || title.isEmpty || title.count > 60 || cue.count > 240)
            }
            Section("Watch library") {
                Text(library.status)
                if library.watchAppMissing {
                    // Opens the Watch app, where RepWave is listed under Available apps with an Install button.
                    Button { if let url = URL(string: "itms-watchs://") { UIApplication.shared.open(url) } } label: {
                        Label("Install on Apple Watch", systemImage: "applewatch")
                    }
                    Text("Opens the Watch app. Under My Watch › Available apps, tap Install next to RepWave.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button("Retry sync") { library.sync() }
                }
                ForEach(library.exercises) { exercise in
                    HStack {
                        NavigationLink { TrainScreen(exercise: exercise) } label: {
                            VStack(alignment: .leading) {
                                Text(exercise.name).bold()
                                if !exercise.cue.isEmpty { Text(exercise.cue).font(.subheadline) }
                            }
                        }
                        StartOnWatchButton(exercise: exercise)
                    }
                }
            }
        }.disabled(busy).navigationTitle("Exercises")
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { hideKeyboard() } } }
    }

    @MainActor private func draft() async {
        defer { busy = false }
        do {
            let result = try await Assistant.draft(provider, prompt: prompt, model: model)
            name = result.name
            cue = result.cue
        } catch { self.error = "Draft failed. Enter it manually or try again. " + error.localizedDescription }
    }
}

struct History: View {
    @EnvironmentObject private var library: Library
    @ObservedObject private var strava = Strava.shared
    @ObservedObject private var heart = Heart.shared
    @State private var exportURL: URL?
    @State private var newWeight = ""
    @State private var backingUp = false
    @State private var restoring = false
    @State private var note = ""

    var body: some View {
        List {
            if library.entries.isEmpty {
                Text("Save a set on your watch to see it here.").foregroundStyle(.secondary)
            }
            ForEach(WorkoutSession.group(library.entries)) { w in
                NavigationLink { SessionDetail(day: w.day) } label: { SessionRow(w: w) }
            }
            Section {
                if let last = heart.weights.last {
                    let old = heart.weights.first { $0.date >= .now.addingTimeInterval(-30 * 86400) }
                    LabeledContent("\(last.kg.formatted(.number.precision(.fractionLength(1)))) kg",
                                   value: old.map { o in o.date == last.date ? last.date.formatted(.dateTime.day().month()) : String(format: "%+.1f kg in 30 days", last.kg - o.kg) } ?? "")
                    if heart.weights.count > 1 {
                        Chart(heart.weights.suffix(90), id: \.date) { LineMark(x: .value("Day", $0.date), y: .value("kg", $0.kg)) }
                            .foregroundStyle(.pink).chartYScale(domain: .automatic(includesZero: false)).frame(height: 70)
                    }
                }
                HStack {
                    TextField("Today's weight, kg", text: $newWeight).keyboardType(.decimalPad)
                    Button("Add") {
                        if let kg = Double(newWeight.replacingOccurrences(of: ",", with: ".")), kg > 20, kg < 400 { heart.addWeight(kg); newWeight = ""; hideKeyboard() }
                    }.disabled(newWeight.isEmpty)
                }
            } header: { Text("Body weight") } footer: { Text("Also read from Apple Health (smart scales). Keeps suggested weights right.") }
            if !library.entries.isEmpty {
                Section("Progress") {
                    let names = Array(Set(library.entries.filter { $0.warmup != true }.map(\.exercise))).sorted()
                    ForEach(names, id: \.self) { n in
                        NavigationLink { ExerciseHistory(name: n) } label: {
                            let b = library.entries.filter { $0.exercise == n && $0.warmup != true }.max { Progress.e1rm($0) < Progress.e1rm($1) }
                            LabeledContent(n, value: b.map { $0.weight_kg > 0 ? "\(Int(Progress.e1rm($0).rounded())) kg 1RM" : "\($0.reps) reps" } ?? "")
                        }
                    }
                }
            }
            Section {
                Button { backingUp = true } label: { Label("Back up to Files or iCloud Drive", systemImage: "icloud.and.arrow.up") }
                Button { restoring = true } label: { Label("Restore from a backup", systemImage: "icloud.and.arrow.down") }
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Backup") } footer: {
                Text("Your log lives only on this iPhone and watch. Save a backup to iCloud Drive to move it to a new phone; restoring adds sets without duplicating.")
            }
            Section {
                NavigationLink { StravaSettings() } label: {
                    LabeledContent("Strava", value: strava.connected ? (strava.athlete ?? "Connected") : "Not connected")
                }
                if let exportURL { ShareLink("Export all sets (CSV)", item: exportURL) }
            } footer: { Text(library.status) }
        }
        .navigationTitle("Log")
        .fileExporter(isPresented: $backingUp, document: Backup(entries: library.entries, exercises: library.exercises),
                      contentType: .json, defaultFilename: "RepWave backup \(Date.now.formatted(.iso8601.year().month().day()))") { r in
            note = (try? r.get()) != nil ? "Backup saved." : "Backup wasn't saved."
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { r in
            guard let url = try? r.get(), url.startAccessingSecurityScopedResource() else { note = "Couldn't open that file."; return }
            defer { url.stopAccessingSecurityScopedResource() }
            do { note = "Restored \(try library.restore(Data(contentsOf: url))) sets." } catch { note = "That isn't a RepWave backup." }
        }
        .task(id: library.entries.count) {
            guard !library.entries.isEmpty else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("repwave-sets.csv")
            let text = "timestamp,exercise,reps,weight_kg,rpe\r\n" + library.entries.map { $0.csv }.joined(separator: "\r\n")
            exportURL = (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil ? url : nil
        }
    }
}

/// The whole log as one JSON file (sets and watch exercises).
struct Backup: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(entries: [Entry], exercises: [Exercise]) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        data = (try? e.encode(BackupFile(app: "RepWave", version: 1, entries: entries, exercises: exercises))) ?? Data()
    }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
struct BackupFile: Codable { let app: String; let version: Int; let entries: [Entry]; let exercises: [Exercise] }

struct SessionRow: View {
    let w: WorkoutSession
    var body: some View {
        HStack(spacing: 14) {
            BodyFigure(load: w.muscleLoad).frame(width: 30, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.start.formatted(.dateTime.weekday(.wide).day().month())).font(.headline)
                Text(w.exercises.map(\.name).joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                Text("\(w.minutes) min · \(w.work.count) sets" + (w.volume > 0 ? " · \(w.volume.formatted()) kg" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 2)
    }
}

/// One workout: muscles worked, totals, each exercise with its sets, and sharing.
struct SessionDetail: View {
    let day: Date
    @EnvironmentObject private var library: Library
    @ObservedObject private var strava = Strava.shared
    @State private var image: Image?
    @State private var uploading = false
    @Environment(\.dismiss) private var dismiss

    private var w: WorkoutSession? { WorkoutSession.group(library.entries).first { $0.day == day } }

    var body: some View {
        if let w {
            List {
                Section {
                    HStack(spacing: 4) {
                        BodyFigure(load: w.muscleLoad, side: "front").frame(height: 170)
                        BodyFigure(load: w.muscleLoad, side: "back").frame(height: 170)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(w.muscleLoad.sorted { $0.value > $1.value }.prefix(4), id: \.key) { m, v in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(BodyFigure.label(m)).font(.subheadline.weight(.semibold))
                                    Gauge(value: v) {}.gaugeStyle(.accessoryLinearCapacity).tint(.pink)
                                }
                            }
                        }.frame(maxWidth: .infinity)
                    }
                    HStack {
                        tile("\(w.minutes) min", "time"); tile("\(w.work.count)", "sets")
                        tile("\(w.reps)", "reps"); tile(w.volume > 0 ? "\(w.volume.formatted())" : "–", "kg")
                    }
                }
                ForEach(w.exercises, id: \.name) { e in
                    Section {
                        ForEach(Array(e.sets.enumerated()), id: \.element.id) { i, s in
                            HStack {
                                let n = s.warmup == true ? "W" : "\(i + 1 - e.sets.prefix(i).filter { $0.warmup == true }.count)"
                                Text(n).font(.caption.bold()).frame(width: 22, height: 22).background(Color(.tertiarySystemFill), in: Circle())
                                    .opacity(s.warmup == true ? 0.6 : 1)
                                Text(s.weight_kg > 0 ? "\(s.reps) × \(s.weight_kg.formatted()) kg" : "\(s.reps) reps").monospacedDigit()
                                Spacer()
                                Text("RPE \(s.rpe.formatted())").font(.caption).foregroundStyle(.secondary)
                                if let avg = s.hr_avg { Label("\(Int(avg))", systemImage: "heart.fill").font(.caption).foregroundStyle(.red) }
                            }
                            .swipeActions { Button("Delete", role: .destructive) { library.delete(s) } }
                        }
                    } header: {
                        NavigationLink { ExerciseHistory(name: e.name) } label: {
                            HStack { Text(e.name); Image(systemName: "chart.xyaxis.line") }
                        }
                    }
                }
                Section("Share") {
                    if let image {
                        ShareLink(item: image, preview: SharePreview("RepWave workout", image: image)) { Label("Share image", systemImage: "photo") }
                    }
                    ShareLink(item: w.summary) { Label("Share text", systemImage: "text.alignleft") }
                    if strava.connected {
                        let key = w.day.formatted(.iso8601.year().month().day())
                        if let id = strava.uploaded[key] {
                            Link(destination: URL(string: "https://www.strava.com/activities/\(id)")!) { Label("Open on Strava", systemImage: "checkmark.circle.fill") }
                        } else {
                            Button { uploading = true; Task { _ = await strava.upload(w); uploading = false } } label: {
                                Label(uploading ? "Uploading…" : "Upload to Strava", systemImage: "arrow.up.circle")
                            }.disabled(uploading)
                        }
                    } else {
                        NavigationLink { StravaSettings() } label: { Label("Connect Strava", systemImage: "link") }
                    }
                    if !strava.error.isEmpty { Text(strava.error).font(.footnote).foregroundStyle(.red) }
                }
            }
            .navigationTitle(w.start.formatted(.dateTime.weekday(.abbreviated).day().month()))
            .task(id: w.sets.count) {
                let r = ImageRenderer(content: ShareCard(w: w).environment(\.colorScheme, .dark))
                r.scale = 2
                if let ui = r.uiImage { image = Image(uiImage: ui) }
            }
        } else {
            Text("This workout was deleted.").onAppear { dismiss() }
        }
    }

    private func tile(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(.headline, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            Text(l).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The story-size picture for Instagram, X or WhatsApp: same design as the web app's share image.
struct ShareCard: View {
    let w: WorkoutSession
    var body: some View {
        let load = w.muscleLoad
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg").font(.title2.bold()).padding(10).background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                Text("RepWave").font(.title.bold())
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(w.start.formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased()).font(.headline).opacity(0.85)
                Text("Strength workout").font(.system(size: 44, weight: .heavy))
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow { tile("\(w.minutes) min", "TIME"); tile("\(w.work.count)", "SETS") }
                GridRow { tile("\(w.reps)", "REPS"); tile(w.volume > 0 ? "\(w.volume.formatted()) kg" : "–", "VOLUME") }
            }
            if !load.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    BodyFigure(load: load, side: "front", lit: .yellow).frame(width: 82, height: 180)
                    BodyFigure(load: load, side: "back", lit: .yellow).frame(width: 82, height: 180)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("MUSCLES WORKED").font(.subheadline.bold()).opacity(0.85)
                        ForEach(load.sorted { $0.value > $1.value }.prefix(4), id: \.key) { m, v in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(BodyFigure.label(m)).font(.headline)
                                Capsule().fill(.white.opacity(0.2)).frame(height: 6).overlay(alignment: .leading) {
                                    GeometryReader { g in Capsule().fill(.yellow).frame(width: max(10, g.size.width * v)) }
                                }
                            }
                        }
                    }.padding(.leading, 8)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("EXERCISES").font(.subheadline.bold()).opacity(0.85)
                ForEach(w.exercises.prefix(5), id: \.name) { e in
                    HStack {
                        Text(e.name).font(.headline).lineLimit(1)
                        Spacer()
                        Text("\(e.sets.count) set\(e.sets.count == 1 ? "" : "s")").font(.subheadline).opacity(0.85)
                    }
                    Divider().overlay(.white.opacity(0.3))
                }
                if w.exercises.count > 5 { Text("+ \(w.exercises.count - 5) more").font(.subheadline).opacity(0.8) }
            }
            Spacer(minLength: 0)
            Text("Tracked with RepWave").font(.subheadline.weight(.semibold)).opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(32)
        .frame(width: 405, height: 720, alignment: .topLeading)
        .background(LinearGradient(colors: [Color(red: 1, green: 0.48, blue: 0.09), Color(red: 1, green: 0.18, blue: 0.33), Color(red: 0.36, green: 0.13, blue: 0.9)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
    private func tile(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(v).font(.system(size: 30, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
            Text(l).font(.caption.bold()).opacity(0.8)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct StravaSettings: View {
    @ObservedObject private var strava = Strava.shared
    @State private var id = ""
    @State private var secret = ""
    @State private var busy = false
    var body: some View {
        Form {
            if strava.connected {
                Section { LabeledContent("Connected", value: strava.athlete ?? "Strava") }
                Section { Button("Disconnect", role: .destructive) { strava.disconnect() } }
            } else {
                Section {
                    TextField("Client ID", text: $id).keyboardType(.numberPad)
                    SecureField("Client Secret", text: $secret)
                    Button(busy ? "Connecting…" : "Connect Strava") { busy = true; Task { await strava.connect(clientId: id, secret: secret); busy = false } }
                        .disabled(busy || id.isEmpty || secret.isEmpty)
                } footer: {
                    Text("RepWave has no server, so you use your own free Strava API app: open strava.com/settings/api, create an app with Authorization Callback Domain **localhost**, and paste its Client ID and Secret here. They stay in this iPhone's Keychain.")
                }
            }
            if !strava.error.isEmpty { Text(strava.error).foregroundStyle(.red) }
        }
        .navigationTitle("Strava")
        .onAppear { if id.isEmpty { id = strava.clientId } }
    }
}

@MainActor func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
