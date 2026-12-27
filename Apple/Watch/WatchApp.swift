import SwiftUI
import WatchKit
import HealthKit

/// Launched from the phone (WatchLauncher): start the strength workout right away.
final class WatchDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in try? await Workout.shared.ensureRunning() }
    }
}

@main
struct RepwaveWatch: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @StateObject private var library = Library()
    @State private var started: StartRequest?
    @StateObject private var workout = Workout.shared
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Group {
                #if DEBUG
                // Simulator screenshots: launch with `-screen ready|recording|review|rest` to open a set directly.
                if let screen = UserDefaults.standard.string(forKey: "screen") {
                    SetScreen(exercise: Exercise(name: "Dumbbell Bicep Curl", cue: "Elbows tucked, full range"), preview: screen)
                } else { home }
                #else
                home
                #endif
                }
                .navigationDestination(item: $started) { req in
                    if let plan = req.plan, !plan.isEmpty { SessionRunner(plan: plan) }
                    else { SetScreen(exercise: Exercise(name: req.exercise, cue: req.cue), start: req) }
                }
            }
            .onChange(of: library.startRequest) { _, req in if let req { started = req; library.startRequest = nil } }
            .environmentObject(library).environmentObject(workout)
        }
    }

    private var home: some View {
                List {
                    WorkoutBanner()
                    NavigationLink("All exercises") { CatalogScreen() }
                    Section("Start a set") {
                        ForEach(library.exercises) { exercise in
                            NavigationLink(exercise.name) { SetScreen(exercise: exercise) }
                        }
                    }
                    NavigationLink("History") {
                        List(library.entries) { item in
                            VStack(alignment: .leading) {
                                Text(item.exercise)
                                Text(item.timestamp.formatted()).font(.caption2)
                                Text("\(item.reps) × \(item.weight_kg.formatted()) kg")
                                Button("Resend") { library.send(item) }
                            }
                        }.navigationTitle("History")
                    }
                    Text(library.status).font(.caption2)
                }.navigationTitle("RepWave")
    }
}

/// Running workout: time, sets, and Finish. After finishing, says where it was saved.
struct WorkoutBanner: View {
    @EnvironmentObject private var workout: Workout
    var body: some View {
        if workout.active, let started = workout.started {
            Section("Workout") {
                HStack {
                    Text(started, style: .timer).font(.system(.title3, design: .rounded).monospacedDigit())
                    Spacer()
                    Text("\(workout.sets) set\(workout.sets == 1 ? "" : "s")").foregroundStyle(.secondary)
                }
                if let bpm = workout.bpm {
                    Label("\(Int(bpm)) bpm", systemImage: "heart.fill").foregroundStyle(.red)
                        .font(.system(.body, design: .rounded).monospacedDigit())
                }
                Button("Finish workout") { Task { await workout.finish() } }.tint(.red)
            }
        } else if !workout.message.isEmpty {
            Text(workout.message).font(.footnote).foregroundStyle(.green)
        }
    }
}

