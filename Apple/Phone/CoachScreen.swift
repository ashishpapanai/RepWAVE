import SwiftUI

/// Describe a session, let the chosen model build it from the catalog, swap anything, send it to the watch.
struct CoachScreen: View {
    @EnvironmentObject private var library: Library
    @StateObject private var download = ModelDownload()
    @AppStorage("coachEngine") private var engineRaw = Engine.best.rawValue
    @AppStorage("coachGear") private var gearRaw = "body only,dumbbell"
    @AppStorage("claudeModel") private var claudeModel = "claude-opus-5-5"
    @AppStorage("gptModel") private var gptModel = "gpt-4.1-mini"
    @State private var request = ""
    @State private var minutes = 30
    @State private var plan: [Planner.Item] = []
    @State private var busy = false
    @State private var error = ""
    @State private var note = ""
    @State private var key = ""
    @State private var refresh = 0
    @State private var swapping: Planner.Item?

    private var engine: Engine { Engine(rawValue: engineRaw).flatMap { Engine.usable.contains($0) ? $0 : nil } ?? .standard }
    private var gear: Set<String> { Set(gearRaw.split(separator: ",").map(String.init)) }
    private var ready: Bool {
        _ = refresh
        if let t = engine.tier { return t.installed }
        if let p = engine.provider { return !((try? Vault.read(p)) ?? "").isEmpty }
        return AppleAI.available
    }

    var body: some View {
        Form {
            Section {
                Picker("Model", selection: $engineRaw) {
                    ForEach(Engine.usable) { Text($0.label).tag($0.rawValue) }
                }
                engineDetail
            } header: { Text("AI model") } footer: {
                Text("Every model chooses only from the 585-exercise catalog, so it can't invent exercises or advice.")
            }

            Section("Describe your session") {
                TextField("e.g. upper body, go easy on my shoulders", text: $request, axis: .vertical)
                Picker("Time", selection: $minutes) { ForEach([20, 30, 45, 60], id: \.self) { Text("\($0) min").tag($0) } }
                DisclosureGroup("Equipment: \(Planner.gear.filter { $0.values.allSatisfy(gear.contains) }.map(\.label).joined(separator: ", "))") {
                    ForEach(Planner.gear, id: \.label) { g in
                        Toggle(g.label, isOn: Binding(
                            get: { g.values.allSatisfy(gear.contains) },
                            set: { on in
                                var s = gear
                                if on { s.formUnion(g.values) } else { s.subtract(g.values) }
                                gearRaw = s.sorted().joined(separator: ",")
                            }))
                    }
                }
                Button(busy ? "Thinking…" : "Build with AI") { Task { await build() } }
                    .disabled(busy || !ready || gear.isEmpty)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            }

            if !plan.isEmpty {
                Section {
                    ForEach(plan) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.lift.name).bold()
                                Text("\(item.sets) × \(item.reps) · \(item.lift.primaryMuscles.first ?? "") · \(item.lift.equipment)")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Swap") { swapping = item }.buttonStyle(.borderless)
                        }
                    }
                    .onDelete { plan.remove(atOffsets: $0) }
                    .onMove { plan.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add all to watch") {
                        var added = 0
                        for item in plan where !library.exercises.contains(where: { $0.name == item.lift.name }) {
                            if (try? library.add(Exercise(name: item.lift.name, cue: "\(item.sets)×\(item.reps) · " + item.lift.cue))) != nil { added += 1 }
                        }
                        note = added == 0 ? "Already on your watch." : "Added \(added) to your watch library."
                    }
                } header: { Text("Your session") } footer: {
                    Text("A general starting point: stop each set with 1–3 reps in reserve and rest 60–120 s. Swipe to remove, hold to reorder.")
                }
            }
        }
        .navigationTitle("Coach")
        .toolbar { if !plan.isEmpty { EditButton() } }
        .sheet(item: $swapping) { item in
            SwapSheet(lift: item.lift, gear: gear, engine: engine, model: model) { new in
                if let i = plan.firstIndex(where: { $0.id == item.id }) { plan[i].lift = new }
            }
        }
    }

    private var model: String { engine == .claude ? claudeModel : gptModel }

    @ViewBuilder private var engineDetail: some View {
        if let tier = engine.tier {
            if tier.installed {
                Button("Remove model", role: .destructive) {
                    do { try tier.remove(); refresh += 1 } catch { self.error = error.localizedDescription }
                }
            } else if let p = download.progress {
                ProgressView(value: p) { Text("Downloading \(Int(p * 100))% · keep the app open") }
            } else {
                Button("Download · \(ByteCountFormatter.string(fromByteCount: tier.bytes, countStyle: .file))") {
                    download.start(tier) { refresh += 1 }
                }
                Text("Use Wi-Fi. Runs offline on this iPhone after download.").font(.footnote)
            }
            if !download.error.isEmpty { Text(download.error).foregroundStyle(.orange) }
        } else if let provider = engine.provider {
            TextField("Model ID", text: provider == .claude ? $claudeModel : $gptModel)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField(ready ? "Replace saved API key" : "Your API key", text: $key)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Save key in Keychain") {
                do { try Vault.save(key, for: provider); key = ""; refresh += 1 } catch { self.error = error.localizedDescription }
            }.disabled(key.isEmpty)
            if ready { Button("Remove saved key", role: .destructive) { try? Vault.remove(provider); refresh += 1 } }
            Text("Your request and the numbered exercise list go to \(provider == .claude ? "Anthropic" : "OpenAI"), billed to your account. Workout history never leaves the phone.")
                .font(.footnote)
        } else {
            Text("Runs privately on this iPhone with Apple Intelligence. No download needed.").font(.footnote)
        }
    }

    @MainActor private func build() async {
        busy = true; error = ""; note = ""
        defer { busy = false }
        let started = Date()
        let size = engine.tier?.pool ?? (engine == .apple ? 30 : 48)
        let pool = Planner.shortlist(Lift.all, gear: gear, request: request, size: size)
        guard pool.count >= 2 else { error = "Not enough exercises for that with your equipment."; return }
        let (system, user) = Planner.planPrompt(request, pool, minutes: minutes)
        do {
            switch engine {
            case .apple:
                plan = try Planner.parsePlan(try await AppleAI.plan(system, user), pool, minutes: minutes)
            case .claude, .gpt:
                let text = try await Cloud.ask(engine.provider!, model: model, system: system, user: user, schema: Cloud.planSchema(pool.count))
                plan = try Planner.parsePlan(json: text, pool, minutes: minutes)
            default:
                let max = Planner.slots(minutes) + 1
                let text = try await engine.tier!.complete(system, user, grammar: Planner.planGrammar(pool.count, max: max), maxTokens: 30 * max)
                plan = try Planner.parsePlan(json: text, pool, minutes: minutes)
            }
            note = "Built by \(engine.label) from \(pool.count) exercises in \(Int(Date().timeIntervalSince(started))) s."
        } catch { self.error = error.localizedDescription }
    }
}

