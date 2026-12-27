import Foundation
import Combine
import HealthKit

/// One strength workout that spans all sets, like Apple's Workout app: it starts with the first set,
/// keeps running through rests (collecting heart rate and energy), and is saved to Apple Health when
/// you finish, or by itself after 20 minutes without a set. Health then shares it with apps you allow,
/// such as Fitness, and Strava if you connect Strava to Health.
@MainActor final class Workout: NSObject, ObservableObject {
    static let shared = Workout()
    static let idleFinish: TimeInterval = 20 * 60

    @Published private(set) var active = false
    @Published private(set) var started: Date?
    @Published private(set) var sets = 0
    @Published var message = ""
    var recording = false

    private let health = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var running: CheckedContinuation<Void, Error>?
    private var lastActivity = Date()
    private var timer: Timer?

    /// Starts the workout if needed and returns once it's running.
    func ensureRunning() async throws {
        if let session, session.state == .running { return }
        guard HKHealthStore.isHealthDataAvailable() else { throw WorkoutError("Apple Health isn't available on this watch.") }
        let workoutType = HKObjectType.workoutType()
        let energy = HKQuantityType(.activeEnergyBurned), heart = HKQuantityType(.heartRate)
        try await health.requestAuthorization(toShare: [workoutType, energy], read: [heart, energy])
        guard health.authorizationStatus(for: workoutType) == .sharingAuthorized else {
            throw WorkoutError("Allow Repwave to save workouts in the Health app.")
        }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let s = try HKWorkoutSession(healthStore: health, configuration: config)
        let b = s.associatedWorkoutBuilder()
        b.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: config)
        s.delegate = self
        session = s; builder = b; sets = 0; message = ""
        let start = Date()
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            running = c
            s.startActivity(with: start)
        }
        try await b.beginCollection(at: start)
        started = start; active = true; lastActivity = start
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.active, !self.recording, Date().timeIntervalSince(self.lastActivity) > Workout.idleFinish else { return }
                await self.finish(at: self.lastActivity.addingTimeInterval(60))
            }
        }
    }

    func touch() { lastActivity = Date() }
    func savedSet() { sets += 1; lastActivity = Date() }

    /// Ends the workout. With no saved sets nothing is written to Health.
    func finish(at end: Date = Date()) async {
        guard let s = session, let b = builder else { return }
        session = nil; builder = nil; active = false; timer?.invalidate(); timer = nil
        s.end()
        do {
            try await b.endCollection(at: end)
            if sets == 0 { b.discardWorkout(); message = ""; return }
            try await b.addMetadata([HKMetadataKeyIndoorWorkout: true, "Repwave sets": sets])
            _ = try await b.finishWorkout()
            message = "Workout saved to Apple Health · \(sets) set\(sets == 1 ? "" : "s")"
        } catch { message = "Couldn't save the workout: \(error.localizedDescription)" }
        started = nil
    }
}

extension Workout: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ s: HKWorkoutSession, didChangeTo state: HKWorkoutSessionState, from old: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard s === self.session else { return }
            if state == .running { self.running?.resume(); self.running = nil }
            // Ended from outside the app (e.g. the system): save what we have.
            if state == .ended || state == .stopped { await self.finish(at: date) }
        }
    }
    nonisolated func workoutSession(_ s: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard s === self.session else { return }
            if let c = self.running { self.running = nil; c.resume(throwing: error); self.session = nil; self.builder = nil }
            else { self.message = error.localizedDescription }
        }
    }
}

struct WorkoutError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
