import Foundation
import Combine
import CoreMotion
import HealthKit
import WatchKit

final class Recorder: NSObject, ObservableObject {
    enum Phase { case ready, starting, recording, review }
    @Published var phase = Phase.ready
    @Published var reps = 0
    @Published var message = ""
    var startDate = Date()
    /// Decides when the set is over, so nobody has to tap End set.
    private var setEnd = SetEnd()
    private let motion = CMMotionManager()
    private var detector = Detector()
    private var samples = ""
    private var attempt = UUID()
    private var setID = UUID()

    @MainActor func start(threshold: Double, cooldown: Double) async {
        guard phase == .ready else { return }
        guard motion.isDeviceMotionAvailable else {
            message = "Device motion is required."
            return
        }
        let token = UUID()
        attempt = token
        phase = .starting
        message = ""
        do {
            // The workout keeps running between sets, so only the first set waits for it.
            try await Workout.shared.ensureRunning()
            guard token == attempt else { return }
            detector = Detector(threshold: threshold, cooldown: cooldown)
            setEnd = SetEnd()
            reps = 0
            samples = ""
            setID = UUID()
            capture()
        } catch {
            if attempt == token { message = error.localizedDescription; phase = .ready }
        }
    }

    private func capture() {
        phase = .recording
        WKInterfaceDevice.current().play(.start)
        Task { @MainActor in Workout.shared.recording = true; Workout.shared.touch() }
        startDate = Date()
        motion.deviceMotionUpdateInterval = 0.02
        let token = attempt
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
            guard let self, self.attempt == token, self.phase == .recording else { return }
            guard let data, error == nil else {
                self.finish(error?.localizedDescription ?? "Motion unavailable")
                return
            }
            let a = data.userAcceleration
            let g = data.rotationRate
            let down = data.gravity   // the counter works on motion with gravity in it
            self.detector.push(data.timestamp, a.x + down.x, a.y + down.y, a.z + down.z)
            let ending = self.setEnd.check(data.timestamp, self.detector)
            if self.reps != self.setEnd.kept {
                if self.setEnd.kept > self.reps { WKInterfaceDevice.current().play(.click) }
                self.reps = self.setEnd.kept
            }
            if let ending {
                WKInterfaceDevice.current().play(.stop)
                self.finish(ending == .different ? "Set done · movement changed" : "Set done")
                return
            }
            self.samples += "\(data.timestamp),\(a.x),\(a.y),\(a.z),\(g.x),\(g.y),\(g.z),\(down.x),\(down.y),\(down.z)\n"
            if Date().timeIntervalSince(self.startDate) >= 600 { self.finish("10 minute set limit") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.attempt == token, self.samples.isEmpty else { return }
            self.finish("No motion samples. Check Motion & Fitness access.")
        }
    }

    func finish(_ reason: String = "") {
        attempt = UUID()
        motion.stopDeviceMotionUpdates()
        Task { @MainActor in Workout.shared.recording = false; Workout.shared.touch() }
        message = reason
        phase = phase == .recording && !samples.isEmpty ? .review : .ready
    }

    func manualSet() {
        guard phase == .ready else { return }
        setID = UUID()
        startDate = Date()
        samples = ""
        message = "Enter completed reps"
        reps = 0
        phase = .review
    }

    func save(to library: Library, exercise: String, kg: Double, effort: Double, warmup: Bool = false) {
        var entry = Entry(id: setID, timestamp: startDate, exercise: exercise, reps: reps, weight_kg: kg, rpe: effort)
        if warmup { entry.warmup = true }
        let best = Progress.newBest(library.entries, entry)
        if let hr = MainActor.assumeIsolated({ Workout.shared.setHeartRate() }) { entry.hr_avg = hr.avg; entry.hr_max = hr.max }
        do {
            let url = URL.documentsDirectory.appendingPathComponent("motion-\(setID).csv")
            if !samples.isEmpty {
                try ("uptime_s,ax_g,ay_g,az_g,gx_rad_s,gy_rad_s,gz_rad_s,gravx_g,gravy_g,gravz_g\n" + samples)
                .write(to: url, atomically: true, encoding: .utf8)
            }
            try library.store(entry)
            Task { @MainActor in Workout.shared.savedSet() }
            samples = ""
            message = best.map { "🏆 New best · \($0)" } ?? "Saved \(reps) reps"
            if best != nil {
                WKInterfaceDevice.current().play(.success)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { WKInterfaceDevice.current().play(.notification) }
            }
            phase = .ready
        } catch { message = error.localizedDescription }
    }

}
