import SwiftUI

/// Muscle recovery estimated from the local log. Same heuristic as web/recovery.js: each set adds
/// fatigue to its primary muscles (secondary get half), scaled by RPE, fading over 48–72 hours.
enum Recovery {
    static let ready = 80
    static let major = ["chest", "lats", "middle back", "shoulders", "quadriceps", "hamstrings", "glutes", "biceps", "triceps", "abdominals"]
    private static let window: [String: Double] = ["quadriceps": 72, "hamstrings": 72, "glutes": 72, "lower back": 72, "chest": 60, "lats": 60, "middle back": 60]

    static func percent(_ entries: [Entry], now: Date = .now) -> [String: Int] {
        var fatigue: [String: Double] = [:]
        // Runs, rides and other workouts from Apple Health also tire muscles.
        for w in MainActor.assumeIsolated({ Heart.shared.outside }) {
            let hours = now.timeIntervalSince(w.end) / 3600
            guard hours >= 0, hours < 168, let t = OutsideWorkout.table[w.kind] else { continue }
            let add = { (m: String, k: Double) in fatigue[m, default: 0] += k * w.load * max(0, 1 - hours / (window[m] ?? 48)) }
            t.0.forEach { add($0, 1) }
            t.1.forEach { add($0, 0.5) }
        }
        for e in entries where e.warmup != true {
            let hours = now.timeIntervalSince(e.timestamp) / 3600
            guard hours >= 0, hours < 168, let lift = Lift.lookup(e.exercise) else { continue }
            let load = min(1, max(0.4, (e.rpe - 4) / 5))
            let add = { (m: String, k: Double) in fatigue[m, default: 0] += k * load * max(0, 1 - hours / (window[m] ?? 48)) }
            lift.primaryMuscles.forEach { add($0, 1) }
            lift.secondaryMuscles.forEach { add($0, 0.5) }
        }
        return fatigue.mapValues { Int((100 * (1 - min(1, $0 / 4))).rounded()) }
    }
    static func recovered(_ entries: [Entry]) -> [String] {
        let p = percent(entries)
        return (major + ["traps", "calves"]).filter { (p[$0] ?? 100) >= ready }
    }
}

struct HomeScreen: View {
    @EnvironmentObject private var library: Library
    @ObservedObject private var heart = Heart.shared
    let planToday: () -> Void
    let train: () -> Void
    /// Plan a session for these muscles (from the Today screen).
    var planFor: ([String]) -> Void = { _ in }
    @State private var today = false

