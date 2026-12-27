import SwiftUI

@main
struct RepwavePhone: App {
    @StateObject private var library = Library()
    @State private var tab = "home"
    @State private var autoPlan: [String]?
    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                NavigationStack {
                    HomeScreen(planToday: { autoPlan = Recovery.recovered(library.entries); tab = "coach" }, train: { tab = "exercises" })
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
            .environmentObject(library)
        }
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
                Button("Retry sync") { library.sync() }
                ForEach(library.exercises) { exercise in
                    VStack(alignment: .leading) {
                        Text(exercise.name).bold()
                        if !exercise.cue.isEmpty { Text(exercise.cue).font(.subheadline) }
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
    @State private var exportURL: URL?
    @State private var error = ""

    var body: some View {
        List {
            Text(library.status)
            if let exportURL { ShareLink("Share workout CSV", item: exportURL) }
            if !error.isEmpty { Text(error) }
            if library.entries.isEmpty { Text("Save a set on your watch to see it here.") }
            ForEach(library.entries) { item in
                VStack(alignment: .leading) {
                    Text(item.exercise).bold()
                    Text(item.timestamp.formatted())
                    Text("\(item.reps) reps · \(item.weight_kg.formatted()) kg · RPE \(item.rpe.formatted())")
                    if let avg = item.hr_avg {
                        Label("avg \(Int(avg)) · peak \(Int(item.hr_max ?? avg)) bpm", systemImage: "heart.fill")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    let url = URL.documentsDirectory.appendingPathComponent("motion-\(item.id).csv")
                    if FileManager.default.fileExists(atPath: url.path) {
                        ShareLink("Share motion CSV", item: url)
                    }
                }
            }
        }.navigationTitle("Workout log")
        .task(id: library.entries.count) {
            guard !library.entries.isEmpty else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("workout.csv")
            let text = "timestamp,exercise,reps,weight_kg,rpe\r\n" + library.entries.map { $0.csv }.joined(separator: "\r\n")
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                exportURL = url
            } catch { self.error = error.localizedDescription; exportURL = nil }
        }
    }
}

@MainActor func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
