import SwiftUI
import Charts

/// One exercise over time: best set per workout, all-time bests, and recent workouts.
struct ExerciseHistory: View {
    let name: String
    @EnvironmentObject private var library: Library
    var body: some View {
        let days = Progress.history(library.entries, name)
        let weighted = days.contains { $0.best.weight_kg > 0 }
        let value = { (d: Progress.Day) in weighted ? Progress.e1rm(d.best) : Double(d.best.reps) }
        List {
            if days.isEmpty { Text("No working sets of \(name) yet.").foregroundStyle(.secondary) }
            else {
                Section {
                    Chart(days.suffix(30)) { d in
                        LineMark(x: .value("Day", d.day), y: .value(weighted ? "Est. 1RM" : "Reps", value(d))).interpolationMethod(.monotone)
                        PointMark(x: .value("Day", d.day), y: .value(weighted ? "Est. 1RM" : "Reps", value(d)))
                    }
                    .foregroundStyle(.pink).frame(height: 180).chartYScale(domain: .automatic(includesZero: false))
                } footer: { Text(weighted ? "Estimated one-rep max from your best set of each workout" : "Most reps in a set, each workout") }
                let all = days.map(\.best)
                Section("Personal bests") {
                    if weighted {
                        let heavy = all.max { $0.weight_kg < $1.weight_kg }!, top = all.max { Progress.e1rm($0) < Progress.e1rm($1) }!
                        LabeledContent("Heaviest", value: "\(heavy.weight_kg.formatted()) kg × \(heavy.reps)")
                        LabeledContent("Best est. 1RM", value: "\(Int(Progress.e1rm(top).rounded())) kg")
                        LabeledContent("Best workout volume", value: "\(Int(days.map(\.volume).max() ?? 0).formatted()) kg")
                    }
                    LabeledContent("Most reps", value: "\(all.map(\.reps).max() ?? 0)")
                }
                Section("Recent workouts") {
                    ForEach(days.suffix(8).reversed()) { d in
                        LabeledContent(d.day.formatted(.dateTime.day().month(.abbreviated)),
                                       value: d.best.weight_kg > 0 ? "\(d.best.weight_kg.formatted()) kg × \(d.best.reps)" : "\(d.best.reps) reps")
                    }
                }
            }
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
    }
}