struct SwapSheet: View {
    let lift: Lift
    let gear: Set<String>
    let engine: Engine
    let model: String
    let onPick: (Lift) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var picks: [Lift] = []
    @State private var busy = false
    @State private var error = ""

    private var options: [Lift] { Planner.swapOptions(lift, gear: gear) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Why? e.g. shoulder hurts, no bench", text: $reason)
                    Button(busy ? "Thinking…" : "Ask AI") { Task { await ask() } }.disabled(busy || options.isEmpty)
                    if !error.isEmpty { Text(error).foregroundStyle(.orange) }
                } footer: { Text("Or pick any option below. Same main muscle, your equipment first.") }
                Section("Replace \(lift.name) with") {
                    ForEach(picks + options.filter { o in !picks.contains { $0.name == o.name } }, id: \.name) { l in
                        Button { onPick(l); dismiss() } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(l.name).bold().foregroundStyle(.primary)
                                    if picks.contains(where: { $0.name == l.name }) { Text("AI pick").font(.caption).foregroundStyle(.tint) }
                                }
                                Text("\(l.equipment) · \(l.level)" + (gear.contains(l.equipment) ? "" : " · needs other equipment"))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Swap exercise").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    @MainActor private func ask() async {
        busy = true; error = ""
        defer { busy = false }
        let options = options
        let (system, user) = Planner.swapPrompt(reason, lift, options)
        do {
            let numbers: [Int]
            switch engine {
            case .apple: numbers = try await AppleAI.swap(system, user)
            case .claude, .gpt:
                let text = try await Cloud.ask(engine.provider!, model: model, system: system + " Reply as JSON {\"picks\":[...]}.", user: user, schema: Cloud.swapSchema(options.count))
                struct Answer: Decodable { let picks: [Int] }
                numbers = (try? JSONDecoder().decode(Answer.self, from: Data(text.utf8)).picks) ?? []
            default:
                guard let tier = engine.tier, tier.installed else { throw Problem("Download the model in Coach first.") }
                let text = try await tier.complete(system, user, grammar: Planner.swapGrammar(options.count), maxTokens: 12)
                numbers = text.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            }
            picks = Planner.pick(numbers, options)
            if picks.isEmpty { error = "The model was unsure. Pick one below." }
        } catch { self.error = error.localizedDescription }
    }
}

extension Planner.Item: Hashable {
    func hash(into h: inout Hasher) { h.combine(id) }
}
