import UIKit

/// Asks once per provider before anything is sent to Anthropic or OpenAI. Every cloud request goes through
/// here, so none can skip it. Removing the saved key withdraws the permission.
@MainActor
enum AIConsent {
    private nonisolated static func key(_ p: Provider) -> String { "aiConsent." + p.rawValue }
    private nonisolated static func company(_ p: Provider) -> String { p == .claude ? "Anthropic" : "OpenAI" }

    nonisolated static func withdraw(_ p: Provider) { UserDefaults.standard.removeObject(forKey: key(p)) }

    static func ask(_ p: Provider) async throws {
        if UserDefaults.standard.bool(forKey: key(p)) { return }
        let name = company(p)
        guard await confirm("Send your request to \(name)?",
            "RepWave will send \(name) what you type in the request, plus the session length and a list of exercises, to get a suggestion. It uses your own API key, and \(name)'s privacy policy applies.\n\nWorkout history, Apple Health data and motion recordings are not sent. Leave out health details you don't want to share.\n\nTo withdraw this later, remove the saved key.")
        else { throw Problem("Nothing was sent to \(name).") }
        UserDefaults.standard.set(true, forKey: key(p))
    }

    private static func confirm(_ title: String, _ message: String) async -> Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return false }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        guard !(top is UIAlertController) else { return false }
        return await withCheckedContinuation { answer in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Don't send", style: .cancel) { _ in answer.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "Allow", style: .default) { _ in answer.resume(returning: true) })
            top.present(alert, animated: true)
        }
    }
}
