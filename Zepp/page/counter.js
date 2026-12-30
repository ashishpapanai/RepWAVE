// Counts reps from acceleration in g. Feed it motion that still contains gravity and set raw = true:
// the way gravity swings as the forearm turns is the clearest rep signal there is. On 707 labelled
// gym sets (Microsoft RecoFit) that counted far better than gravity-free motion.
// After three reps a new one has to fit the set: at least 0.55 of the usual strength, and not sooner than
// 0.6 of the usual time between reps. That drops small wobbles and the second jolt of the same rep.
// Same rule in Apple/Shared/Detector.swift and Android/wear/.../Counter.kt.
export class Counter {
  constructor(height, gap) {
    this.height = height
    this.gap = gap
    this.previous = this.last = -100
    this.reps = 0
    this.peaks = []   // strength of the last 7 reps, and the times between them
    this.gaps = []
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
      a.energy += (1-Math.pow(.993,dt*50))*(a.smooth*a.smooth-a.energy)   // about 3 s, so the main axis stays put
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
        const since = a.time-this.last
        if (i===best && since >= Math.max(this.gap, .6*usual(this.gaps)) && a.peak >= .55*usual(this.peaks)) {
          this.reps++
          this.peaks = [...this.peaks, a.peak].slice(-7)
          if (since < 8) this.gaps = [...this.gaps, since].slice(-7)
          this.last = a.time
          this.repPeak = a.peak
        }
        a.peak = 0
      }
    })
  }
}

// Ends a set without a tap, and decides which reps belong to it. The set is the steady run of similar
// reps: at least 0.7 of the usual strength, with pauses up to 2.5 rep-times. It is over when nothing has
// joined that run for 2.2 rep-times (6 to 8 s; always 8 s before the fourth rep), either because the arm
// went still ("idle") or because it is doing something else, like racking the weight ("different").
// `kept` counts live, and becomes the size of the run when the set ends, so stray movements before or
// after the set are dropped. Before the first rep it waits, so you can get into position.
// Same rule in Apple/Shared/Detector.swift and Android/wear/.../Counter.kt.
export class SetEnd {
  constructor() { this.times = []; this.peaks = []; this.kept = 0; this.seen = 0 }
  check(t, c) {
    const {times, peaks} = this
    if (c.reps > this.seen) {
      this.seen = c.reps
      times.push(t); peaks.push(c.repPeak)
      this.kept = times.length
      this.run = steadyRun(times, peaks)
    }
    if (!times.length) return ''
    const {count, end, gap} = this.run
    if (t - end < (times.length < 4 ? 8 : Math.min(8, Math.max(6, 2.2 * gap)))) return ''
    this.kept = count
    return end === times[times.length - 1] ? 'idle' : 'different'
  }
}
const median = list => [...list].sort((a, b) => a - b)[list.length >> 1]
const usual = list => list.length < 3 ? 0 : median(list)
// The longest stretch of similar reps without a long pause, plus neighbouring stretches of 3 or more.
function steadyRun(times, peaks) {
  const n = times.length, all = {count: n, end: times[n - 1], gap: 0}
  if (n < 4) return all
  const usual = median(peaks), strong = times.filter((_, i) => peaks[i] >= 0.7 * usual)
  if (strong.length < 3) return all
  const gap = median(strong.slice(1).map((t, i) => t - strong[i])), runs = [[strong[0]]]
  for (let i = 1; i < strong.length; i++) {
    if (strong[i] - strong[i - 1] > 2.5 * gap) runs.push([])
    runs[runs.length - 1].push(strong[i])
  }
  let from = 0
  runs.forEach((r, i) => { if (r.length > runs[from].length) from = i })
  let to = from
  while (from > 0 && runs[from - 1].length >= 3) from--
  while (to < runs.length - 1 && runs[to + 1].length >= 3) to++
  let count = 0
  for (let i = from; i <= to; i++) count += runs[i].length
  if (count < 4) return {...all, gap}
  return {count, end: runs[to][runs[to].length - 1], gap}
}
