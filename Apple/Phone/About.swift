import SwiftUI

/// Privacy policy, support and the licences of what RepWave includes.
struct AboutScreen: View {
    private let llama = Bundle.main.url(forResource: "llama-LICENSE", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "") (\(i?["CFBundleVersion"] as? String ?? ""))"
    }
    var body: some View {
        List {
            Section {
                Link("Privacy policy", destination: URL(string: "https://ashishpapanai.github.io/RepWAVE/privacy.html")!)
                Link("Help and feedback", destination: URL(string: "https://github.com/ashishpapanai/RepWAVE/issues")!)
                LabeledContent("Version", value: version)
            } footer: { Text("RepWave is a training log, not a medical device. Rep counts, recovery and suggested weights are estimates. Talk to a doctor before starting a new training programme.") }
            Section("Exercises and photos") { Text("Free Exercise DB, public domain.") }
            Section("AI models (optional downloads)") { Text("Qwen by Alibaba Cloud, Apache License 2.0.") }
            Section("llama.cpp") { Text(llama).font(.caption) }
        }
        .navigationTitle("Privacy and licences").navigationBarTitleDisplayMode(.inline)
    }
}
