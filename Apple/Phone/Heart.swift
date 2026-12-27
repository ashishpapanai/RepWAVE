import SwiftUI
import HealthKit

/// Readiness from your own heart data, same rule as web/hrv.js: today's HRV and resting heart rate
/// against your previous 30 days. Higher HRV / lower resting HR than usual = recovered.
struct HeartReadiness {
    enum Status: String { case good = "Recovered", normal = "Normal", low = "Lower than usual", veryLow = "Well below usual" }
    let status: Status, hrv: Int, usualHrv: Int, rhr: Int?, usualRhr: Int?
    var factor: Double { switch status { case .good, .normal: 1; case .low: 0.85; case .veryLow: 0.7 } }
    var advice: String {
        switch status {
        case .good: "Your heart says you’ve recovered well. A good day to push."
        case .normal: "Within your usual range. Train as planned."
        case .low: "Lower than usual. Keep it moderate, or go a little lighter."
        case .veryLow: "Well below your usual. Consider an easy day, mobility or rest."
        }
    }

    /// `days`: one value per local day (start of day → average), oldest or newest first.
    static func from(hrv: [Date: Double], rhr: [Date: Double], now: Date = .now) -> HeartReadiness? {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        func split(_ d: [Date: Double]) -> (now: Double, base: [Double])? {
            guard let latest = d.filter({ $0.key >= today.addingTimeInterval(-86400) && $0.key <= now }).max(by: { $0.key < $1.key }) else { return nil }
            let base = d.filter { $0.key < latest.key && $0.key >= today.addingTimeInterval(-31 * 86400) }.map(\.value)
            return base.count >= 5 ? (latest.value, base) : nil
        }
        func mean(_ a: [Double]) -> Double { a.reduce(0, +) / Double(a.count) }
        func sd(_ a: [Double]) -> Double { let m = mean(a); let v = sqrt(mean(a.map { ($0 - m) * ($0 - m) })); return v > 0 ? v : 1 }
        guard let h = split(hrv) else { return nil }
        let r = split(rhr)
        let score = (h.now - mean(h.base)) / sd(h.base) - 0.5 * (r.map { ($0.now - mean($0.base)) / sd($0.base) } ?? 0)
        let status: Status = score >= 0.5 ? .good : score >= -0.75 ? .normal : score >= -1.5 ? .low : .veryLow
        return HeartReadiness(status: status, hrv: Int(h.now.rounded()), usualHrv: Int(mean(h.base).rounded()),
                              rhr: r.map { Int($0.now.rounded()) }, usualRhr: r.map { Int(mean($0.base).rounded()) })
    }
}

/// Last night's sleep against your usual (same rule as web/hrv.js `sleep`).
struct SleepReadiness {
    let hours: Double, usual: Double, short: Bool, veryShort: Bool
    var factor: Double { veryShort ? 0.8 : short ? 0.9 : 1 }
    static func from(_ nights: [Date: Double], now: Date = .now) -> SleepReadiness? {
        let today = Calendar.current.startOfDay(for: now)
        guard let last = nights[today] else { return nil }
        let before = nights.filter { $0.key < today && $0.key >= today.addingTimeInterval(-31 * 86400) }.map(\.value)
        let usual = before.count >= 3 ? before.reduce(0, +) / Double(before.count) : 7.5
        return SleepReadiness(hours: last, usual: usual, short: last < 6 || usual - last > 0.75, veryShort: last < 5 || usual - last > 1.5)
    }
}

/// A workout another app recorded (run, ride, swim…), as muscle load for the recovery model.
struct OutsideWorkout {
    let end: Date, minutes: Double, kind: String
    /// primary muscles, secondary muscles, intensity (one hard set per 20 min at 1.0). Same table as web/hrv.js.
    static let table: [String: ([String], [String], Double)] = [
        "Run": (["quadriceps", "hamstrings", "calves"], ["glutes"], 1),
        "Hike": (["quadriceps", "calves"], ["glutes", "hamstrings"], 0.6),
        "Walk": (["calves"], ["quadriceps", "glutes"], 0.25),
        "Ride": (["quadriceps"], ["hamstrings", "glutes", "calves"], 0.8),
        "Swim": (["lats", "shoulders"], ["triceps", "chest", "middle back"], 0.8),
        "Row": (["lats", "middle back", "quadriceps"], ["biceps", "hamstrings", "glutes"], 0.9),
        "HIIT": (["quadriceps"], ["glutes", "shoulders", "abdominals", "calves"], 1),
        "Strength": ([], ["chest", "lats", "shoulders", "quadriceps", "hamstrings", "glutes"], 1),
        "Sport": (["quadriceps", "calves"], ["hamstrings", "glutes", "shoulders"], 0.8),
    ]
    var load: Double { min(4, ((minutes / 20 * (Self.table[kind]?.2 ?? 0)) * 2).rounded() / 2) }
    static func kind(_ t: HKWorkoutActivityType) -> String? {
        switch t {
        case .running: "Run"
        case .hiking: "Hike"
        case .walking: "Walk"
        case .cycling, .handCycling: "Ride"
        case .swimming: "Swim"
        case .rowing, .paddleSports: "Row"
        case .highIntensityIntervalTraining, .crossTraining, .mixedCardio, .jumpRope: "HIIT"
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining: "Strength"
        case .soccer, .basketball, .tennis, .badminton, .squash, .volleyball, .americanFootball, .rugby, .hockey: "Sport"
        default: nil
        }
    }
}