    private var readiness: (pct: Int, ready: [String], tired: [String]) {
        let p = Recovery.percent(library.entries)
        let values = Recovery.major.map { p[$0] ?? 100 }
        return (Int((Double(values.reduce(0, +) / values.count) * heart.factor).rounded()),
                Recovery.major.filter { (p[$0] ?? 100) >= Recovery.ready },
                Recovery.major.filter { (p[$0] ?? 100) < Recovery.ready })
    }
    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        return h < 5 ? "Late session?" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
    }
    private func names(_ list: [String]) -> String {
        list.prefix(3).map(\.capitalized).joined(separator: ", ") + (list.count > 3 ? " +\(list.count - 3)" : "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                HeartCard()
                if library.entries.isEmpty { intro } else { weekCard }
            }.padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("RepWave").navigationBarTitleDisplayMode(.inline)
        // Keep the Home Screen and Lock Screen widgets current.
        .task(id: "\(library.entries.count)-\(heart.factor)") {
            let r = readiness
            WidgetData.save(entries: library.entries, readiness: library.entries.isEmpty ? nil : r.pct,
                            focus: r.ready.isEmpty ? "Recovering" : "Ready: " + names(r.ready))
        }
    }

    private var hero: some View {
        let r = readiness, has = !library.entries.isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.caption.weight(.semibold)).textCase(.uppercase).opacity(0.85)
            Text(greeting).font(.largeTitle.bold())
            if has {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 9)
                        Circle().trim(from: 0, to: Double(r.pct) / 100).stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(r.pct)").font(.system(.title, design: .rounded).bold())
                            Text("READY").font(.system(size: 9, weight: .bold)).opacity(0.85)
                        }
                    }.frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(heart.factor < 1 ? "Go easier today" : r.tired.isEmpty ? "Fully charged" : r.pct >= 65 ? "Ready to train" : "Take it easy").font(.headline)
                        Text(r.ready.isEmpty ? "Most muscles are still recovering" : "Ready: " + names(r.ready)).font(.subheadline)
                        if !r.tired.isEmpty { Text("Recovering: " + names(r.tired)).font(.subheadline).opacity(0.8) }
                        Label("Today's plan", systemImage: "chevron.right").labelStyle(.titleAndIcon).font(.footnote.weight(.semibold)).opacity(0.9)
                    }
                }
            } else {
                Text("Your strength coach that counts reps with your Apple Watch or strapped-on iPhone, plans sessions from 585 exercises and keeps everything on your devices.")
                    .font(.callout).opacity(0.95)
            }
            HStack {
                Button(has ? (r.ready.isEmpty ? "Plan a light day" : "Plan today") : "Get started", action: planToday)
                    .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(Color(red: 0.76, green: 0.09, blue: 0.25)).bold()
                Button("Exercises", action: train).buttonStyle(.bordered).tint(.white)
            }.controlSize(.large)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [Color(red: 1, green: 0.48, blue: 0.09), Color(red: 1, green: 0.18, blue: 0.33), Color(red: 0.36, green: 0.13, blue: 0.9)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach([140.0, 240, 340], id: \.self) { d in
                    Circle().stroke(.white.opacity(0.1), lineWidth: 2).frame(width: d * 2, height: d * 2).offset(x: d - 40, y: 40 - d)
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture { if has { today = true } }
        .accessibilityAction(named: "Today's readiness") { if has { today = true } }
        .sheet(isPresented: $today) {
            NavigationStack { TodayScreen { muscles in today = false; planFor(muscles) } }.presentationDetents([.large])
        }
    }

    private var weekCard: some View {
        let cal = Calendar.current
        let monday = cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
        let trained = Set(library.entries.map { cal.startOfDay(for: $0.timestamp) })
        let wk = WorkoutSession.week(library.entries)
        let kg = Double(wk.volume)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("This week").font(.title3.bold())
                Spacer()
                Text("\(days.filter { trained.contains(cal.startOfDay(for: $0)) }.count) of 7 days").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack {
                ForEach(days, id: \.self) { d in
                    let on = trained.contains(cal.startOfDay(for: d)), today = cal.isDateInToday(d)
                    VStack(spacing: 6) {
                        Text(d.formatted(.dateTime.weekday(.narrow))).font(.caption).foregroundStyle(.secondary)
                        Text("\(cal.component(.day, from: d))").font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .frame(width: 32, height: 32)
                            .background(on ? AnyShapeStyle(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color(.tertiarySystemFill)), in: Circle())
                            .foregroundStyle(on ? .white : .secondary)
                            .overlay(Circle().stroke(today ? Color.accentColor : .clear, lineWidth: 2))
                    }.frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 10) {
                stat("\(wk.sessions)", wk.sessions == 1 ? "session" : "sessions")
                stat("\(wk.sets)", "sets")
                stat(kg >= 10000 ? String(format: "%.1fk", kg / 1000) : "\(Int(kg))", "kg lifted")
            }
            if let last = library.entries.first {
                Text("Last set: \(last.exercise), \(last.reps) reps · \(last.timestamp.formatted(.relative(presentation: .named)))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(18).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded).bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How it works").font(.title3.bold())
            feature("waveform.path.ecg", "Counts your reps", "Start a set on your Apple Watch. It counts each rep from wrist motion and buzzes when you're done.")
            feature("sparkles", "Plans for you", "Pick muscles for a smart plan from the catalog, or describe your session and let AI build it.")
            feature("arrow.triangle.2.circlepath", "Knows your recovery", "Tracks which muscles are still recovering, so you train what's ready.")
            feature("lock.fill", "Private by design", "No account. Your workouts stay on your iPhone and watch.")
        }
        .padding(18).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    private func feature(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(.pink).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) { Text(title).bold(); Text(text).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}

/// Tap the readiness card: what to do today, body signals, and every muscle's readiness.
struct TodayScreen: View {
    @EnvironmentObject private var library: Library
    @ObservedObject private var heart = Heart.shared
    let plan: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    private let splits = [("Push", ["chest", "shoulders", "triceps"]), ("Pull", ["lats", "middle back", "biceps"]), ("Legs", ["quadriceps", "hamstrings", "glutes"])]

    var body: some View {
        let p = Recovery.percent(library.entries)
        let pct = { (m: String) in p[m] ?? 100 }
        let overall = Int((Double(Recovery.major.map(pct).reduce(0, +)) / Double(Recovery.major.count) * heart.factor).rounded())
        let best = splits.max { a, b in a.1.map(pct).reduce(0, +) < b.1.map(pct).reduce(0, +) }!
        let allReady = Recovery.major.allSatisfy { pct($0) >= Recovery.ready }
        let (advice, focus): (String, [String]) = heart.factor < 0.8
            ? ("Easy day. Your body signals are well below usual: try mobility, a walk or light technique work. If you lift, keep it to 2–3 sets per exercise at RPE 6–7.", Recovery.major.filter { pct($0) >= Recovery.ready })
            : allReady ? ("Everything is recovered. A full-body session or your favourite split, at normal effort.", ["chest", "lats", "quadriceps", "shoulders", "hamstrings"])
            : ("\(best.0) day: " + best.1.map { "\(BodyFigure.label($0)) \(pct($0))%" }.joined(separator: ", ") + "." + (heart.factor < 1 ? " Go a little lighter than usual." : ""), best.1)
        List {
            Section {
                HStack(spacing: 16) {
                    Text("\(overall)").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .frame(width: 78, height: 78)
                        .background(LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    Text(advice).font(.subheadline)
                }
                Button { plan(focus) } label: { Label("Plan this session", systemImage: "bolt.fill").frame(maxWidth: .infinity).bold() }
                    .buttonStyle(.borderedProminent).tint(.pink).controlSize(.large)
            }
            Section("Body signals") { HeartCard() }
            Section("Muscles") {
                ForEach(Recovery.major.sorted { pct($0) < pct($1) }, id: \.self) { m in
                    let v = pct(m), ok = v >= Recovery.ready
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(BodyFigure.label(m)).bold()
                            Spacer()
                            Text(ok ? "\(v)% · ready" : "\(v)% · ready in \(readyIn(m))").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Gauge(value: Double(v), in: 0...100) {}.gaugeStyle(.accessoryLinearCapacity).tint(ok ? .green : v >= 50 ? .orange : .red)
                    }
                }
            }
            Section { Text("An estimate from your logged sets, effort and body signals. Not medical advice.").font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle("Today")
        .toolbar { Button("Done") { dismiss() } }
    }

    private func readyIn(_ m: String) -> String {
        for h in 1...96 where (Recovery.percent(library.entries, now: .now.addingTimeInterval(Double(h) * 3600))[m] ?? 100) >= Recovery.ready {
            return h >= 24 ? "\(Int((Double(h) / 24).rounded())) d" : "\(h) h"
        }
        return "4+ d"
    }
}
