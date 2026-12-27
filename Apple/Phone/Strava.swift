import Foundation
import AuthenticationServices
import Security

/// Upload workouts to Strava, like the web app: you make a free Strava API app once (Client ID and
/// Secret, Authorization Callback Domain "localhost"), then connect. Keys and tokens stay in this
/// iPhone's Keychain; RepWave has no server. Each day's workout is created as a Weight Training
/// activity with the exercises and the muscle chart in its description.
@MainActor final class Strava: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = Strava()
    @Published private(set) var athlete: String?
    @Published private(set) var connected = false
    @Published private(set) var uploaded: [String: Int] = UserDefaults.standard.dictionary(forKey: "stravaUploaded") as? [String: Int] ?? [:]
    @Published var error = ""

    private let api = URL(string: "https://www.strava.com/api/v3")!
    private var session: ASWebAuthenticationSession?

    override init() {
        super.init()
        connected = Keychain.get("refresh") != nil
        athlete = UserDefaults.standard.string(forKey: "stravaAthlete")
    }

    var clientId: String { Keychain.get("clientId") ?? "" }

    func connect(clientId: String, secret: String) async {
        error = ""
        let id = clientId.trimmingCharacters(in: .whitespaces), sec = secret.trimmingCharacters(in: .whitespaces)
        guard id.allSatisfy(\.isNumber), !id.isEmpty else { error = "Client ID is the number on your Strava API page"; return }
        guard sec.count == 40 else { error = "Client Secret is the 40-character code on your Strava API page"; return }
        Keychain.set("clientId", id); Keychain.set("secret", sec)
        var c = URLComponents(string: "https://www.strava.com/oauth/mobile/authorize")!
        c.queryItems = [.init(name: "client_id", value: id), .init(name: "redirect_uri", value: "repwave://localhost/strava"),
                        .init(name: "response_type", value: "code"), .init(name: "approval_prompt", value: "auto"),
                        .init(name: "scope", value: "activity:write")]
        do {
            let callback: URL = try await withCheckedThrowingContinuation { cont in
                let s = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: "repwave") { url, err in
                    if let url { cont.resume(returning: url) } else { cont.resume(throwing: err ?? URLError(.cancelled)) }
                }
                s.presentationContextProvider = self
                session = s
                s.start()
            }
            let q = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard let code = q.first(where: { $0.name == "code" })?.value else { error = "Strava access was not granted"; return }
            guard (q.first(where: { $0.name == "scope" })?.value ?? "").contains("activity:write") else {
                error = "Tick “Upload your activities” on Strava so RepWave can upload"; return
            }
            try await exchange(["grant_type": "authorization_code", "code": code])
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
        } catch { self.error = error.localizedDescription }
    }

    func disconnect() {
        if let token = Keychain.get("access") {
            var r = URLRequest(url: URL(string: "https://www.strava.com/oauth/deauthorize")!); r.httpMethod = "POST"
            r.httpBody = "access_token=\(token)".data(using: .utf8)
            URLSession.shared.dataTask(with: r).resume()
        }
        ["access", "refresh", "expires", "secret", "clientId"].forEach(Keychain.delete)
        UserDefaults.standard.removeObject(forKey: "stravaAthlete")
        connected = false; athlete = nil
    }

    func upload(_ w: WorkoutSession) async -> Int? {
        error = ""
        let key = w.day.formatted(.iso8601.year().month().day())
        if let id = uploaded[key] { return id }
        do {
            let token = try await accessToken()
            var r = URLRequest(url: api.appendingPathComponent("activities")); r.httpMethod = "POST"
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let lines = w.summary.split(separator: "\n", omittingEmptySubsequences: false)
            let local = ISO8601DateFormatter(); local.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
            local.timeZone = .current
            r.httpBody = form(["name": "Strength workout", "sport_type": "WeightTraining", "start_date_local": local.string(from: w.start),
                               "elapsed_time": String(w.minutes * 60), "description": lines.dropFirst().joined(separator: "\n"), "trainer": "1"])
            let (data, res) = try await URLSession.shared.data(for: r)
            guard (res as? HTTPURLResponse)?.statusCode == 201,
                  let id = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["id"] as? Int else {
                throw NSError(domain: "Strava", code: 0, userInfo: [NSLocalizedDescriptionKey: "Strava refused the upload (\((res as? HTTPURLResponse)?.statusCode ?? 0)). Connect again if this keeps happening."])
            }
            uploaded[key] = id
            UserDefaults.standard.set(uploaded, forKey: "stravaUploaded")
            return id
        } catch { self.error = error.localizedDescription; return nil }
    }

    private func accessToken() async throws -> String {
        if let t = Keychain.get("access"), let exp = Double(Keychain.get("expires") ?? ""), exp - Date().timeIntervalSince1970 > 60 { return t }
        guard let refresh = Keychain.get("refresh") else { throw URLError(.userAuthenticationRequired) }
        try await exchange(["grant_type": "refresh_token", "refresh_token": refresh])
        return Keychain.get("access") ?? ""
    }

    private func exchange(_ grant: [String: String]) async throws {
        var r = URLRequest(url: URL(string: "https://www.strava.com/oauth/token")!); r.httpMethod = "POST"
        r.httpBody = form(grant.merging(["client_id": clientId, "client_secret": Keychain.get("secret") ?? ""]) { a, _ in a })
        let (data, res) = try await URLSession.shared.data(for: r)
        guard (res as? HTTPURLResponse)?.statusCode == 200, let j = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = j["access_token"] as? String, let refresh = j["refresh_token"] as? String else {
            throw NSError(domain: "Strava", code: 0, userInfo: [NSLocalizedDescriptionKey: "Strava didn't accept these keys. Check the Client ID, Secret and that the callback domain is localhost."])
        }
        Keychain.set("access", access); Keychain.set("refresh", refresh)
        Keychain.set("expires", String(j["expires_at"] as? Int ?? 0))
        if let a = j["athlete"] as? [String: Any] {
            athlete = [a["firstname"], a["lastname"]].compactMap { $0 as? String }.joined(separator: " ")
            UserDefaults.standard.set(athlete, forKey: "stravaAthlete")
        }
        connected = true
    }

    private func form(_ f: [String: String]) -> Data {
        var allowed = CharacterSet.urlQueryAllowed; allowed.remove(charactersIn: "&+=")
        return f.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").data(using: .utf8)!
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "RepWave.Strava", kSecAttrAccount as String: key]
    }
    static func get(_ key: String) -> String? {
        var q = query(key); q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ key: String, _ value: String) {
        delete(key)
        var q = query(key); q[kSecValueData as String] = Data(value.utf8); q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
    static func delete(_ key: String) { SecItemDelete(query(key) as CFDictionary) }
}
