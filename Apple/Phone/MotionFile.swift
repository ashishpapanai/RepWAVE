import Foundation

/// The file a tester sends: one set's motion with its exercise and confirmed count.
/// Leaves out heart rate, weight, effort, the date and the set's id. Times start at 0, because the
/// device's own clock (time since it was switched on) could link files from the same person.
enum MotionFile {
    /// Same columns as Watch/Recorder.swift.
    static let header = "uptime_s,ax_g,ay_g,az_g,gx_rad_s,gy_rad_s,gz_rad_s,gravx_g,gravy_g,gravz_g\n"

    static func text(csv: String, exercise: String, reps: Int, recorder: String) -> String? {
        var lines = csv.split(whereSeparator: \.isNewline)
        guard let header = lines.first, header.hasPrefix("uptime_s,") else { return nil }
        lines.removeFirst()
        var start: Double?
        var rows: [String] = []
        rows.reserveCapacity(lines.count)
        for line in lines {
            guard let comma = line.firstIndex(of: ","), let t = Double(line[..<comma]) else { continue }
            if start == nil { start = t }
            rows.append(String(format: "%.4f", t - start!) + line[comma...])
        }
        guard !rows.isEmpty else { return nil }
        let name = exercise.split(whereSeparator: \.isNewline).joined(separator: " ")
        return "# RepWave motion, version 1\n# exercise: \(name)\n# reps: \(reps)\n# recorded on: \(recorder)\ntime_s,"
            + header.dropFirst("uptime_s,".count) + "\n" + rows.joined(separator: "\n") + "\n"
    }

    static func name(exercise: String, reps: Int) -> String {
        let safe = exercise.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
        return "repwave-\(safe.isEmpty ? "set" : String(safe.prefix(40)))-\(reps)-reps.csv"
    }
}
