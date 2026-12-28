import Foundation
import Security
import CryptoKit

enum Provider: String, CaseIterable {
    case qwen = "Qwen · offline"
    case claude = "Claude"
    case gpt = "GPT"
}

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Vault {
    private static func query(_ provider: Provider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Bundle.main.bundleIdentifier! + ".provider",
         kSecAttrAccount as String: provider.rawValue]
    }

    static func read(_ provider: Provider) throws -> String {
        var request = query(provider)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let bytes = item as? Data,
              let value = String(data: bytes, encoding: .utf8) else { throw Problem("Unlock the phone to access Keychain.") }
        return value
    }

    static func save(_ value: String, for provider: Provider) throws {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw Problem("Enter a valid API key.")
        }
        let request = query(provider)
        let fields: [String: Any] = [kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(request as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(request.merging(fields) { _, value in value } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem("Keychain could not save the key.") }
    }

    static func remove(_ provider: Provider) throws {
        AIConsent.withdraw(provider)
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem("Could not remove the key.") }
    }
}

struct Draft: Decodable {
    let name: String
    let cue: String

    static func parse(_ text: String) throws -> Draft {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let result = try? JSONDecoder().decode(Draft.self, from: Data(text[start...end].utf8)),
              (1...60).contains(result.name.count), (1...240).contains(result.cue.count),
              !result.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !result.cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Problem("Incomplete draft. Try a shorter, more specific request.")
        }
        return result
    }
}

enum Qwen {
    static let file = URL.applicationSupportDirectory.appendingPathComponent("qwen-0.5b-q4.gguf")
    static let digest = "74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db"
    static var installed: Bool { FileManager.default.fileExists(atPath: file.path) }

    static func install() async throws {
        let url = URL(string: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67/qwen2.5-0.5b-instruct-q4_k_m.gguf")!
        let (temp, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Model download failed.") }
        let handle = try FileHandle(forReadingFrom: temp)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1048576), !chunk.isEmpty {
            hash.update(data: chunk)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == digest else {
            throw Problem("Model verification failed. Please retry.")
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var location = temp
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try location.setResourceValues(values)
        try FileManager.default.moveItem(at: temp, to: file)
    }

    static func generate(_ prompt: String) async throws -> Draft {
        try await Task.detached(priority: .userInitiated) {
            let safe = prompt.replacingOccurrences(of: "<|", with: "< |")
            var output = [CChar](repeating: 0, count: 4096)
            let code = repwave_generate(installed ? file.path : "", safe, &output, 4096)
            if code == 11 { throw Problem("Several matches. Add details or download Qwen to choose among them.") }
            if code == 10 { throw Problem("No clear catalog match. Try a movement, muscle and equipment, or enter it manually.") }
            guard code == 0 else { throw Problem("Qwen failed (\(code)). Try a shorter prompt or reinstall the model.") }
            return try Draft.parse(String(cString: output))
        }.value
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Assistant {
    static let instructions = "Choose one real strength exercise matching the user's equipment. Return only JSON with name (exercise title) and cue (one brief coaching reminder, e.g. Keep your spine neutral. Use at most 10 words. Avoid step-by-step directions). No medical advice or weight prescriptions."

    static func draft(_ provider: Provider, prompt: String, model: String) async throws -> Draft {
        if provider == .qwen { return try await Qwen.generate(prompt) }
        let key = try Vault.read(provider)
        guard !key.isEmpty else { throw Problem("Save an API key first.") }
        try await AIConsent.ask(provider)
        let claude = provider == .claude
        let endpoint = claude ? "https://api.anthropic.com/v1/messages" : "https://api.openai.com/v1/chat/completions"
        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let user = ["role": "user", "content": prompt]
        var body: [String: Any] = ["model": model.trimmingCharacters(in: .whitespacesAndNewlines)]
        if claude {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            body["system"] = instructions
            body["messages"] = [user]
            body["max_tokens"] = 350
        } else {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            body["messages"] = [["role": "system", "content": instructions], user]
            body["response_format"] = ["type": "json_object"]
            body["max_completion_tokens"] = 512
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let client = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { client.finishTasksAndInvalidate() }
        let (data, response) = try await client.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw Problem("Provider error \(status). Check the API key, model ID, billing and rate limits.")
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let blocks = json?[claude ? "content" : "choices"] as? [[String: Any]]
        let message = blocks?.first?["message"] as? [String: Any]
        let text = claude ? blocks?.compactMap { $0["text"] as? String }.joined() : message?["content"] as? String
        return try Draft.parse(text ?? "")
    }
}
