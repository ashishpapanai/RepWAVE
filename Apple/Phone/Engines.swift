import Foundation
import CryptoKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The model that builds sessions and suggests swaps.
enum Engine: String, CaseIterable, Identifiable {
    case apple, standard, large, xl, claude, gpt
    var id: String { rawValue }
    var label: String {
        switch self {
        case .apple: "Apple Intelligence · on device"
        case .standard: "Qwen Standard · 0.5B · 491 MB"
        case .large: "Qwen Large · 1.5B · 1.1 GB"
        case .xl: "Qwen XL · 4B · 2.5 GB"
        case .claude: "Claude · your API key"
        case .gpt: "GPT · your API key"
        }
    }
    var tier: QwenTier? { [.standard: QwenTier.standard, .large: .large, .xl: .xl][self] }
    var provider: Provider? { self == .claude ? .claude : self == .gpt ? .gpt : nil }
    /// Engines this iPhone can run.
    static var usable: [Engine] { allCases.filter { $0 != .apple || AppleAI.available }.filter { $0.tier?.fits ?? true } }
    static var best: Engine { AppleAI.available ? .apple : QwenTier.xl.fits ? .xl : .large }
}

struct QwenTier: Hashable {
    let name: String, url: String, digest: String, bytes: Int64, ctx: Int32, pool: Int, minRAM: UInt64, qwen3: Bool
    var file: URL { name == "qwen-0.5b-q4.gguf" ? Qwen.file : URL.applicationSupportDirectory.appendingPathComponent(name) }
    var installed: Bool { FileManager.default.fileExists(atPath: file.path) }
    /// Physical memory check: the 4B model needs a 6 GB iPhone (iPhone 15 and later).
    var fits: Bool { ProcessInfo.processInfo.physicalMemory >= minRAM }

    // Pinned commits of the official Qwen GGUF releases (Apache 2.0), verified by SHA-256 after download.
    static let standard = QwenTier(name: "qwen-0.5b-q4.gguf",
        url: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67/qwen2.5-0.5b-instruct-q4_k_m.gguf",
        digest: "74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db", bytes: 491_400_032, ctx: 1536, pool: 18, minRAM: 0, qwen3: false)
    static let large = QwenTier(name: "qwen2.5-1.5b-q4.gguf",
        url: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/91cad51170dc346986eccefdc2dd33a9da36ead9/qwen2.5-1.5b-instruct-q4_k_m.gguf",
        digest: "6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e", bytes: 1_117_320_736, ctx: 2048, pool: 32, minRAM: 3_500_000_000, qwen3: false)
    static let xl = QwenTier(name: "qwen3-4b-q4.gguf",
        url: "https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/bc640142c66e1fdd12af0bd68f40445458f3869b/Qwen3-4B-Q4_K_M.gguf",
        digest: "7485fe6f11af29433bc51cab58009521f205840f5b4ae3a32fa7f92e8534fdf5", bytes: 2_497_280_256, ctx: 2048, pool: 40, minRAM: 5_500_000_000, qwen3: true)

    func prompt(_ system: String, _ user: String) -> String {
        let clean = { (s: String) in s.replacingOccurrences(of: "<|", with: "< |") }
        // Qwen3 thinks by default; an empty think block asks for the answer directly.
        return "<|im_start|>system\n\(clean(system))<|im_end|>\n<|im_start|>user\n\(clean(user))<|im_end|>\n<|im_start|>assistant\n" + (qwen3 ? "<think>\n\n</think>\n\n" : "")
    }

    func complete(_ system: String, _ user: String, grammar: String, maxTokens: Int) async throws -> String {
        guard installed else { throw Problem("Download the model first.") }
        let p = prompt(system, user), path = file.path, ctx = ctx
        return try await Task.detached(priority: .userInitiated) {
            var out = [CChar](repeating: 0, count: 8192)
            let code = repwave_complete(path, p, grammar, Int32(maxTokens), ctx, &out, 8192)
            if code == 1 { throw Problem("The model couldn't load. Free some memory (close other apps) or pick a smaller model.") }
            guard code == 0 else { throw Problem("The model failed (\(code)). Try again or pick another model.") }
            return String(cString: out)
        }.value
    }

    func remove() throws {
        repwave_unload()
        try FileManager.default.removeItem(at: file)
    }
}

