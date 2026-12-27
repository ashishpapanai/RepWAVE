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

/// Reads daily HRV (SDNN) and resting heart rate from Apple Health. Nothing leaves the phone.
@MainActor final class Heart: ObservableObject {
    static let shared = Heart()
    @Published private(set) var readiness: HeartReadiness?
    @Published private(set) var asked = UserDefaults.standard.bool(forKey: "heartAsked")
    private let store = HKHealthStore()
    private let hrvType = HKQuantityType(.heartRateVariabilitySDNN), rhrType = HKQuantityType(.restingHeartRate)

    func connect() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await store.requestAuthorization(toShare: [], read: [hrvType, rhrType])
        UserDefaults.standard.set(true, forKey: "heartAsked"); asked = true
        await refresh()
    }

    func refresh() async {
        guard asked, HKHealthStore.isHealthDataAvailable() else { return }
        async let hrv = daily(hrvType, HKUnit.secondUnit(with: .milli))
        async let rhr = daily(rhrType, HKUnit.count().unitDivided(by: .minute()))
        readiness = HeartReadiness.from(hrv: await hrv, rhr: await rhr)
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
                Text("Heart").font(.title3.bold())
                Spacer()
                if let r = heart.readiness {
                    Text(r.status.rawValue).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 4)
                        .background((r.factor < 1 ? Color.orange : .green).opacity(0.15), in: Capsule())
                        .foregroundStyle(r.factor < 1 ? .orange : .green)
                }
            }
            if let r = heart.readiness {
                HStack(spacing: 10) {
                    stat("\(r.hrv)", "HRV ms · usual \(r.usualHrv)")
                    stat(r.rhr.map(String.init) ?? "–", "resting bpm · usual \(r.usualRhr.map(String.init) ?? "–")")
                }
                Text(r.advice + (r.factor < 1 ? " Readiness lowered \(Int(((1 - r.factor) * 100).rounded()))%." : ""))
                    .font(.footnote).foregroundStyle(.secondary)
            } else if !heart.asked {
                Text("Use HRV and resting heart rate from Apple Health to tune your readiness. Read on this iPhone only.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Connect Apple Health") { Task { await heart.connect() } }.buttonStyle(.borderedProminent).tint(.pink)
            } else {
                Text("Wear your Apple Watch to sleep for a few nights and your HRV baseline appears here.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding().background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .task { await heart.refresh() }
    }
    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded).bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
    }
}