struct SetScreen: View {
    let exercise: Exercise
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var workout: Workout
    @StateObject private var recorder = Recorder()
    /// Digital Crown value while reviewing; mirrors the rep count.
    @State private var crown = 0.0
    @State private var kg = 0.0
    @State private var rpe = 8.0
    @State private var experiment = false
    @State private var threshold: Double
    /// Seconds left before the reviewed set saves itself; 0 means auto-save is off or was cancelled.
    @State private var autoSave = 0
    /// Seconds left of rest before the next set starts by itself; nil when not resting.
    @State private var rest: Int?
    @AppStorage("restSeconds") private var restSeconds = 60
    private let lift: Lift?
    private let preview: String?
    private let start: StartRequest?
    /// Part of a session from the phone: which exercise this is, how many sets, and what's next.
    private let step: SessionStep?
    /// Session: called after each saved set (true = it was a warm-up); says what comes next.
    private let onSaved: ((Bool) -> SessionNext)?
    /// Session: switch to the next exercise (after the rest).
    private let onAdvance: (() -> Void)?
    @State private var pending: SessionNext?
    init(exercise: Exercise, preview: String? = nil, start: StartRequest? = nil, step: SessionStep? = nil,
         onSaved: ((Bool) -> SessionNext)? = nil, onAdvance: (() -> Void)? = nil) {
        self.exercise = exercise
        self.preview = preview
        self.start = start
        self.step = step
        self.onSaved = onSaved
        self.onAdvance = onAdvance
        let match = Lift.find(exercise.name)
        lift = match
        _threshold = State(initialValue: match?.threshold ?? 0.4)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let step {
                    Text(step.label).font(.caption2.weight(.semibold)).foregroundStyle(.pink).multilineTextAlignment(.center)
                }
                if !recorder.message.isEmpty {
                    Text(recorder.message).font(.footnote).multilineTextAlignment(.center)
                        .foregroundStyle(recorder.message.hasPrefix("Saved") ? .green : recorder.message.hasPrefix("Set done") ? .secondary : .yellow)
                }
                switch recorder.phase {
                case .ready:
                    if let rest { restView(rest) } else { readyView }
                case .starting:
                    ProgressView().padding(.top, 20)
                    Text("Starting workout…").font(.footnote).foregroundStyle(.secondary)
                    Button("Cancel") { recorder.finish() }
                case .recording:
                    CountingRing(reps: recorder.reps)
                    HStack {
                        Text(recorder.startDate, style: .timer).monospacedDigit()
                        Spacer()
                        if let bpm = workout.bpm {
                            Label("\(Int(bpm))", systemImage: "heart.fill").foregroundStyle(.red).monospacedDigit()
                        }
                    }.font(.system(.body, design: .rounded)).padding(.horizontal, 4)
                    Button { recorder.finish() } label: { Label("End set", systemImage: "stop.fill") }
                        .tint(.orange)
                case .review:
                    reviewView
                }
            }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
         .navigationBarBackButtonHidden(recorder.phase != .ready)
         .task(id: recorder.phase) { await review() }
         .task(id: rest == nil) { await resting() }
         // Started from the phone: use its weight and begin straight away.
         .task { if let start, recorder.phase == .ready { if start.kg > 0 { kg = start.kg }; begin() } }
         // Let the phone follow the set live.
         .onChange(of: recorder.reps) { _, _ in shareLive() }
         .onChange(of: recorder.phase) { _, _ in shareLive() }
         .onChange(of: rest == nil) { _, _ in shareLive() }
         .onDisappear { library.sendLive(LiveSet(exercise: exercise.name, reps: 0, phase: "done", bpm: nil)) }
         #if DEBUG
         .onAppear {
             switch preview {
             case "recording": recorder.phase = .recording; recorder.reps = 7
             case "review": recorder.message = "Set done"; recorder.phase = .review; recorder.reps = 10; kg = 12.5; rpe = 8
             case "rest": rest = 47
             default: break
             }
         }
         #endif
    }

    // MARK: Screens

    private var readyView: some View {
        VStack(spacing: 10) {
            if !exercise.cue.isEmpty {
                Text(exercise.cue).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3)
            }
            if lift?.profile == "manual" && !experiment {
                Text("Wrist motion can't count this one reliably.").font(.footnote).multilineTextAlignment(.center)
                Button("Log manually") { recorder.manualSet() }.buttonStyle(.borderedProminent).tint(.green)
                Toggle("Try sensor anyway", isOn: $experiment)
            } else {
                Button { begin() } label: { Label("Start set", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(.green).controlSize(.large)
                Button("Log manually") { recorder.manualSet() }
                Adjustment("Sensitivity \(threshold.formatted()) g", value: $threshold, in: 0.05...1, step: 0.05)
                    .font(.footnote)
            }
        }
    }

    private var reviewView: some View {
        VStack(spacing: 8) {
            VStack(spacing: -2) {
                Text("\(recorder.reps)").font(.system(size: 50, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText()).foregroundStyle(.green)
                Text("reps · turn the Crown").font(.caption2).foregroundStyle(.secondary)
            }
            .focusable()
            .digitalCrownRotation($crown, from: 0, through: 999, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onAppear { crown = Double(recorder.reps) }
            .onChange(of: crown) { _, v in
                let n = Int(v.rounded())
                if n != recorder.reps { autoSave = 0; withAnimation(.snappy) { recorder.reps = n } }
            }
            Adjustment("\(kg.formatted()) kg", value: $kg, in: 0...1000, step: 0.5) { autoSave = 0 }
            Adjustment("RPE \(rpe.formatted())", value: $rpe, in: 1...10, step: 0.5) { autoSave = 0 }
            Button { save(resting: true) } label: {
                Label(autoSave > 0 ? "Save · \(autoSave)" : "Save set", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.green).disabled(recorder.reps == 0)
            Button("Discard", role: .destructive) { autoSave = 0; WKInterfaceDevice.current().play(.retry); recorder.finish() }
        }
    }

    private func restView(_ left: Int) -> some View {
        VStack(spacing: 10) {
            Gauge(value: Double(left), in: 0...Double(max(restSeconds, left))) {
                Text("Rest")
            } currentValueLabel: {
                Text(String(format: "%d:%02d", left / 60, left % 60)).monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity).tint(.green).scaleEffect(1.5).frame(height: 84)
            Text({ if case .other(_, let name)? = pending { return "Next: \(name)" }; return "Next set starts by itself" }())
                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { self.rest = nil; next() } label: { Label("Start now", systemImage: "play.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(.green)
            Button("Stop resting") { self.rest = nil }
            Button("Finish workout") { self.rest = nil; Task { await Workout.shared.finish() } }.tint(.red)
        }
    }

    private func shareLive() {
        let phase = rest != nil ? "rest" : { switch recorder.phase { case .recording, .starting: "recording"; case .review: "review"; case .ready: "ready" } }()
        library.sendLive(LiveSet(exercise: exercise.name, reps: recorder.reps, phase: phase, bpm: Workout.shared.bpm))
    }

    /// After rest: the next set here, or (in a session) the next exercise.
    private func next() {
        if case .other? = pending { pending = nil; onAdvance?() } else { pending = nil; begin() }
    }

    private func begin() {
        Task { await recorder.start(threshold: threshold, cooldown: lift?.cooldown ?? 0.8) }
    }

    private func save(resting: Bool) {
        autoSave = 0
        let sensed = recorder.message.hasPrefix("Set done") || recorder.message.isEmpty
        recorder.save(to: library, exercise: exercise.name, kg: kg, effort: rpe, warmup: step?.warmup ?? false)
        guard recorder.phase == .ready else { return }
        if !recorder.message.hasPrefix("🏆") { WKInterfaceDevice.current().play(.success) }
        guard let onSaved else { if resting && sensed { rest = restSeconds }; return }
        let n = onSaved(step?.warmup ?? false)
        pending = n
        switch n {
        case .finished: break
        case .same(let r, let nextKg): if let nextKg { kg = nextKg }; rest = r
        case .other(let r, _): rest = r
        }
    }

    /// Done screen: carries kg and RPE over from the last set of this exercise (or the weight the phone
    /// sent), then saves by itself after 5 s. Touching anything stops the countdown.
    private func review() async {
        guard recorder.phase == .review else { autoSave = 0; return }
        if let last = library.entries.first(where: { $0.exercise == exercise.name }) {
            if start?.kg ?? 0 == 0 { kg = last.weight_kg }
            rpe = last.rpe
        }
        crown = Double(recorder.reps)
        guard recorder.reps > 0, recorder.message.hasPrefix("Set done") || recorder.message.isEmpty, preview == nil else { return }
        autoSave = 5
        while autoSave > 0 {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || autoSave == 0 || recorder.phase != .review { return }
            autoSave -= 1
        }
        save(resting: true)
    }

    /// Counts the rest down, then starts the next set without a tap.
    private func resting() async {
        while let left = rest {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || rest == nil { return }
            if left <= 1 {
                rest = nil
                WKInterfaceDevice.current().play(.start)
                next()
                return
            }
            rest = left - 1
            if left - 1 == 3 { WKInterfaceDevice.current().play(.notification) }
        }
    }
}

struct SessionStep: Hashable { let label: String; let warmup: Bool }
enum SessionNext: Hashable { case same(rest: Int, kg: Double?), other(rest: Int, name: String), finished }

/// A whole session started from the phone, with no taps: warm-ups, then working sets, rest (per
/// exercise if set), supersets alternating set by set, then the next exercise. Ends the workout
/// (saved to Apple Health) after the last set. Same order rule as web/progress.js nextIndex.
struct SessionRunner: View {
    let plan: [PlanStep]
    @State private var index = 0
    @State private var done: [Int]
    @State private var warm: [Int]
    @State private var finished = false
    @AppStorage("restSeconds") private var restSeconds = 60
    @EnvironmentObject private var workout: Workout
    init(plan: [PlanStep]) {
        self.plan = plan
        _done = State(initialValue: Array(repeating: 0, count: plan.count))
        _warm = State(initialValue: Array(repeating: 0, count: plan.count))
    }
    private func sets(_ k: Int) -> Int { max(1, plan[k].sets) }
    private func left(_ k: Int) -> Bool { done[k] < sets(k) || warm[k] < (plan[k].warmup ?? 0) }
    private func warming(_ k: Int) -> Bool { warm[k] < (plan[k].warmup ?? 0) }
    private func kg(_ k: Int) -> Double { warming(k) ? Progress.warmKg(plan[k].kg, warm[k]) : plan[k].kg }

    private func nextIndex(after i: Int, wasWarmup: Bool) -> Int? {
        if wasWarmup && left(i) { return i }
        if let g = plan[i].group {
            let mates = plan.indices.filter { plan[$0].group == g }
            for k in mates.filter({ $0 > i }) + mates.filter({ $0 <= i }) where left(k) { return k }
        }
        if left(i) { return i }
        return plan.indices.first(where: left)
    }

    var body: some View {
        if finished {
            ScrollView {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
                    Text("Session complete").font(.headline)
                    Text(workout.message.isEmpty ? "\(plan.count) exercises done" : workout.message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding(.top, 10)
            }
        } else {
            let p = plan[index]
            let label = warming(index) ? "Warm-up \(warm[index] + 1) of \(plan[index].warmup ?? 0)" : "Exercise \(index + 1) of \(plan.count) · set \(min(done[index] + 1, sets(index))) of \(sets(index))"
            SetScreen(exercise: Exercise(name: p.exercise, cue: p.cue),
                      start: StartRequest(exercise: p.exercise, cue: p.cue, kg: kg(index)),
                      step: SessionStep(label: (p.group != nil ? "Superset · " : "") + label, warmup: warming(index)),
                      onSaved: { wasWarm in
                          if wasWarm { warm[index] += 1 } else { done[index] += 1 }
                          guard let k = nextIndex(after: index, wasWarmup: wasWarm) else {
                              finished = true; Task { await Workout.shared.finish() }; return .finished
                          }
                          let usual = plan[index].rest ?? restSeconds
                          if k == index { return .same(rest: wasWarm ? min(usual, 60) : usual, kg: kg(k)) }
                          let superset = plan[index].group != nil && plan[k].group == plan[index].group
                          pendingIndex = k
                          return .other(rest: superset ? 15 : max(usual, 90), name: plan[k].exercise)
                      },
                      onAdvance: { index = pendingIndex })
            .id(index)
        }
    }
    @State private var pendingIndex = 0
}

/// The live rep count inside softly pulsing rings, with an animated "Counting" label, so it's clear
/// at a glance that the watch is listening. Each new rep bumps the number. Respects Reduce Motion.
struct CountingRing: View {
    let reps: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if !reduceMotion {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().stroke(Color.green.opacity(0.55), lineWidth: 2)
                            .scaleEffect(pulse ? 1.18 : 0.78).opacity(pulse ? 0 : 0.9)
                            .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(Double(i) * 0.6), value: pulse)
                    }
                }
                Circle().fill(Color.green.opacity(0.16))
                Circle().stroke(Color.green, lineWidth: 3)
                Text("\(reps)").font(.system(size: 50, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.green).contentTransition(.numericText()).animation(.snappy, value: reps)
            }
            .frame(width: 104, height: 104)
            Label("Counting", systemImage: "waveform")
                .font(.caption.weight(.semibold)).foregroundStyle(.green)
                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
        }
        .onAppear { pulse = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Counting reps: \(reps)")
    }
}

private struct Adjustment<T: Comparable & AdditiveArithmetic>: View {
    let title: String
    @Binding var value: T
    let range: ClosedRange<T>
    let step: T
    let touched: () -> Void

    init(_ title: String, value: Binding<T>, in range: ClosedRange<T>, step: T, touched: @escaping () -> Void = {}) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
        self.touched = touched
    }

    var body: some View {
        VStack {
            Text(title)
            HStack {
                Button("−") { touched(); value = max(range.lowerBound, value - step) }
                    .disabled(value <= range.lowerBound)
                Button("+") { touched(); value = min(range.upperBound, value + step) }
                    .disabled(value >= range.upperBound)
            }
        }
    }
}