/// Large downloads with progress, hashed after completion.
final class ModelDownload: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var progress: Double? = nil
    @Published var error = ""
    private var tier: QwenTier?
    private var done: ((Result<Void, Error>) -> Void)?

    func start(_ tier: QwenTier, then: @escaping () -> Void) {
        guard progress == nil else { return }
        self.tier = tier; error = ""; progress = 0
        done = { [weak self] result in
            DispatchQueue.main.async {
                self?.progress = nil
                if case .failure(let e) = result { self?.error = e.localizedDescription } else { then() }
            }
        }
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        session.downloadTask(with: URL(string: tier.url)!).resume()
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite t: Int64) {
        let total = t > 0 ? t : tier?.bytes ?? 1
        DispatchQueue.main.async { self.progress = Double(w) / Double(total) }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        defer { s.finishTasksAndInvalidate() }
        do {
            guard let tier, (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Model download failed.") }
            let handle = try FileHandle(forReadingFrom: location)
            defer { try? handle.close() }
            var hash = SHA256()
            while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hash.update(data: chunk) }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == tier.digest else { throw Problem("Model verification failed. Please retry.") }
            try FileManager.default.createDirectory(at: tier.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: tier.file)
            try FileManager.default.moveItem(at: location, to: tier.file)
            var url = tier.file, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            done?(.success(()))
        } catch { done?(.failure(error)) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { done?(.failure(error)); s.finishTasksAndInvalidate() }
    }
}

/// Apple's on-device Foundation Models (Apple Intelligence, iOS 26+, iPhone 15 Pro and later).
enum AppleAI {
    static var available: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    static func plan(_ system: String, _ user: String) async throws -> [Planner.RawItem] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession(instructions: system)
            let answer = try await session.respond(to: user, generating: ApplePlan.self).content
            return answer.items.map { Planner.RawItem(n: $0.n, sets: $0.sets, reps: $0.reps) }
        }
        #endif
        throw Problem("Apple Intelligence isn't available on this iPhone.")
    }

    static func swap(_ system: String, _ user: String) async throws -> [Int] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession(instructions: system)
            return try await session.respond(to: user, generating: AppleSwap.self).content.picks
        }
        #endif
        throw Problem("Apple Intelligence isn't available on this iPhone.")
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable struct ApplePlan {
    @Guide(description: "The workout, in order", .count(2...7)) let items: [AppleItem]
}
@available(iOS 26.0, *)
@Generable struct AppleItem {
    @Guide(description: "Number of the exercise in the list") let n: Int
    @Guide(description: "Sets", .range(2...4)) let sets: Int
    @Guide(description: "Reps per set", .range(5...20)) let reps: Int
}
@available(iOS 26.0, *)
@Generable struct AppleSwap {
    @Guide(description: "Numbers of the three best replacements, best first", .count(3)) let picks: [Int]
}
#endif

/// Frontier models with the person's own key (stored in the Keychain by Vault).
enum Cloud {
    static func planSchema(_ n: Int) -> [String: Any] {
        ["type": "object", "additionalProperties": false, "required": ["items"],
         "properties": ["items": ["type": "array", "items": ["type": "object", "additionalProperties": false, "required": ["n", "sets", "reps"],
            "properties": ["n": ["type": "integer", "enum": Array(1...n)], "sets": ["type": "integer", "enum": Planner.sets],
                           "reps": ["type": "integer", "enum": Planner.reps]]]]]]
    }
    static func swapSchema(_ n: Int) -> [String: Any] {
        ["type": "object", "additionalProperties": false, "required": ["picks"],
         "properties": ["picks": ["type": "array", "items": ["type": "integer", "enum": Array(1...n)]]]]
    }

    /// Returns the JSON text the provider produced.
    static func ask(_ provider: Provider, model: String, system: String, user: String, schema: [String: Any]) async throws -> String {
        let key = try Vault.read(provider)
        guard !key.isEmpty else { throw Problem("Save an API key for \(provider.rawValue) first.") }
        try await AIConsent.ask(provider)
        let claude = provider == .claude
        var request = URLRequest(url: URL(string: claude ? "https://api.anthropic.com/v1/messages" : "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": model.trimmingCharacters(in: .whitespacesAndNewlines)]
        if claude {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            body["system"] = system
            body["messages"] = [["role": "user", "content": user]]
            body["max_tokens"] = 4000
            body["output_config"] = ["effort": "low", "format": ["type": "json_schema", "schema": schema]]
        } else {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            body["messages"] = [["role": "system", "content": system], ["role": "user", "content": user]]
            body["response_format"] = ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": schema]]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw Problem(status == 401 ? "The API key was rejected." : "Provider error \(status). Check the key, model ID, billing and rate limits.")
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if claude {
            if json?["stop_reason"] as? String == "refusal" { throw Problem("Claude declined this request.") }
            return (json?["content"] as? [[String: Any]])?.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined() ?? ""
        }
        return ((json?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String ?? ""
    }
}
