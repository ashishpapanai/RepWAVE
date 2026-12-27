import WidgetKit
import SwiftUI

struct Snapshot: TimelineEntry { let date: Date; let data: WidgetData }

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Snapshot { Snapshot(date: .now, data: WidgetData(streak: 3, weekSessions: 2, weekSets: 18, weekKg: 4200, readiness: 82, focus: "Pull day")) }
    func getSnapshot(in context: Context, completion: @escaping (Snapshot) -> Void) { completion(context.isPreview ? placeholder(in: context) : Snapshot(date: .now, data: .load())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Snapshot>) -> Void) {
        // Readiness changes as muscles recover: refresh every few hours (the apps also refresh after each set).
        completion(Timeline(entries: [Snapshot(date: .now, data: .load())], policy: .after(.now.addingTimeInterval(3 * 3600))))
    }
}

private let sunset = LinearGradient(colors: [Color(red: 1, green: 0.48, blue: 0.09), Color(red: 1, green: 0.18, blue: 0.33), Color(red: 0.36, green: 0.13, blue: 0.9)], startPoint: .topLeading, endPoint: .bottomTrailing)

struct WidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Snapshot
    var body: some View {
        let d = entry.data
        switch family {
        case .accessoryCircular:
            if let r = d.readiness {
                Gauge(value: Double(r), in: 0...100) { Text("Ready") } currentValueLabel: { Text("\(r)") }.gaugeStyle(.accessoryCircular)
            } else {
                VStack(spacing: 0) { Image(systemName: "flame.fill"); Text("\(d.streak)").font(.headline) }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("RepWave").font(.headline).widgetAccentable()
                Text(d.readiness.map { "\($0)% ready" + (d.focus.isEmpty ? "" : " · \(d.focus)") } ?? "🔥 \(d.streak)-day streak").lineLimit(1)
                Text("\(d.weekSessions) sessions · \(d.weekSets) sets this week").font(.caption2).lineLimit(1)
            }
        case .accessoryInline:
            Text(d.readiness.map { "RepWave \($0)% ready" } ?? "RepWave 🔥 \(d.streak)")
        #if os(watchOS)
        case .accessoryCorner:
            Text("🔥\(d.streak)").widgetLabel { Text("\(d.weekSets) sets this week") }
        #endif
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack { Text("RepWave").font(.caption.bold()); Spacer(); Text("🔥 \(d.streak)").font(.caption.bold()) }
                if let r = d.readiness {
                    Text("\(r)").font(.system(size: 40, weight: .heavy, design: .rounded)) + Text(" ready").font(.caption.bold())
                    if !d.focus.isEmpty { Text(d.focus).font(.caption).lineLimit(2).opacity(0.9) }
                } else {
                    Text("\(d.streak)-day streak").font(.title3.bold())
                }
                Spacer(minLength: 0)
                Text("\(d.weekSessions) sessions · \(d.weekSets) sets").font(.caption2.weight(.semibold)).opacity(0.9)
                #if os(iOS)
                if family == .systemMedium { Text("\(d.weekKg.formatted()) kg lifted this week").font(.caption2).opacity(0.85) }
                #endif
            }
            .foregroundStyle(.white)
        }
    }
}

@main
struct RepWaveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RepWave", provider: Provider()) { e in
            WidgetView(entry: e).containerBackground(for: .widget) { sunset }
        }
        .configurationDisplayName("RepWave")
        .description("Readiness, streak and this week's training.")
        #if os(watchOS)
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        #else
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        #endif
    }
}
