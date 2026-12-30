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
    @State private var adding = false
    @AppStorage("coachMode") private var mode = "smart"
    @AppStorage("coachMuscles") private var musclesRaw = "chest,shoulders,triceps"
    @AppStorage("coachSets") private var setsPer = 3
    @State private var notes: [String] = []
    @FocusState private var typing: Bool
    @State private var profile = WeightProfile.saved
    @State private var setupWeights = false
    /// Set by Home's "Plan today's session": build a smart plan from recovered muscles on appear.
    @Binding var autoPlan: [String]?

    init(autoPlan: Binding<[String]?> = .constant(nil)) { _autoPlan = autoPlan }
    private var muscles: [String] { musclesRaw.split(separator: ",").map(String.init) }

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
                Picker("Mode", selection: $mode) {
                    Text("Smart plan").tag("smart")
                    Text("AI coach").tag("ai")
                }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            } footer: {
                Text(mode == "smart" ? "Pick muscles and get a session built from proven catalog exercises. No AI, works instantly."
                     : "Describe your session and an AI picks exercises, sets and reps. It can only choose from the catalog.")
            }

            if mode == "ai" {
                Section("AI model") {
                    Picker("Model", selection: $engineRaw) {
                        ForEach(Engine.usable) { Text($0.label).tag($0.rawValue) }
                    }
                    engineDetail
                }
                Section("Describe your session") {
                    TextField("e.g. upper body, go easy on my shoulders", text: $request, axis: .vertical)
                        .focused($typing).submitLabel(.done)
                        .onChange(of: request) { _, v in if v.hasSuffix("\n") { request.removeLast(); typing = false } }
                }
            } else {
                Section("Focus") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            chip("Recovered", on: false) { musclesRaw = Recovery.recovered(library.entries).joined(separator: ",") }
                            ForEach(Planner.presets, id: \.0) { p in chip(p.0, on: muscles == p.1) { musclesRaw = p.1.joined(separator: ",") } }
                        }.padding(.vertical, 2)
                    }
                    ForEach(Planner.groups, id: \.0) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.0).font(.caption).foregroundStyle(.secondary)
                            FlowRow(group.1.map(\.0)) { m in
                                chip(group.1.first { $0.0 == m }!.1, on: muscles.contains(m)) {
                                    var list = muscles
                                    if let i = list.firstIndex(of: m) { list.remove(at: i) } else { list.append(m) }
                                    musclesRaw = list.joined(separator: ",")
                                }
                            }
                        }
                    }
                    Stepper("Sets per exercise: \(setsPer)", value: $setsPer, in: 2...4)
                }
            }

            Section("Session") {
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
                Button {
                    setupWeights = true
                } label: {
                    LabeledContent("Smart weights", value: profile.map { $0.goal == "strength" ? "Strength" : $0.goal == "endurance" ? "Endurance" : "Muscle" } ?? "Set up · 5 questions")
                }
                ForEach(notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            }

            if !plan.isEmpty {
                Section {
                    ForEach(plan) { item in
                        HStack {
                            LiftThumb(lift: item.lift)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.lift.name).bold()
                                Text(detail(item)).font(.subheadline).foregroundStyle(.secondary)
                                if let w = suggestion(item) { Text(w.why).font(.caption).foregroundStyle(.tertiary) }
                                let tags = [item.warmup > 0 ? "\(item.warmup) warm-ups" : nil, item.rest.map { "rest \($0) s" }, item.group != nil ? "superset" : nil].compactMap { $0 }
                                if !tags.isEmpty { Text(tags.joined(separator: " · ")).font(.caption.weight(.semibold)).foregroundStyle(.pink) }
                                if item.lift.equipment == "barbell", let kg = suggestion(item)?.kg.flatMap({ $0 }), kg > 20 {
                                    Text("Each side: " + Progress.plates(kg).map { $0.formatted() }.joined(separator: " + ") + " kg").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            options(item)
                            Button("Swap") { swapping = item }.buttonStyle(.borderless)
                            StartOnWatchButton(exercise: Exercise(name: item.lift.name, cue: detail(item, short: true) + " · " + item.lift.cue),
                                               kg: (suggestion(item)?.kg).flatMap { $0 } ?? 0)
                        }
                    }
                    .onDelete { plan.remove(atOffsets: $0) }
                    .onMove { plan.move(fromOffsets: $0, toOffset: $1) }
                    Button { adding = true } label: { Label("Add exercise", systemImage: "plus.circle.fill") }
                    NavigationLink {
                        TrainScreen(plan: plan.map { item in
                            PlanStep(exercise: item.lift.name, cue: item.lift.cue, kg: (suggestion(item)?.kg).flatMap { $0 } ?? 0, sets: item.sets,
                                     rest: item.rest, warmup: item.warmup, group: item.group)
                        })
                    } label: { Label("Start session", systemImage: "play.circle.fill").bold() }
                    Button {
                        library.startSessionOnWatch(plan.map { item in
                            PlanStep(exercise: item.lift.name, cue: item.lift.cue, kg: (suggestion(item)?.kg).flatMap { $0 } ?? 0, sets: item.sets,
                                     rest: item.rest, warmup: item.warmup, group: item.group)
                        })
                    } label: { Label("Start session on Apple Watch", systemImage: "applewatch.radiowaves.left.and.right") }
                    Button("Add all to watch") {
                        var added = 0
                        for item in plan where !library.exercises.contains(where: { $0.name == item.lift.name }) {
                            if (try? library.add(Exercise(name: item.lift.name, cue: detail(item, short: true) + " · " + item.lift.cue))) != nil { added += 1 }
                        }
                        note = added == 0 ? "Already on your watch." : "Added \(added) to your watch library."
                    }
                } header: { Text("Your session") } footer: {
                    Text("A general starting point: stop each set with 1–3 reps in reserve and rest 60–120 s. Swipe to remove, hold to reorder. On the watch, every set and exercise runs by itself.")
                }
            }
        }
        .navigationTitle("Coach")
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom) { buildButton }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { if !plan.isEmpty { EditButton() } }
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = false; hideKeyboard() } }
        }
        .onAppear(perform: consumeAutoPlan)
        .onChange(of: autoPlan) { _, _ in consumeAutoPlan() }
        .sheet(isPresented: $setupWeights) { WeightSetup { profile = $0 } }
        .sheet(isPresented: $adding) {
            AddExerciseSheet(have: Set(plan.map(\.lift.name)), gear: gear, entries: library.entries) { lift in
                plan.append(Planner.Item(lift: lift, sets: plan.first?.sets ?? 3, reps: plan.first?.reps ?? 10))
            }
        }
        .sheet(item: $swapping) { item in
            SwapSheet(lift: item.lift, gear: gear, engine: engine, model: model) { new in
                if let i = plan.firstIndex(where: { $0.id == item.id }) { plan[i].lift = new }
            }
        }
    }

    private var model: String { engine == .claude ? claudeModel : gptModel }

    /// Rest, warm-up and superset for one planned exercise.
    private func options(_ item: Planner.Item) -> some View {
        let i = plan.firstIndex { $0.id == item.id } ?? 0
        let paired = i + 1 < plan.count && item.group != nil && plan[i + 1].group == item.group
        return Menu {
            Picker("Rest", selection: Binding(get: { item.rest ?? 0 }, set: { v in plan[i].rest = v == 0 ? nil : v })) {
                Text("Usual rest").tag(0)
                ForEach([45, 60, 90, 120, 180], id: \.self) { Text($0 < 60 ? "\($0) s" : $0 % 60 == 0 ? "\($0 / 60) min" : "\($0) s").tag($0) }
            }
            Toggle("2 warm-up sets", isOn: Binding(get: { item.warmup > 0 }, set: { plan[i].warmup = $0 ? 2 : 0 }))
            if i + 1 < plan.count {
                Toggle("Superset with next", isOn: Binding(get: { paired }, set: { on in
                    if on { let g = item.group ?? plan[i + 1].group ?? Int.random(in: 1...1_000_000); plan[i].group = g; plan[i + 1].group = g }
                    else { plan[i + 1].group = nil; if !plan.indices.contains(where: { $0 != i && plan[$0].group == item.group }) { plan[i].group = nil } }
                }))
            }
        } label: { Image(systemName: "slider.horizontal.3") }
        .buttonStyle(.borderless).accessibilityLabel("Options for \(item.lift.name)")
    }

    private func chip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .font(.subheadline.weight(on ? .semibold : .regular))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(on ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
            .foregroundStyle(on ? .white : .primary)
            .buttonStyle(.plain)
    }

    private func suggestion(_ item: Planner.Item) -> WeightSuggestion? {
        profile.flatMap { Weights.suggest(item.lift, library.entries, $0) }
    }
    private func detail(_ item: Planner.Item, short: Bool = false) -> String {
        let reps = profile.map { "\($0.range.lowerBound)–\($0.range.upperBound)" } ?? "\(item.reps)"
        var text = "\(item.sets)×\(reps)"
        if let w = suggestion(item), w.kg != nil {
            text += " @ " + Weights.label(w, item.lift) + (w.action == "up" ? " ↑" : w.action == "down" ? " ↓" : "")
        }
        return short ? text : text + " · \(item.lift.primaryMuscles.first ?? "") · \(item.lift.equipment)"
    }

    /// Pinned above the tab bar so it's always in reach.
    private var buildButton: some View {
        let ai = mode != "smart"
        let off = ai ? (busy || !ready || gear.isEmpty) : (muscles.isEmpty || gear.isEmpty)
        return Button {
            typing = false
            if ai { Task { await build() } } else { smartBuild() }
        } label: {
            Label(ai ? (busy ? "Thinking…" : "Build with AI") : (plan.isEmpty ? "Build my session" : "Rebuild session"),
                  systemImage: ai ? "sparkles" : "bolt.fill")
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                .foregroundStyle(.white)
                .background(LinearGradient(colors: [Color(red: 1, green: 0.48, blue: 0.09), Color(red: 1, green: 0.18, blue: 0.33), Color(red: 0.36, green: 0.13, blue: 0.9)],
                                           startPoint: .leading, endPoint: .trailing), in: Capsule())
                .opacity(off ? 0.45 : 1)
        }
        .disabled(off)
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(.bar)
    }

    private func smartBuild() {
        error = ""; note = ""
        let r = Planner.smart(muscles, gear: gear, minutes: minutes, sets: setsPer)
        plan = r.items; notes = r.notes
        if r.items.isEmpty { error = "No exercises for those muscles with your equipment." }
    }

    private func consumeAutoPlan() {
        guard let list = autoPlan else { return }
        autoPlan = nil
        mode = "smart"
        if list.isEmpty { error = "Everything is still recovering. Rest day?"; return }
        musclesRaw = list.joined(separator: ",")
        smartBuild()
    }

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
        busy = true; error = ""; note = ""; notes = []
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
                    TextField("Why? e.g. shoulder hurts, no bench", text: $reason).submitLabel(.done)
                    Button(busy ? "Thinking…" : "Ask AI") { Task { await ask() } }.disabled(busy || options.isEmpty)
                    if !error.isEmpty { Text(error).foregroundStyle(.orange) }
                } footer: { Text("Or pick any option below. Same main muscle, your equipment first.") }
                Section("Replace \(lift.name) with") {
                    ForEach(picks + options.filter { o in !picks.contains { $0.name == o.name } }, id: \.name) { l in
                        HStack {
                            LiftThumb(lift: l, loops: false)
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
            }
            .navigationTitle("Swap exercise").navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { hideKeyboard() } }
            }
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