/// Reads daily HRV (SDNN), resting heart rate, sleep and other apps' workouts from Apple Health.
/// Nothing leaves the phone.
@MainActor final class Heart: ObservableObject {
    static let shared = Heart()
    @Published private(set) var readiness: HeartReadiness?
    @Published private(set) var sleep: SleepReadiness?
    @Published private(set) var outside: [OutsideWorkout] = []
    /// Body weight from Apple Health (last 120 days), oldest first, plus any typed in here.
    @Published private(set) var weights: [(date: Date, kg: Double)] = []
    /// Combined effect on the Home readiness score.
    var factor: Double { max(0.6, (readiness?.factor ?? 1) * (sleep?.factor ?? 1)) }
    @Published private(set) var asked = UserDefaults.standard.bool(forKey: "heartAsked")
    private let store = HKHealthStore()
    private let hrvType = HKQuantityType(.heartRateVariabilitySDNN), rhrType = HKQuantityType(.restingHeartRate)

    func connect() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await store.requestAuthorization(toShare: [], read: [hrvType, rhrType, HKCategoryType(.sleepAnalysis), .workoutType(), HKQuantityType(.bodyMass)])
        UserDefaults.standard.set(true, forKey: "heartAsked"); asked = true
        await refresh()
    }

    func refresh() async {
        guard asked, HKHealthStore.isHealthDataAvailable() else { return }
        async let hrv = daily(hrvType, HKUnit.secondUnit(with: .milli))
        async let rhr = daily(rhrType, HKUnit.count().unitDivided(by: .minute()))
        async let nights = sleepNights()
        async let others = workouts()
        async let mass = bodyMass()
        readiness = HeartReadiness.from(hrv: await hrv, rhr: await rhr)
        sleep = SleepReadiness.from(await nights)
        outside = await others
        weights = await mass
        // Keep the smart-weight profile on your current body weight.
        if let last = weights.last, Date.now.timeIntervalSince(last.date) < 60 * 86400,
           let data = UserDefaults.standard.data(forKey: "weightProfile"), var p = try? JSONDecoder().decode(WeightProfile.self, from: data),
           abs(p.bodyweight - last.kg) >= 0.5 {
            p.bodyweight = (last.kg * 10).rounded() / 10
            if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "weightProfile") }
        }
    }

    private func bodyMass() async -> [(date: Date, kg: Double)] {
        let start = Calendar.current.date(byAdding: .day, value: -120, to: .now)!
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        let health = ((try? await q.result(for: store)) ?? []).map { (date: $0.startDate, kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo))) }
        return (health + Heart.typed).sorted { $0.date < $1.date }
    }

    /// Weights typed into RepWave (for people without a smart scale), saved in this app.
    static var typed: [(date: Date, kg: Double)] {
        (UserDefaults.standard.array(forKey: "typedWeights") as? [[Double]] ?? []).map { (Date(timeIntervalSince1970: $0[0]), $0[1]) }
    }
    func addWeight(_ kg: Double) {
        var list = UserDefaults.standard.array(forKey: "typedWeights") as? [[Double]] ?? []
        list.append([Date.now.timeIntervalSince1970, kg])
        UserDefaults.standard.set(Array(list.suffix(400)), forKey: "typedWeights")
        weights = (weights.filter { w in !Heart.typed.contains { $0.date == w.date } } + Heart.typed).sorted { $0.date < $1.date }
    }

    /// Asleep hours per night, keyed by the day the night ends. Overlapping sources (watch + phone)
    /// are merged so time isn't counted twice.
    private func sleepNights() async -> [Date: Double] {
        let start = Calendar.current.date(byAdding: .day, value: -31, to: .now)!
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await q.result(for: store) else { return [:] }
        var out: [Date: Double] = [:], end = Date.distantPast
        for s in samples where asleep.contains(s.value) {
            let a = max(s.startDate, end), b = s.endDate
            guard b > a else { continue }
            out[Calendar.current.startOfDay(for: b), default: 0] += b.timeIntervalSince(a) / 3600
            end = max(end, b)
        }
        return out
    }

    /// Workouts from the last 7 days recorded by other apps (RepWave's own are already in the log).
    private func workouts() async -> [OutsideWorkout] {
        let start = Calendar.current.date(byAdding: .day, value: -7, to: .now)!
        let q = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: nil))], sortDescriptors: [SortDescriptor(\.endDate)])
        guard let list = try? await q.result(for: store) else { return [] }
        let mine = Bundle.main.bundleIdentifier ?? ""
        return list.compactMap { w in
            guard !w.sourceRevision.source.bundleIdentifier.hasPrefix(mine), let kind = OutsideWorkout.kind(w.workoutActivityType) else { return nil }
            return OutsideWorkout(end: w.endDate, minutes: w.duration / 60, kind: kind)
        }
    }

    private func daily(_ type: HKQuantityType, _ unit: HKUnit) async -> [Date: Double] {
        let cal = Calendar.current, start = cal.date(byAdding: .day, value: -31, to: cal.startOfDay(for: .now))!
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .discreteAverage, anchorDate: start, intervalComponents: DateComponents(day: 1))
        guard let stats = try? await query.result(for: store) else { return [:] }
        var out: [Date: Double] = [:]
        stats.enumerateStatistics(from: start, to: .now) { s, _ in
            if let v = s.averageQuantity()?.doubleValue(for: unit) { out[s.startDate] = v }
        }
        return out
    }
}

