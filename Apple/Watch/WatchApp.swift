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
                    SetScreen(exercise: Exercise(name: req.exercise, cue: req.cue), start: req)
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
    @StateObject private var recorder = Recorder()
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
    init(exercise: Exercise, preview: String? = nil, start: StartRequest? = nil) {
        self.exercise = exercise
        self.preview = preview
        self.start = start
        let match = Lift.find(exercise.name)
        lift = match
        _threshold = State(initialValue: match?.threshold ?? 0.4)
    }

    var body: some View {
        ScrollView {
            VStack {
                if !recorder.message.isEmpty { Text(recorder.message).foregroundStyle(.yellow) }
                switch recorder.phase {
                case .ready:
                    if let rest {
                        Text("Rest").font(.caption)
                        Text(String(format: "%d:%02d", rest / 60, rest % 60)).font(.system(size: 40, weight: .bold, design: .monospaced))
                        Button("Start now") { self.rest = nil; begin() }.tint(.green)
                        Button("Stop resting") { self.rest = nil }
                        Button("Finish workout") { self.rest = nil; Task { await Workout.shared.finish() } }.tint(.red)
                    } else {
                    if let lift { LiftDemo(id: lift.id, showLabel: false).padding(.bottom, 4) }
                    if !exercise.cue.isEmpty { Text(exercise.cue).font(.footnote) }
                    if lift?.profile == "manual" {
                        Toggle("Try sensor anyway", isOn: $experiment)
                    }
                    if lift?.profile != "manual" || experiment {
                    Adjustment("Peak \(threshold.formatted()) g", value: $threshold, in: 0.05...1, step: 0.05)
                    Button("Start set") { begin() }
                        .tint(.green)
                    }
                    Button("Log manually") { recorder.manualSet() }
                    }
                case .starting:
                    ProgressView()
                    Button("Cancel") { recorder.finish() }
                case .recording:
                    Text("\(recorder.reps)").font(.system(size: 56, weight: .bold)).foregroundStyle(.green)
                    Text(recorder.startDate, style: .timer)
                    Button("End set") { recorder.finish() }.tint(.orange)
                case .review:
                    Adjustment("\(recorder.reps) reps", value: $recorder.reps, in: 0...999, step: 1) { autoSave = 0 }
                    Adjustment("\(kg.formatted()) kg", value: $kg, in: 0...1000, step: 0.5) { autoSave = 0 }
                    Adjustment("RPE \(rpe.formatted())", value: $rpe, in: 1...10, step: 0.5) { autoSave = 0 }
                    Button(autoSave > 0 ? "Save set · \(autoSave)" : "Save set") { save(resting: true) }
                        .disabled(recorder.reps == 0).tint(.green)
                    Button("Discard", role: .destructive) { autoSave = 0; recorder.finish() }
                }
            }
        }.navigationTitle(exercise.name)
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
             case "review": recorder.phase = .review; recorder.reps = 10; kg = 12.5; rpe = 8
             case "rest": rest = 47
             default: break
             }
         }
         #endif
    }

    private func shareLive() {
        let phase = rest != nil ? "rest" : { switch recorder.phase { case .recording, .starting: "recording"; case .review: "review"; case .ready: "ready" } }()
        library.sendLive(LiveSet(exercise: exercise.name, reps: recorder.reps, phase: phase, bpm: Workout.shared.bpm))
    }

    private func begin() {
        Task { await recorder.start(threshold: threshold, cooldown: lift?.cooldown ?? 0.8) }
    }

    private func save(resting: Bool) {
        autoSave = 0
        let sensed = recorder.message.hasPrefix("Set ended") || recorder.message.isEmpty
        recorder.save(to: library, exercise: exercise.name, kg: kg, effort: rpe)
        if resting && sensed && recorder.phase == .ready { rest = restSeconds }
    }

    /// Carries kg and RPE over from the last set of this exercise, then saves after 5 s unless the
    /// wearer adjusts something. The first set of an exercise waits for a tap, so a guessed RPE is never saved.
    private func review() async {
        guard recorder.phase == .review else { autoSave = 0; return }
        guard let last = library.entries.first(where: { $0.exercise == exercise.name }) else { return }
        kg = last.weight_kg
        rpe = last.rpe
        guard recorder.reps > 0 else { return }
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
                begin()
                return
            }
            rest = left - 1
            if left - 1 == 3 { WKInterfaceDevice.current().play(.notification) }
        }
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
