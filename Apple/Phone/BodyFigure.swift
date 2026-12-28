import SwiftUI

/// The front and back body figure from the web app (BodyPaths, generated from web/body.js), with the
/// worked muscles lit up. load: muscle -> 0...1.
struct BodyFigure: View {
    let load: [String: Double]
    var side = "front"
    var lit: Color = .pink
    /// Flat shapes only, no outlines (the share picture).
    var plain = false
    var body: some View {
        Canvas { g, size in
            let k = min(size.width / 200, size.height / 440)
            g.translateBy(x: (size.width - 200 * k) / 2, y: (size.height - 440 * k) / 2)
            g.scaleBy(x: k, y: k)
            let base = g
            func halves(_ draw: (inout GraphicsContext) -> Void) {
                var a = base; draw(&a)
                var b = base; b.translateBy(x: 200, y: 0); b.scaleBy(x: -1, y: 1); draw(&b)
            }
            halves { c in for d in BodyPaths.silhouette { let p = Self.path(d); c.fill(p, with: .color(plain ? Color(white: 0.13) : .secondary.opacity(0.25))); if !plain { c.stroke(p, with: .color(.secondary.opacity(0.6)), lineWidth: 2.5) } } }
            let shapes = side == "back" ? BodyPaths.back : BodyPaths.front
            halves { c in
                for (m, d) in shapes {
                    let v = load[m] ?? 0
                    c.fill(Self.path(d), with: .color(v > 0 ? lit.opacity(0.35 + 0.65 * v) : plain ? Color(white: 0.21) : .secondary.opacity(0.15)))
                }
            }
            if plain { return }
            if side == "back" {
                g.fill(Self.path(BodyPaths.hair), with: .color(.secondary.opacity(0.6)))
                g.stroke(Self.path(BodyPaths.spine), with: .color(.secondary.opacity(0.5)), lineWidth: 2)
            } else {
                g.stroke(Self.path(BodyPaths.collarbones), with: .color(.secondary.opacity(0.5)), lineWidth: 2)
            }
        }
        .aspectRatio(200 / 440, contentMode: .fit)
        .accessibilityLabel("Body figure, \(side): " + load.sorted { $0.value > $1.value }.prefix(4).map { Self.label($0.key) }.joined(separator: ", "))
    }

    static func label(_ m: String) -> String {
        ["quadriceps": "Quads", "abdominals": "Abs", "middle back": "Middle back", "lower back": "Lower back"][m] ?? m.capitalized
    }

    /// Reads SVG path data that uses absolute M, L, C, Q and Z (all the figure needs).
    static func path(_ d: String) -> Path {
        var p = Path(), nums: [CGFloat] = [], cmd: Character = "M"
        func flush() {
            var i = 0
            func pt() -> CGPoint { defer { i += 2 }; return CGPoint(x: nums[i], y: nums[i + 1]) }
            switch cmd {
            case "M": while i + 1 < nums.count { let a = pt(); i == 2 ? p.move(to: a) : p.addLine(to: a) }
            case "L": while i + 1 < nums.count { p.addLine(to: pt()) }
            case "C": while i + 5 < nums.count { let a = pt(), b = pt(), c = pt(); p.addCurve(to: c, control1: a, control2: b) }
            case "Q": while i + 3 < nums.count { let a = pt(), b = pt(); p.addQuadCurve(to: b, control: a) }
            default: break
            }
            nums = []
        }
        var token = ""
        func push() { if let v = Double(token) { nums.append(CGFloat(v)) }; token = "" }
        for ch in d {
            if "MLCQZ".contains(ch) { push(); flush(); cmd = ch; if ch == "Z" { p.closeSubpath() } }
            else if ch == " " || ch == "," { push() }
            else if ch == "-" && !token.isEmpty { push(); token = "-" }
            else { token.append(ch) }
        }
        push(); flush()
        return p
    }
}
