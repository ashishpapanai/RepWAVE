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
    /// Latest heart rate, live during the workout.
    @Published private(set) var bpm: Double?
    /// Average heart rate of the last finished workout, for the summary line.
    @Published private(set) var lastAverage: Double?
    var recording = false { didSet { if recording && !oldValue { setBeats = [] } } }
    /// Heart-rate readings since the current set started (sets are short, so a list is fine).
    private var setBeats: [Double] = []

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
            throw WorkoutError("Allow RepWave to save workouts in the Health app.")
        }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let s = try HKWorkoutSession(healthStore: health, configuration: config)
        let b = s.associatedWorkoutBuilder()
        b.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: config)
        b.delegate = self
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

    /// Average and peak heart rate for the set that just ended, if the watch measured any.
    func setHeartRate() -> (avg: Double, max: Double)? {
        let beats = setBeats.isEmpty ? (bpm.map { [$0] } ?? []) : setBeats
        guard !beats.isEmpty else { return nil }
        return ((beats.reduce(0, +) / Double(beats.count)).rounded(), beats.max()!.rounded())
    }
    func savedSet() { sets += 1; lastActivity = Date() }

    /// Ends the workout. With no saved sets nothing is written to Health.
    func finish(at end: Date = Date()) async {
        guard let s = session, let b = builder else { return }
        session = nil; builder = nil; active = false; timer?.invalidate(); timer = nil
        s.end()
        bpm = nil
        do {
            try await b.endCollection(at: end)
            if sets == 0 { b.discardWorkout(); message = ""; return }
            let avg = b.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: Self.perMinute)
            lastAverage = avg
            try await b.addMetadata([HKMetadataKeyIndoorWorkout: true, "RepWave sets": sets])
            _ = try await b.finishWorkout()
            let minutes = Int((end.timeIntervalSince(started ?? end) / 60).rounded())
            message = "Saved to Apple Health · \(sets) set\(sets == 1 ? "" : "s") · \(minutes) min" + (avg.map { " · avg \(Int($0)) bpm" } ?? "")
        } catch { message = "Couldn't save the workout: \(error.localizedDescription)" }
        started = nil
    }
}

extension Workout: HKLiveWorkoutBuilderDelegate {
    static let perMinute = HKUnit.count().unitDivided(by: .minute())
    nonisolated func workoutBuilderDidCollectEvent(_ b: HKLiveWorkoutBuilder) {}
    nonisolated func workoutBuilder(_ b: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let heart = HKQuantityType(.heartRate)
        guard types.contains(heart), let value = b.statistics(for: heart)?.mostRecentQuantity()?.doubleValue(for: Workout.perMinute) else { return }
        Task { @MainActor in
            guard b === self.builder else { return }
            self.bpm = value
            if self.recording { self.setBeats.append(value) }
        }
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
