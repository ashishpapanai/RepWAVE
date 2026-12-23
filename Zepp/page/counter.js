export class Counter {
  constructor(height, gap) {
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
    this.axes.forEach((a,i)=>{
      if (a.peak > 0 && a.smooth < .55*this.height) {
        if (i===best && a.time-this.last >= this.gap) {
          this.reps++
          this.last = a.time
        }
        a.peak = 0
      }
    })
  }
}
