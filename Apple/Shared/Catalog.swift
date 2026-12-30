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
    /// Exact name, else the shortest catalog name containing every word ("Biceps curl" → "Dumbbell Bicep Curl").
    static func find(_ name: String) -> Lift? {
        if let exact = lookup(name) { return exact }
        let words = name.lowercased().split(separator: " ").map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : String($0) }
        guard !words.isEmpty else { return nil }
        return all.filter { l in let n = l.name.lowercased(); return words.allSatisfy { n.contains($0) } }
            .min { $0.name.count < $1.name.count }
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
                NavigationLink {
                    LiftDetail(lift: lift)
                } label: {
                    #if os(iOS)
                    HStack(spacing: 12) {
                        if let url = Bundle.main.url(forResource: "0", withExtension: "webp", subdirectory: "img/\(lift.id)"), let img = UIImage(contentsOfFile: url.path) {
                            Image(uiImage: img).resizable().scaledToFill().frame(width: 54, height: 40).clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        VStack(alignment: .leading) {
                            Text(lift.name)
                            Text(lift.primaryMuscles.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    #else
                    Text(lift.name)
                    #endif
                }
            }
        }.searchable(text: $search).navigationTitle("Catalog")
    }
}

/// Start and end photos (Free Exercise DB, public domain) cross-fading like a GIF. Tap to pause.
/// Bundled for offline use as img/<id>/0.webp on iPhone. The watch shows no demos.
struct LiftDemo: View {
    let id: String
    var showLabel = true
    /// Set when these are photos of a close match, so the caption can say so.
    var similarTo: String?
    var loops = true
    @State private var end = false
    @State private var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private func image(_ n: Int) -> UIImage? {
        let url = Bundle.main.url(forResource: "\(n)", withExtension: "webp", subdirectory: "img/\(id)")
        return url.flatMap { UIImage(contentsOfFile: $0.path) }
    }
    var body: some View {
        if let a = image(0), let b = image(1) {
            ZStack(alignment: .bottomLeading) {
                Image(uiImage: a).resizable().scaledToFill()
                Image(uiImage: b).resizable().scaledToFill().opacity(end ? 1 : 0)
                if showLabel {
                    tag(end ? "End" : "Start")
                    if let similarTo { tag("Similar move: " + similarTo).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
                }
            }
            .aspectRatio(3 / 2, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
            .onTapGesture { if reduceMotion { end.toggle() } else { paused.toggle() } }   // with Reduce Motion, a tap switches position
            .task(id: paused) {
                while loops && !reduceMotion && !paused && !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.3))
                    if !paused { withAnimation(.easeInOut(duration: 0.35)) { end.toggle() } }
                }
            }
            .accessibilityLabel("Demo: start and end positions")
        }
    }
    private func tag(_ text: String) -> some View {
        Text(text).font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 2)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5)).foregroundStyle(.white).padding(8)
    }
}

#if os(iOS)
extension Lift {
    /// A few exercises have no photos of their own; these show a close match, and the caption says so.
    private static let similar = ["Standing band curl": "Standing Biceps Cable Curl", "Kettlebell Overhead Triceps Extension": "Standing Dumbbell Triceps Extension"]
    /// Photos to show for this exercise, and the name of the match when they aren't its own.
    var photos: (id: String, similarTo: String?)? {
        if Bundle.main.url(forResource: "1", withExtension: "webp", subdirectory: "img/\(id)") != nil { return (id, nil) }
        return Self.similar[name].flatMap { Self.lookup($0) }.map { ($0.id, $0.name) }
    }
}

/// Small demo for exercise lists. Tap for the full one with the steps.
struct LiftThumb: View {
    let lift: Lift
    var loops = true
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            Group {
                if let p = lift.photos { LiftDemo(id: p.id, showLabel: false, loops: loops).allowsHitTesting(false) }
                else { Image(systemName: "list.number").frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary) }
            }
            .frame(width: 60, height: 40).clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.borderless).accessibilityLabel("Show how to do \(lift.name)")
        .sheet(isPresented: $open) { LiftHowTo(lift: lift).presentationDetents([.medium, .large]) }
    }
}

struct LiftHowTo: View {
    let lift: Lift
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if let p = lift.photos { LiftDemo(id: p.id, similarTo: p.similarTo).listRowInsets(EdgeInsets()) }
                Section("How to do it") { LiftSteps(lift: lift) }
            }
            .navigationTitle(lift.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct LiftSteps: View {
    let lift: Lift
    var body: some View {
        ForEach(lift.instructions.indices, id: \.self) { i in Text("\(i + 1). " + lift.instructions[i]).font(.subheadline) }
        Text("Watch for: " + lift.mistake).font(.subheadline).foregroundStyle(.secondary)
    }
}
#endif

struct LiftDetail: View {
    let lift: Lift
    @EnvironmentObject private var library: Library
    @State private var error = ""
    var body: some View {
        List {
            #if os(iOS)
            if let p = lift.photos { LiftDemo(id: p.id, similarTo: p.similarTo).listRowInsets(EdgeInsets()) }
            #endif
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
            NavigationLink("Train now (watch, phone or manual)") { TrainScreen(exercise: Exercise(name: lift.name, cue: lift.cue)) }
            Button("Start on Apple Watch") { library.startOnWatch(Exercise(name: lift.name, cue: lift.cue)) }
            Text(error)
            #endif
            #if os(iOS)
            Section("Instructions") {
                ForEach(lift.instructions.indices, id: \.self) { i in Text(lift.instructions[i]) }
                Text("Avoid " + lift.mistake.lowercased())
            }
            Section("Related movements") {
                ForEach(lift.alternatives, id: \.self) { name in Text(name) }
                if !lift.progression.isEmpty { Text("Higher difficulty · " + lift.progression) }
            }
            #endif
            #if os(iOS)
            if let url = URL(string: lift.source), url.scheme == "https" { Link("Free Exercise DB", destination: url) }
            #endif
        }
    }
}
