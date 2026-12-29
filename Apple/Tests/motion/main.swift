// xcrun swiftc Phone/MotionFile.swift Tests/motion/main.swift -o /tmp/repwave-motion && /tmp/repwave-motion
import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL \(what)"); exit(1) } }
let raw = "uptime_s,ax_g,ay_g\n98765.4321,0.1,-0.2\n98765.4521,0.3,1e-05\n"
let out = MotionFile.text(csv: raw, exercise: "Curl\n# reps: 99", reps: 12, recorder: "iPhone")!
check(out == "# RepWave motion, version 1\n# exercise: Curl # reps: 99\n# reps: 12\n# recorded on: iPhone\ntime_s,ax_g,ay_g\n0.0000,0.1,-0.2\n0.0200,0.3,1e-05\n", "contents")
check(!out.contains("98765"), "watch clock removed")
check(MotionFile.text(csv: "", exercise: "x", reps: 1, recorder: "iPhone") == nil, "empty file")
check(MotionFile.text(csv: "uptime_s,ax_g\n", exercise: "x", reps: 1, recorder: "iPhone") == nil, "no samples")
check(MotionFile.name(exercise: "One-Arm Dumbbell Row / ../é", reps: 8) == "repwave-one-arm-dumbbell-row-8-reps.csv", "file name")
check(MotionFile.text(csv: MotionFile.header + "1,0,0,0,0,0,0,0,0,-1\n", exercise: "x", reps: 1, recorder: "iPhone")!.hasSuffix("0.0000,0,0,0,0,0,0,0,0,-1\n"), "phone columns")
print("motion file ok")
