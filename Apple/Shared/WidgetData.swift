import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// What the widgets and watch complications show, written by the apps to the shared app group.
struct WidgetData: Codable {
    var streak = 0
    var weekSessions = 0
    var weekSets = 0
    var weekKg = 0
    var readiness: Int? = nil
    var focus = ""
    var updated = Date()

    static let group = "group." + (Bundle.main.object(forInfoDictionaryKey: "RepWaveAppPrefix") as? String ?? "")
    static var url: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("widget.json") }

    static func load() -> WidgetData {
        guard let url, let d = try? Data(contentsOf: url), let w = try? JSONDecoder().decode(WidgetData.self, from: d) else { return WidgetData() }
        return w
    }

    static func write(_ w: WidgetData) {
        guard let url, let d = try? JSONEncoder().encode(w) else { return }
        try? d.write(to: url, options: .atomic)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
