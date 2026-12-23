import SwiftUI

@main
struct RepwaveWatch: App {
    @StateObject private var library = Library()
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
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
                }.navigationTitle("Repwave")
            }.environmentObject(library)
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
    private let lift: Lift?
    init(exercise: Exercise) {
        self.exercise = exercise
        let match = Lift.lookup(exercise.name)
        lift = match
        _threshold = State(initialValue: match?.threshold ?? 0.4)
    }

    var body: some View {
        ScrollView {
            VStack {
                if !recorder.message.isEmpty { Text(recorder.message).foregroundStyle(.yellow) }
                switch recorder.phase {
                case .ready:
                    Text(exercise.cue)
                    if let lift { Text(lift.motion) }
                    if lift?.profile == "manual" {
                        Toggle("Try sensor anyway", isOn: $experiment)
                    }
                    if lift?.profile != "manual" || experiment {
                    Adjustment("Peak \(threshold.formatted()) g", value: $threshold, in: 0.05...1, step: 0.05)
                    Button("Start set") { Task { await recorder.start(threshold: threshold, cooldown: lift?.cooldown ?? 0.8) } }
                        .tint(.green)
                    }
                    Button("Log manually") { recorder.manualSet() }
                case .starting:
                    ProgressView()
                    Button("Cancel") { recorder.finish() }
                case .recording:
                    Text("\(recorder.reps)").font(.system(size: 56, weight: .bold)).foregroundStyle(.green)
                    Text(recorder.startDate, style: .timer)
                    Button("End set") { recorder.finish() }.tint(.orange)
                case .review:
                    Adjustment("\(recorder.reps) reps", value: $recorder.reps, in: 0...999, step: 1)
                    Adjustment("\(kg.formatted()) kg", value: $kg, in: 0...1000, step: 0.5)
                    Adjustment("RPE \(rpe.formatted())", value: $rpe, in: 1...10, step: 0.5)
                    Button("Save set") {
                        recorder.save(to: library, exercise: exercise.name, kg: kg, effort: rpe)
                    }.disabled(recorder.reps == 0).tint(.green)
                    Button("Discard", role: .destructive) { recorder.finish() }
                }
            }
        }.navigationTitle(exercise.name)
         .navigationBarBackButtonHidden(recorder.phase != .ready)
    }
}

private struct Adjustment<T: Comparable & AdditiveArithmetic>: View {
    let title: String
    @Binding var value: T
    let range: ClosedRange<T>
    let step: T

    init(_ title: String, value: Binding<T>, in range: ClosedRange<T>, step: T) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
    }

    var body: some View {
        VStack {
            Text(title)
            HStack {
                Button("−") { value = max(range.lowerBound, value - step) }
                    .disabled(value <= range.lowerBound)
                Button("+") { value = min(range.upperBound, value + step) }
                    .disabled(value >= range.upperBound)
            }
        }
    }
}