/// Wrapping row of chips.
struct FlowRow<Content: View>: View {
    let items: [String]
    let content: (String) -> Content
    init(_ items: [String], @ViewBuilder content: @escaping (String) -> Content) { self.items = items; self.content = content }
    var body: some View {
        FlowLayout(spacing: 8) { ForEach(items, id: \.self) { content($0) } }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing; row = max(row, s.height)
        }
        return CGSize(width: width, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}

/// Add an exercise to the planned session: recovered muscles and your equipment first; search everything.
struct AddExerciseSheet: View {
    let have: Set<String>
    let gear: Set<String>
    let entries: [Entry]
    let onPick: (Lift) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let rec = Recovery.percent(entries)
        let score = { (l: Lift) in (rec[l.primaryMuscles.first ?? ""] ?? 100) + (gear.contains(l.equipment) ? 100 : 0) }
        let words = query.lowercased().split(separator: " ").map(String.init)
        let list = Lift.all.filter { l in !have.contains(l.name) && words.allSatisfy { w in (l.name + " " + l.equipment + " " + l.primaryMuscles.joined(separator: " ")).lowercased().contains(w) } }
            .sorted { score($0) > score($1) }.prefix(60)
        NavigationStack {
            List(Array(list), id: \.name) { l in
                HStack {
                    LiftThumb(lift: l, loops: false)
                    Button { onPick(l); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.name).bold().foregroundStyle(.primary)
                            let m = l.primaryMuscles.first ?? ""
                            Text("\(BodyFigure.label(m)) · \(l.equipment)" + ((rec[m] ?? 100) < Recovery.ready ? " · still recovering" : "") + (gear.contains(l.equipment) ? "" : " · needs other equipment"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search, e.g. rear delt, cable, squat")
            .navigationTitle("Add exercise").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
