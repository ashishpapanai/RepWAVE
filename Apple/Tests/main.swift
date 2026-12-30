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
// Small wobbles between reps are not extra reps, once the set has a usual strength.
var wobbly = Detector(threshold: 0.12, cooldown: 1.15)
for i in 0..<1700 {
    let t = Double(i) / 50
    var x = 0.0
    for r in 0..<10 {
        x += 0.6 * exp(-pow((t - 2 - 3 * Double(r)) / 0.25, 2))
        if r > 2 { x += 0.33 * exp(-pow((t - 3.5 - 3 * Double(r)) / 0.25, 2)) }
    }
    wobbly.push(t, x, 0, 1)
}
precondition(wobbly.reps == 10)
print("Detector fixtures passed")
