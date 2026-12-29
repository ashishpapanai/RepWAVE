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
    /// A lighter set before the working sets: kept out of volume, bests and recovery.
    var warmup: Bool? = nil
    /// "iPhone" when the strapped-on phone counted the set; nil for the watch and manual sets.
    var recorder: String? = nil

    var csv: String {
        var label = exercise.replacingOccurrences(of: "\"", with: "\"\"")
        if let first = label.first, "=+-@".contains(first) { label = "'" + label }
        return "\(timestamp.ISO8601Format()),\"\(label)\",\(reps),\(weight_kg),\(rpe)"
    }
}

/// One exercise of a session started from the phone.
struct PlanStep: Codable, Hashable {
    let exercise: String
    let cue: String
    let kg: Double
    let sets: Int
    var rest: Int? = nil
    var warmup: Int? = nil
    /// Exercises with the same group alternate set by set (a superset).
    var group: Int? = nil
}

/// Phone → watch: "start this exercise now", or a whole session (`plan`) to run through.
struct StartRequest: Codable, Hashable, Identifiable {
    var id = UUID()
    let exercise: String
    let cue: String
    let kg: Double
    var sent = Date()
    var plan: [PlanStep]? = nil
}

/// Watch → phone: the set in progress, so the phone can follow along.
struct LiveSet: Codable, Equatable {
    let exercise: String
    let reps: Int
    /// ready, recording, review, rest, done
    let phase: String
    let bpm: Double?
    var at = Date()
}

final class Library: NSObject, ObservableObject, WCSessionDelegate {
    /// On the watch: a set the phone asked to start. On the phone: the watch's live set.
    @Published var startRequest: StartRequest?
    @Published var live: LiveSet?
    @Published private(set) var exercises = Exercise.defaults
    @Published private(set) var entries: [Entry] = []
    @Published var status = "Connecting…"
    /// iPhone: a watch is paired but RepWave isn't on it yet (shows "Install on Apple Watch").
    @Published var watchAppMissing = false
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

    #if os(iOS)
    /// Adds the sets from a backup that aren't here yet. Returns how many were added.
    func restore(_ data: Data) throws -> Int {
        let file = try decoder.decode(BackupFile.self, from: data)
        var added = 0
        for e in file.entries where !entries.contains(where: { $0.id == e.id }) { try store(e); added += 1 }
        return added
    }
    #endif

    /// The set's motion recording, if it has one and it has arrived here.
    func motionFile(_ entry: Entry) -> URL? {
        let url = folder.appendingPathComponent("motion-\(entry.id).csv")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func storeMotion(_ csv: String, for entry: Entry) {
        do { try csv.write(to: folder.appendingPathComponent("motion-\(entry.id).csv"), atomically: true, encoding: .utf8) }
        catch { status = error.localizedDescription }
    }

    func delete(_ entry: Entry) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("set-\(entry.id).json"))
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("motion-\(entry.id).csv"))
        entries.removeAll { $0.id == entry.id }
        WidgetData.save(entries: entries)
    }

    func store(_ entry: Entry) throws {
        guard !entries.contains(where: { $0.id == entry.id }) else { return }
        let url = folder.appendingPathComponent("set-\(entry.id).json")
        try encoder.encode(entry).write(to: url, options: .atomic)
        entries.append(entry)
        entries.sort { $0.timestamp > $1.timestamp }
        WidgetData.save(entries: entries)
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
            watchAppMissing = session.activationState == .activated && session.isPaired && !session.isWatchAppInstalled
            guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
                status = session.isPaired ? "RepWave isn't on your Apple Watch yet." : "No Apple Watch paired."
                return
            }
            try session.updateApplicationContext(["library": encoder.encode(exercises)])
            status = "Library queued for watch"
        } catch { status = error.localizedDescription }
    }

    /// Wakes the watch app (through a HealthKit workout, the only way iOS can open it) and asks it
    /// to start this exercise. Delivered right away if the watch app is reachable, else queued.
    /// The whole planned session: the watch runs every set of every exercise, with rest in between.
    func startSessionOnWatch(_ plan: [PlanStep]) {
        guard let first = plan.first else { return }
        send(StartRequest(exercise: first.exercise, cue: first.cue, kg: first.kg, plan: plan), label: "your session")
    }

    func startOnWatch(_ exercise: Exercise, kg: Double = 0) {
        send(StartRequest(exercise: exercise.name, cue: exercise.cue, kg: kg), label: exercise.name)
    }

    private func send(_ req: StartRequest, label: String) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired else { status = "No Apple Watch paired"; return }
        guard session.isWatchAppInstalled else { status = "Install RepWave on your watch first"; return }
        WatchLauncher.open()
        guard let data = try? encoder.encode(req) else { return }
        status = "Starting \(label) on your watch…"
        // The watch app may take a moment to launch: try live messages for a few seconds, then queue.
        Task { @MainActor in
            for _ in 0..<8 {
                if session.isReachable {
                    session.sendMessage(["start": data], replyHandler: nil) { [weak self] e in DispatchQueue.main.async { self?.status = e.localizedDescription } }
                    self.status = "Started on your watch"
                    return
                }
                try? await Task.sleep(for: .milliseconds(700))
            }
            session.transferUserInfo(["start": data])
            self.status = "Open RepWave on your watch to start"
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message["live"] as? Data, let live = try? decoder.decode(LiveSet.self, from: data) else { return }
        DispatchQueue.main.async { self.live = live.phase == "done" ? nil : live }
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

    /// Tells the phone what the current set is doing (only while the phone app is open).
    func sendLive(_ live: LiveSet) {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable, let data = try? encoder.encode(live) else { return }
        s.sendMessage(["live": data], replyHandler: nil, errorHandler: nil)
    }

    private func receiveStart(_ data: Any?) {
        guard let data = data as? Data, let req = try? decoder.decode(StartRequest.self, from: data),
              Date().timeIntervalSince(req.sent) < 120 else { return }   // a stale queued request is ignored
        DispatchQueue.main.async { self.startRequest = req }
    }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receiveStart(message["start"]) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) { receiveStart(userInfo["start"]) }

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

    #if os(iOS)
    func sessionWatchStateDidChange(_ session: WCSession) { DispatchQueue.main.async { self.sync() } }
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
