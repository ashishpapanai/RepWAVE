import SwiftUI

struct Lift: Decodable, Identifiable {
    let id, name, equipment, level, profile, motion, mistake, source, cue, progression: String
    let instructions, alternatives, primaryMuscles, secondaryMuscles: [String]
    let threshold, cooldown: Double
    static let all: [Lift] = {
        guard let url = Bundle.main.url(forResource: "Exercises", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Lift].self, from: data)) ?? []
    }()
    static func lookup(_ name: String) -> Lift? {
        all.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }
}

struct CatalogScreen: View {
    @State private var search = ""
    var body: some View {
        List {
            if Lift.all.isEmpty { Text("Exercises.json unavailable") }
            ForEach(Lift.all.filter { item in
                search.isEmpty || ([item.name,item.equipment] + item.primaryMuscles).joined(separator:" ").localizedCaseInsensitiveContains(search)
            }) { lift in
                NavigationLink(lift.name) {
                    LiftDetail(lift: lift)
                }
            }
        }.searchable(text: $search).navigationTitle("Catalog")
    }
}

struct LiftDetail: View {
    let lift: Lift
    @EnvironmentObject private var library: Library
    @State private var error = ""
    var body: some View {
        List {
            Text(lift.name).bold()
            Text(lift.equipment + " · " + lift.level)
            Text(lift.primaryMuscles.joined(separator: ", "))
            if !lift.secondaryMuscles.isEmpty { Text("Also works " + lift.secondaryMuscles.joined(separator: ", ")) }
            Text(lift.motion)
            #if os(watchOS)
            NavigationLink("Prepare set") { SetScreen(exercise: Exercise(name: lift.name, cue: lift.cue)) }
            #else
            Button("Add to watch shortcuts") {
                do { try library.add(Exercise(name: lift.name, cue: lift.cue)) }
                catch { self.error = error.localizedDescription }
            }.disabled(library.exercises.contains { $0.name == lift.name })
            Text(error)
            #endif
            Section("Instructions") {
                ForEach(lift.instructions.indices, id: \.self) { i in Text(lift.instructions[i]) }
                Text("Avoid " + lift.mistake.lowercased())
            }
            Section("Related movements") {
                ForEach(lift.alternatives, id: \.self) { name in Text(name) }
                if !lift.progression.isEmpty { Text("Higher difficulty · " + lift.progression) }
            }
            #if os(iOS)
            if let url = URL(string: lift.source), url.scheme == "https" { Link("Free Exercise DB", destination: url) }
            #endif
        }
    }
}
