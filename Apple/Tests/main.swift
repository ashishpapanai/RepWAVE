import Foundation
for axis in 0..<3 {
    var detector = Detector()
    for i in 0...800 {
        let t = Double(i) / 50
        var sample = [0.0, 0.0, 0.0]
        sample[axis] = 0.8 * sin(Double.pi * t)
        detector.push(t, sample[0], sample[1], sample[2])
    }
    precondition(detector.reps == 8)
}
var quiet = Detector()
for i in 0...500 { quiet.push(Double(i)/50, 0.05, 0.1, -0.1) }
precondition(quiet.reps == 0)
print("Detector fixtures passed")
