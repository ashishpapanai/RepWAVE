import SwiftUI

/// The workout picture: black, one accent colour, the muscles you worked and three numbers.
/// The exercises are left to the post's text.
struct ShareCard: View {
    let w: WorkoutSession
    var height: CGFloat = 720
    private var story: Bool { height > 600 }

    var body: some View {
        let load = w.muscleLoad
        VStack(alignment: .leading, spacing: 0) {
            Text(w.start.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            Text(title).font(.system(size: story ? 40 : 34, weight: .bold)).tracking(-0.8).lineLimit(2).minimumScaleFactor(0.6).padding(.top, 6)
            Spacer(minLength: 16)
            if !load.isEmpty {
                HStack(spacing: story ? 34 : 44) {
                    BodyFigure(load: load, side: "front", lit: Self.accent, plain: true)
                    BodyFigure(load: load, side: "back", lit: Self.accent, plain: true)
                }
                .frame(maxWidth: .infinity).frame(height: story ? 350 : 236)
                Spacer(minLength: 16)
            }
            HStack(alignment: .top, spacing: 0) {
                if w.volume > 0 { stat(w.volume.formatted(), "kg") }
                stat("\(w.minutes)", "min")
                stat("\(w.work.count)", w.work.count == 1 ? "set" : "sets")
                if w.volume == 0 { stat("\(w.reps)", "reps") }
            }
            Text("RepWave").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.4)).padding(.top, story ? 34 : 20)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 32).padding(.vertical, story ? 56 : 30)
        .frame(width: 405, height: height, alignment: .topLeading)
        .background(.black)
        .environment(\.colorScheme, .dark)
    }
    static let accent = Color(red: 1, green: 0.18, blue: 0.33)

    private var title: String {
        let m = w.topMuscles
        guard let last = m.last else { return "Strength" }
        return m.count == 1 ? last : m.dropLast().joined(separator: ", ") + " & " + last
    }
    private func stat(_ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 30, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            Text(unit).font(.system(size: 14)).foregroundStyle(.white.opacity(0.55))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(iOS)
extension WorkoutSession {
    /// 1080 pixels wide: 720 points high for stories (9:16), 506 for a feed such as Strava's (4:5).
    @MainActor func card(height: CGFloat = 720) -> UIImage? {
        let r = ImageRenderer(content: ShareCard(w: self, height: height))
        r.scale = 1080.0 / 405
        return r.uiImage
    }
}
#endif
