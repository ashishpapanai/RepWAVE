#if APPSTORE
import SwiftUI

/// The App Store build doesn't operate anyone's website: it hands over the file, text and picture.
struct ExportSheet: View {
    let w: WorkoutSession
    let image: UIImage?
    @State private var calories: WorkoutCalories?
    @State private var file: URL?
    @State private var copied = ""
    @State private var sharing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let file {
                        ShareLink(item: file) { Label("Share workout file (.fit)", systemImage: "square.and.arrow.up") }
                    } else { ProgressView() }
                } footer: { Text("Has every exercise, set, rep and weight. Send it to an app that reads .fit files, or save it to Files to upload on a website.") }
                Section {
                    copy("Copy title", w.stravaTitle)
                    copy("Copy description", w.stravaText(calories: calories))
                    if image != nil { Button { sharing = true } label: { Label("Share picture", systemImage: "photo") } }
                } header: { Text("Title, description and picture") } footer: { Text(w.stravaTitle) }
                Section {
                    Link(destination: URL(string: "https://www.strava.com/upload/select")!) { Label("Open Strava's upload page", systemImage: "safari") }
                } header: { Text("Strava") } footer: {
                    Text("Save the file to Files first, then choose it on Strava's page. If the page doesn't offer an upload, ask Safari for the desktop website.")
                }
            }
            .navigationTitle("Export workout").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheet(isPresented: $sharing) { if let image { ActivitySheet(items: [image]).presentationDetents([.medium, .large]) } }
        .task {
            calories = await WorkoutCalories.of(w)
            file = w.fitFile(calories: calories)
        }
    }

    private func copy(_ label: String, _ text: String) -> some View {
        Button { UIPasteboard.general.string = text; copied = label } label: {
            Label(copied == label ? "Copied" : label, systemImage: copied == label ? "checkmark" : "doc.on.doc")
        }
    }
}
#endif
