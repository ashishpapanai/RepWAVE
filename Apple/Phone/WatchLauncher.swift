import HealthKit

/// Opens RepWave on the Apple Watch from the phone. iOS can only launch a watch app by handing it a
/// workout configuration; the watch app then starts its strength workout (see Workout.swift).
enum WatchLauncher {
    private static let store = HKHealthStore()
    static func open() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        store.startWatchApp(with: config) { _, _ in }
    }
}
