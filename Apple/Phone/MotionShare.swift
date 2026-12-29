import SwiftUI
import UniformTypeIdentifiers
import CoreTransferable

/// Written only when the person picks where to send it.
struct SharedMotion: Transferable {
    let entry: Entry
    let source: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { m in
            let csv = try String(contentsOf: m.source, encoding: .utf8)
            guard let text = MotionFile.text(csv: csv, exercise: m.entry.exercise, reps: m.entry.reps, recorder: m.entry.recorder ?? "Apple Watch") else { throw CocoaError(.fileReadCorruptFile) }
            // A folder of its own, so two sets with the same exercise and count don't overwrite each other.
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("motion-\(m.entry.id)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(MotionFile.name(exercise: m.entry.exercise, reps: m.entry.reps))
            try text.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}

/// Lets a tester send the motion of chosen sets, one at a time.
struct MotionShareScreen: View {
    let sets: [Entry]
    @EnvironmentObject private var library: Library

    var body: some View {
        List {
            Section {
                ForEach(sets) { s in
                    if let url = library.motionFile(s) {
                        ShareLink(item: SharedMotion(entry: s, source: url), preview: SharePreview("\(s.exercise), \(s.reps) reps")) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(s.exercise)
                                    Text("\(s.reps) reps · \(s.timestamp.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                    }
                }
            } header: { Text("Choose a set to share") } footer: {
                Text("Only share a set if the count shown is what you really did. A wrong count makes the test wrong.")
            }
            Section("What's in the file") {
                Label("Motion, exercise name, rep count, and whether a watch or iPhone recorded it", systemImage: "checkmark.circle")
                Label("No heart rate, weight, effort or date", systemImage: "xmark.circle")
                Text("Nothing is sent until you choose where. If you post the file publicly, anyone can download it.").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Share motion")
    }
}
