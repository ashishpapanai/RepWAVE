import Foundation
import Combine
import CoreMotion
import HealthKit
import WatchKit

final class Recorder: NSObject, ObservableObject, HKWorkoutSessionDelegate {
    enum Phase { case ready, starting, recording, review }
    @Published var phase = Phase.ready
    @Published var reps = 0
    @Published var message = ""
    var startDate = Date()
    /// A set ends by itself this long after the last counted rep, so nobody has to tap End set.
    static let idleEnd: TimeInterval = 8
    private var lastRep = Date()
    private let health = HKHealthStore()
    private let motion = CMMotionManager()
    private var workout: HKWorkoutSession?
    private var detector = Detector()
    private var samples = ""
    private var attempt = UUID()
    private var setID = UUID()

    @MainActor func start(threshold: Double, cooldown: Double) async {
        guard phase == .ready else { return }
        guard HKHealthStore.isHealthDataAvailable(), motion.isDeviceMotionAvailable else {
            message = "HealthKit and device motion are required."
            return
        }
        let token = UUID()
        attempt = token
        phase = .starting
        message = ""
        do {
            let type = HKObjectType.workoutType()
            try await health.requestAuthorization(toShare: [type], read: [])
            guard token == attempt else { return }
            guard health.authorizationStatus(for: type) == .sharingAuthorized else {
                message = "Allow workout access in Health."
                phase = .ready
                return
            }
            let config = HKWorkoutConfiguration()
            config.activityType = .traditionalStrengthTraining
            config.locationType = .indoor
            let session = try HKWorkoutSession(healthStore: health, configuration: config)
            workout = session
            session.delegate = self
            detector = Detector(threshold: threshold, cooldown: cooldown)
            reps = 0
            samples = ""
            setID = UUID()
            session.startActivity(with: Date())
        } catch {
            if attempt == token { message = error.localizedDescription; phase = .ready }
        }
    }

    private func capture() {
        phase = .recording
        startDate = Date()
        lastRep = startDate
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
            self.detector.push(data.timestamp, a.x, a.y, a.z)
            if self.reps != self.detector.reps {
                self.reps = self.detector.reps
                self.lastRep = Date()
                WKInterfaceDevice.current().play(.click)
            }
            if self.reps > 0 && Date().timeIntervalSince(self.lastRep) >= Recorder.idleEnd {
                WKInterfaceDevice.current().play(.stop)
                self.finish("Set ended after \(Int(Recorder.idleEnd)) s without a rep")
                return
            }
            self.samples += "\(data.timestamp),\(a.x),\(a.y),\(a.z),\(g.x),\(g.y),\(g.z)\n"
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
        let old = workout
        workout = nil
        old?.end()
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

    func save(to library: Library, exercise: String, kg: Double, effort: Double) {
        let entry = Entry(id: setID, timestamp: startDate, exercise: exercise, reps: reps, weight_kg: kg, rpe: effort)
        do {
            let url = URL.documentsDirectory.appendingPathComponent("motion-\(setID).csv")
            if !samples.isEmpty {
                try ("uptime_s,ax_g,ay_g,az_g,gx_rad_s,gy_rad_s,gz_rad_s\n" + samples)
                .write(to: url, atomically: true, encoding: .utf8)
            }
            try library.store(entry)
            samples = ""
            message = "Saved \(reps) reps"
            phase = .ready
        } catch { message = error.localizedDescription }
    }

    func workoutSession(_ session: HKWorkoutSession, didChangeTo state: HKWorkoutSessionState,
                        from old: HKWorkoutSessionState, date: Date) {
        DispatchQueue.main.async {
            guard self.workout === session else { return }
            if state == .running && self.phase == .starting { self.capture() }
            if state == .ended || state == .paused || state == .stopped {
                self.finish("Session interrupted")
            }
        }
    }

    func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            if self.workout === session { self.finish(error.localizedDescription) }
        }
    }
}
