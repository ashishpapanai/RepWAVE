import SwiftUI
import CoreMotion
import WatchConnectivity

/// Three ways to count a set on iPhone, like the Android app: an Apple Watch, the phone strapped to
/// the moving forearm (same counter and hands-free end as the watches), or manual (tap or type).
enum CountMode: String, CaseIterable, Identifiable {
    case watch = "Watch", phone = "Strap phone", manual = "Manual"
    var id: String { rawValue }
    var icon: String { switch self { case .watch: "applewatch"; case .phone: "iphone"; case .manual: "hand.tap" } }
}

/// Counts reps from the iPhone's motion while it's strapped on.
@MainActor final class PhoneCounter: ObservableObject {
    enum Phase { case idle, countdown, counting }
    @Published var phase = Phase.idle
    @Published var reps = 0
    @Published var countdown = 3
    @Published var ended: SetEnd.Reason?
    private(set) var started = Date()
    /// Motion of the current set, same columns as the watch (see MotionFile.header).
    private(set) var samples = ""
    private let motion = CMMotionManager()
    private var detector = Detector()
    private var setEnd = SetEnd()
    private var task: Task<Void, Never>?

    var available: Bool { motion.isDeviceMotionAvailable }

    func begin(threshold: Double, cooldown: Double) {
        stop()
        reps = 0; ended = nil; samples = ""; phase = .countdown; countdown = 3
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            // Time to strap the phone on.
            while countdown > 0 {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                countdown -= 1
            }
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            detector = Detector(threshold: threshold, cooldown: cooldown); setEnd = SetEnd()
            started = .now; phase = .counting
            motion.deviceMotionUpdateInterval = 0.02
            motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let self, let data, self.phase == .counting else { return }
                let a = data.userAcceleration, g = data.rotationRate, down = data.gravity   // the counter works on motion with gravity in it
                self.detector.push(data.timestamp, a.x + down.x, a.y + down.y, a.z + down.z)
                self.samples += "\(data.timestamp),\(a.x),\(a.y),\(a.z),\(g.x),\(g.y),\(g.z),\(down.x),\(down.y),\(down.z)\n"
                let why = self.setEnd.check(data.timestamp, self.detector)
                if self.setEnd.kept > self.reps { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
                self.reps = self.setEnd.kept
                if let why { self.finish(why) }
                if Date.now.timeIntervalSince(self.started) > 600 { self.finish(.idle) }
            }
        }
    }

    func finish(_ why: SetEnd.Reason = .idle) {
        guard phase != .idle else { return }
        motion.stopDeviceMotionUpdates(); task?.cancel()
        phase = .idle; ended = why
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func stop() {
        motion.stopDeviceMotionUpdates(); task?.cancel(); phase = .idle
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

struct TrainScreen: View {
    @EnvironmentObject private var library: Library
    @StateObject private var counter = PhoneCounter()
    @AppStorage("countMode") private var savedMode = ""
    @AppStorage("restSeconds") private var usualRest = 90
    @State private var mode = CountMode.phone
    @State private var queue: SessionQueue?
    @State private var single: Exercise?
    @State private var reviewing = false
    /// Motion of the set being checked; empty for a manual set.
    @State private var recording = ""
    @State private var reps = 0
    @State private var kg = 0.0
    @State private var rpe = 8.0
    @State private var autoSave = 0
    @State private var rest: Int?
    @State private var restTotal = 90
    @State private var message = ""
    @State private var finished = false
    @State private var setStart = Date()

    init(plan: [PlanStep]) { _queue = State(initialValue: plan.isEmpty ? nil : SessionQueue(plan)) }
    init(exercise: Exercise, kg: Double = 0) {
        _single = State(initialValue: exercise)
        _kg = State(initialValue: kg)
    }

    private var name: String { queue?.step.exercise ?? single?.name ?? "" }
    private var lift: Lift? { Lift.find(name) }
    private var watchReady: Bool {
        let s = WCSession.default
        return WCSession.isSupported() && s.activationState == .activated && s.isPaired && s.isWatchAppInstalled
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    if let queue { Text(queue.label).font(.caption.weight(.semibold)).foregroundStyle(.pink) }
                    Text(name).font(.title2.bold())
                    if counter.phase == .idle, let lift { Text(lift.cue).font(.subheadline).foregroundStyle(.secondary) }
                }
                if !finished, let lift, let p = lift.photos {
                    // Stays during the set, smaller, so the rep count is still in view.
                    LiftDemo(id: p.id, similarTo: p.similarTo ?? (lift.name.localizedCaseInsensitiveCompare(name) == .orderedSame ? nil : lift.name))
                        .id(p.id)
                        .frame(maxWidth: counter.phase == .idle ? 320 : 190).frame(maxWidth: .infinity)
                }
                if !finished, counter.phase == .idle, let lift { DisclosureGroup("How to do it") { LiftSteps(lift: lift) } }
                Picker("Count with", selection: $mode) {
                    ForEach(CountMode.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(counter.phase != .idle || reviewing)
                .onChange(of: mode) { _, m in savedMode = m.rawValue }
            }
            if finished {
                Section {
                    Label("Session complete. Nice work.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            } else if let rest {
                restSection(rest)
            } else if reviewing {
                reviewSection
            } else {
                switch mode {
                case .watch: watchSection
                case .phone: phoneSection
                case .manual: manualSection
                }
            }
            if !message.isEmpty { Section { Text(message).font(.subheadline) } }
        }
        .navigationTitle("Train").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let m = CountMode(rawValue: savedMode) { mode = m } else { mode = watchReady ? .watch : .phone }
            if kg == 0 { kg = queue?.kg ?? lastKg }
        }
        .onDisappear { counter.stop() }
        .onChange(of: counter.ended) { _, why in
            guard let why else { return }
            message = why == .different ? "Movement changed, set done." : "Set done."
            openReview(reps: counter.reps, auto: counter.reps > 0, motion: counter.samples)
        }
        .task(id: autoSave > 0) { await tickAutoSave() }
        .task(id: rest == nil) { await tickRest() }
    }

    // MARK: Modes

    private var watchSection: some View {
        Section {
            if watchReady {
                Text("Your Apple Watch counts the reps, ends each set by itself and saves to Apple Health. Follow along in the banner at the top.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button {
                    if let queue { library.startSessionOnWatch(Array(queue.plan)) } else { library.startOnWatch(Exercise(name: name, cue: lift?.cue ?? ""), kg: kg) }
                } label: { Label(queue == nil ? "Start on Apple Watch" : "Start session on Apple Watch", systemImage: "applewatch.radiowaves.left.and.right").frame(maxWidth: .infinity).bold() }
                .buttonStyle(.borderedProminent).tint(.pink).controlSize(.large)
                if let live = library.live { Text("\(live.exercise): \(live.reps) reps").monospacedDigit() }
            } else {
                Text(library.watchAppMissing ? "RepWave isn't on your Apple Watch yet. Install it from the Exercises tab, or strap your phone on." : "No Apple Watch paired. Strap your phone on or log manually.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Use the phone instead") { mode = .phone }
            }
        } header: { Text("Apple Watch") }
    }

    private var phoneSection: some View {
        Section {
            if counter.phase != .counting { HStack(alignment: .top, spacing: 12) {
                Image(systemName: "iphone.gen3").font(.title).foregroundStyle(.pink)
                Text("Strap the phone to the forearm of the arm that moves, close to the wrist (upper arm or chest for squats and lunges). A phone on the bench or in a pocket can't count.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } }
            countRing
            switch counter.phase {
            case .idle:
                Button { setStart = .now; message = ""; counter.begin(threshold: lift?.threshold ?? 0.2, cooldown: lift?.cooldown ?? 1.1) } label: {
                    Label("Start set", systemImage: "play.fill").frame(maxWidth: .infinity).bold()
                }
                .buttonStyle(.borderedProminent).tint(.green).controlSize(.large).disabled(!counter.available)
                if !counter.available { Text("This iPhone has no motion sensor available.").font(.footnote) }
            case .countdown:
                Button("Cancel", role: .cancel) { counter.stop() }
            case .counting:
                Button { counter.finish() } label: { Label("End set", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).tint(.orange).controlSize(.large)
            }
        } header: { Text("Strap your phone on") } footer: { Text("The set ends by itself when you stop or the movement changes, saves itself, and the next set starts after rest.") }
    }

    private var countRing: some View {
        let label = counter.phase == .countdown ? "\(counter.countdown)" : "\(counter.reps)"
        return VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.green.opacity(0.2), lineWidth: 10)
                Circle().stroke(counter.phase == .counting ? Color.green : Color.secondary.opacity(0.3), lineWidth: 4)
                Text(label).font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText()).animation(.snappy, value: label).foregroundStyle(counter.phase == .counting ? .green : .primary)
            }.frame(width: 150, height: 150)
            Text(counter.phase == .countdown ? "Strap it on…" : counter.phase == .counting ? "Counting" : "Reps").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 6)
    }

    private var manualSection: some View {
        Section {
            Button { reps += 1; UIImpactFeedbackGenerator(style: .rigid).impactOccurred() } label: {
                VStack(spacing: 4) {
                    Text("\(reps)").font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("Tap for each rep").font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, minHeight: 150)
            }
            .buttonStyle(.bordered).tint(.pink)
            Button("Done, check the set") { setStart = .now.addingTimeInterval(-Double(max(reps, 1)) * 3); openReview(reps: reps, auto: false) }
                .frame(maxWidth: .infinity)
            Button("Type the reps instead") { setStart = .now; openReview(reps: 0, auto: false) }.frame(maxWidth: .infinity)
        } header: { Text("Manual") }
    }

    // MARK: Review, save, rest

    private var reviewSection: some View {
        Section {
            Stepper("\(reps) reps", value: $reps, in: 0...999).onChange(of: reps) { _, _ in autoSave = 0 }
            Stepper("\(kg.formatted()) kg" + (lift?.equipment == "barbell" && kg > 20 ? "  ·  each side " + Progress.plates(kg).map { $0.formatted() }.joined(separator: "+") : ""),
                    value: $kg, in: 0...1000, step: 0.5).onChange(of: kg) { _, _ in autoSave = 0 }
            Stepper("RPE \(rpe.formatted())", value: $rpe, in: 1...10, step: 0.5).onChange(of: rpe) { _, _ in autoSave = 0 }
            Button { save() } label: { Text(autoSave > 0 ? "Save set · \(autoSave)" : "Save set").frame(maxWidth: .infinity).bold() }
                .buttonStyle(.borderedProminent).tint(.green).disabled(reps == 0)
            Button("Discard", role: .destructive) { autoSave = 0; reviewing = false; reps = 0 }
        } header: { Text(queue?.warming == true ? "Warm-up" : "Check the set") }
    }

    private func restSection(_ left: Int) -> some View {
        Section {
            Gauge(value: Double(left), in: 0...Double(max(restTotal, left))) { Text("Rest") } currentValueLabel: {
                Text(String(format: "%d:%02d", left / 60, left % 60)).monospacedDigit()
            }.gaugeStyle(.accessoryCircularCapacity).tint(.green).scaleEffect(1.6).frame(maxWidth: .infinity).frame(height: 110)
            Text(queue.map { "Next: \($0.step.exercise)" } ?? "Rest, then the next set").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            Button { rest = nil; nextSet() } label: { Label("Start now", systemImage: "play.fill").frame(maxWidth: .infinity).bold() }
                .buttonStyle(.borderedProminent).tint(.green)
            Button("+15 s") { rest = left + 15; restTotal += 15 }.frame(maxWidth: .infinity)
        } header: { Text("Rest") }
    }

    private var lastKg: Double { library.entries.first { $0.exercise == name && $0.warmup != true }?.weight_kg ?? 0 }

    private func openReview(reps r: Int, auto: Bool, motion: String = "") {
        reps = r
        recording = motion
        if let last = library.entries.first(where: { $0.exercise == name && $0.warmup != true }) { rpe = last.rpe }
        reviewing = true
        autoSave = auto ? 5 : 0
    }

    private func tickAutoSave() async {
        while autoSave > 0 {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || autoSave == 0 { return }
            autoSave -= 1
            if autoSave == 0 { save() }
        }
    }

    private func save() {
        autoSave = 0
        guard reps > 0 else { return }
        var e = Entry(timestamp: setStart, exercise: name, reps: reps, weight_kg: kg, rpe: rpe)
        if queue?.warming == true { e.warmup = true }
        if !recording.isEmpty { e.recorder = "iPhone" }
        let best = Progress.newBest(library.entries, e)
        do { try library.store(e) } catch { message = error.localizedDescription; return }
        if !recording.isEmpty { library.storeMotion(MotionFile.header + recording, for: e); recording = "" }
        reviewing = false
        if let best { message = "🏆 New best · \(best)"; UINotificationFeedbackGenerator().notificationOccurred(.success) }
        else { message = "Saved \(reps) reps" }
        reps = 0
        if var q = queue {
            guard let next = q.saved(usualRest: usualRest) else { queue = q; finished = true; counter.stop(); return }
            queue = q
            kg = q.kg > 0 ? q.kg : (next.changed ? lastKg : kg)
            restTotal = next.rest; rest = next.rest
        } else {
            restTotal = usualRest; rest = usualRest
        }
    }

    private func tickRest() async {
        while let left = rest {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || rest == nil { return }
            if left == 4 { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            if left <= 1 { rest = nil; UINotificationFeedbackGenerator().notificationOccurred(.warning); nextSet(); return }
            rest = left - 1
        }
    }

    /// After rest: hands-free with the phone strapped on; manual waits for you.
    private func nextSet() {
        if mode == .phone { setStart = .now; counter.begin(threshold: lift?.threshold ?? 0.2, cooldown: lift?.cooldown ?? 1.1) }
    }
}