struct HeartCard: View {
    @ObservedObject var heart = Heart.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Body").font(.title3.bold())
                Spacer()
                if heart.readiness != nil || heart.sleep != nil {
                    let f = heart.factor
                    Text(f >= 1 ? "Recovered" : f >= 0.85 ? "A bit run down" : "Take it easy").font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 4)
                        .background((f < 1 ? Color.orange : .green).opacity(0.15), in: Capsule())
                        .foregroundStyle(f < 1 ? .orange : .green)
                }
            }
            if heart.readiness != nil || heart.sleep != nil || !heart.outside.isEmpty {
                let r = heart.readiness, sl = heart.sleep
                HStack(spacing: 8) {
                    stat(r.map { "\($0.hrv)" } ?? "–", "HRV ms · usual \(r.map { "\($0.usualHrv)" } ?? "–")")
                    stat(r?.rhr.map(String.init) ?? "–", "resting bpm · usual \(r?.usualRhr.map(String.init) ?? "–")")
                    stat(sl.map { hours($0.hours) } ?? "–", "sleep · usual \(sl.map { hours($0.usual) } ?? "–")")
                }
                Text(summary).font(.footnote).foregroundStyle(.secondary)
            } else if !heart.asked {
                Text("Use HRV, resting heart rate, sleep and your other workouts from Apple Health to tune recovery. Read on this iPhone only.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Connect Apple Health") { Task { await heart.connect() } }.buttonStyle(.borderedProminent).tint(.pink)
            } else {
                Text("Wear your Apple Watch to sleep for a few nights and your HRV and sleep baseline appear here.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding().background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .task { await heart.refresh() }
    }
    private var summary: String {
        var lines: [String] = []
        if let r = heart.readiness { lines.append(r.advice) }
        if let s = heart.sleep, s.factor < 1 { lines.append(s.veryShort ? "You slept much less than usual." : "A shorter night than usual.") }
        let recent = heart.outside.filter { Date.now.timeIntervalSince($0.end) < 3 * 86400 }.suffix(3)
        if !recent.isEmpty { lines.append("Also counted: " + recent.map { "\($0.kind) \(Int($0.minutes)) min" }.joined(separator: ", ") + ".") }
        if heart.factor < 1 { lines.append("Readiness lowered \(Int(((1 - heart.factor) * 100).rounded()))%.") }
        return lines.joined(separator: " ")
    }
    private func hours(_ h: Double) -> String { "\(Int(h))h \(String(format: "%02d", Int((h.truncatingRemainder(dividingBy: 1) * 60).rounded())))" }
    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded).bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
    }
}
