export class Counter {
  constructor(height, gap) {
    this.height = height
    this.height = height
    this.gap = gap
    this.previous = this.last = -100
    this.reps = 0
  }
  push(t, x, y, z) {
    if (t <= this.previous) return
    const dt = t - this.previous
    if (dt > 0.25) {
      this.axes = [0,1,2].map(() => ({smooth:0,energy:0,peak:0,time:0}))
      this.gravity = [x,y,z]
    }
    this.previous = t
    let best = 0
    const values = [x,y,z]
    for (let i=0;i<3;i++) {
      const a = this.axes[i]
      const v = values[i]
      if (this.raw) {
        this.gravity[i] += (1-Math.pow(.975,dt*50))*(v-this.gravity[i])
        values[i] -= this.gravity[i]
      }
      a.smooth += (1-Math.pow(.8,dt*50))*(values[i]-a.smooth)
      a.energy += (1-Math.pow(.98,dt*50))*(a.smooth*a.smooth-a.energy)
      if (a.smooth >= this.height && a.smooth > a.peak) {
        a.peak = a.smooth
        a.time = t
      }
      if (a.energy > this.axes[best].energy) best = i
    }
    this.best = best
    this.energy = this.axes[best].energy
    this.axes.forEach((a,i)=>{
      if (a.peak > 0 && a.smooth < .55*this.height) {
        if (i===best && a.time-this.last >= this.gap) {
          this.reps++
          this.last = a.time
          this.repAxis = i
        }
        a.peak = 0
      }
    })
  }
}

// Ends a set without a tap. Once reps are flowing it learns their rhythm, then calls the set done when
// (a) no rep comes for 2.2 rep-times (2.5 to 8 s), or (b) the motion clearly changes: the arm moves
// mostly along a different axis than the reps did for 1.5 rep-times (at least 1.5 s), e.g. racking
// the weights or walking off. "Reps" counted during that different movement are dropped: `kept` is the
// count to save. Before the first rep it waits, so you can get into position.
// Same rule in Apple/Watch/Detector.swift and Android/wear/.../Counter.kt.
export class SetEnd {
  constructor() { this.times = []; this.axes = []; this.offSince = null; this.kept = 0; this.seen = 0 }
  check(t, c) {
    const n = this.times.length
    const usual = n >= 3 ? mostCommon(this.axes) : null
    if (c.reps > this.seen) {
      this.seen = c.reps
      if (usual == null || c.repAxis === usual) { this.times.push(t); this.axes.push(c.repAxis); this.kept = this.times.length; this.offSince = null }
    }
    const m = this.times.length
    if (!m) return ''
    const last = this.times[m - 1]
    if (m === 1) return t - last >= 8 ? 'idle' : ''
    const gaps = []
    for (let i = Math.max(1, m - 5); i < m; i++) gaps.push(this.times[i] - this.times[i - 1])
    gaps.sort((a, b) => a - b)
    const beat = gaps[gaps.length >> 1]
    if (t - last >= Math.min(8, Math.max(2.5, 2.2 * beat))) return 'idle'
    const moving = c.energy > Math.pow(0.35 * c.height, 2)
    if (usual != null && c.best !== usual && moving) {
      if (this.offSince == null) this.offSince = t
      if (t - this.offSince >= Math.max(1.5, 1.5 * beat)) return 'different'
    } else this.offSince = null
    return ''
  }
}
function mostCommon(list) {
  const count = [0, 0, 0]; list.forEach(a => count[a]++)
  return count.indexOf(Math.max(...count))
}
