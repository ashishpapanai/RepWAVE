import Foundation
import Combine
import WatchConnectivity

struct Exercise: Codable, Identifiable {
    var id = UUID()
    var name: String
    var cue: String
    static let defaults = ["Biceps curl","Bench press","Lateral raise","Shoulder press","Goblet squat","Dumbbell row"]
        .map { Exercise(name: $0, cue: "") }
}

struct Entry: Codable, Identifiable {
    var id = UUID()
    let timestamp: Date
    let exercise: String
    let reps: Int
    let weight_kg: Double
    let rpe: Double
    /// Heart rate during the set from the watch (beats per minute); nil when not measured.
    var hr_avg: Double? = nil
    var hr_max: Double? = nil

    var csv: String {
        var label = exercise.replacingOccurrences(of: "\"", with: "\"\"")
        if let first = label.first, "=+-@".contains(first) { label = "'" + label }
        return "\(timestamp.ISO8601Format()),\"\(label)\",\(reps),\(weight_kg),\(rpe)"
    }
}

final class Library: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var exercises = Exercise.defaults
    @Published private(set) var entries: [Entry] = []
    @Published var status = "Connecting…"
    private let folder = URL.documentsDirectory
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    override init() {
        super.init()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        do {
            let url = folder.appendingPathComponent("exercises.json")
            if FileManager.default.fileExists(atPath: url.path) {
                exercises = try decoder.decode([Exercise].self, from: Data(contentsOf: url))
            }
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                where file.lastPathComponent.hasPrefix("set-") && file.pathExtension == "json" {
                entries.append(try decoder.decode(Entry.self, from: Data(contentsOf: file)))
            }
            entries.sort { $0.timestamp > $1.timestamp }
        } catch { status = error.localizedDescription; return }
        guard WCSession.isSupported() else { status = "Pairing unavailable"; return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func replace(_ list: [Exercise]) throws {
        try encoder.encode(list).write(to: folder.appendingPathComponent("exercises.json"), options: .atomic)
        exercises = list
    }

    func store(_ entry: Entry) throws {
        guard !entries.contains(where: { $0.id == entry.id }) else { return }
        let url = folder.appendingPathComponent("set-\(entry.id).json")
        try encoder.encode(entry).write(to: url, options: .atomic)
        entries.append(entry)
        entries.sort { $0.timestamp > $1.timestamp }
        #if os(watchOS)
        send(entry)
        #endif
    }

    #if os(iOS)
    func add(_ exercise: Exercise) throws {
        try replace(exercises + [exercise])
        sync()
    }

    func sync() {
        do {
            let session = WCSession.default
            guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
                status = "Stored on phone. Install the watch app and retry sync."
                return
            }
            try session.updateApplicationContext(["library": encoder.encode(exercises)])
            status = "Library queued for watch"
        } catch { status = error.localizedDescription }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let raw = file.metadata?["id"] as? String, let id = UUID(uuidString: raw) else { return }
        let target = folder.appendingPathComponent("motion-\(id).csv")
        do {
            if !FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.moveItem(at: file.fileURL, to: target)
            }
            DispatchQueue.main.async { self.status = "Motion file received" }
        } catch { DispatchQueue.main.async { self.status = error.localizedDescription } }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo["entry"] as? Data else { return }
        DispatchQueue.main.async {
            do {
                try self.store(self.decoder.decode(Entry.self, from: data))
                self.status = "Log updated"
            } catch { self.status = error.localizedDescription }
        }
    }
    #else
    func send(_ entry: Entry) {
        guard WCSession.default.activationState == .activated else {
            status = "Saved here. Retry from History."
            return
        }
        do {
            WCSession.default.transferUserInfo(["entry": try encoder.encode(entry)])
            let url = folder.appendingPathComponent("motion-\(entry.id).csv")
            if FileManager.default.fileExists(atPath: url.path) {
                WCSession.default.transferFile(url, metadata: ["id": entry.id.uuidString])
            }
            status = "Set queued for phone"
        } catch { status = error.localizedDescription }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context["library"] as? Data else { return }
        DispatchQueue.main.async {
            do {
                try self.replace(self.decoder.decode([Exercise].self, from: data))
                self.status = "Library updated"
            } catch { self.status = error.localizedDescription }
        }
    }

    func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        if let error { DispatchQueue.main.async { self.status = error.localizedDescription } }
    }
    #endif

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            guard state == .activated else {
                self.status = error?.localizedDescription ?? "Sync unavailable"
                return
            }
            #if os(iOS)
            self.sync()
            #else
            self.status = "Sync ready"
            self.session(session, didReceiveApplicationContext: session.receivedApplicationContext)
            #endif
        }
    }
}
