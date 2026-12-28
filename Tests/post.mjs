// The web and Android version of a Strava post has to match the iPhone app's: the workout file below was
// written by Apple/Phone/FitFile.swift from the same sets.
process.env.TZ = 'Europe/Berlin'
import assert from 'node:assert/strict'
import fs from 'node:fs'
const {rows, priority} = await import('../web/search.js')
const {fitFile, exerciseCodes, nearest} = await import('../web/fit.js')
const {topMuscles, title, text, calories, postLog} = await import('../web/post.js')
const {sessions, muscleLoad} = await import('../web/sessions.js')
const {stats} = await import('../web/card.js')
const {bodyLabel} = await import('../web/body.js')
const t0 = Date.parse('2026-12-23T13:15:00Z')
const sets = [["Barbell Bench Press - Medium Grip",12,20,true,0],["Barbell Bench Press - Medium Grip",10,42.5,false,300],["Barbell Bench Press - Medium Grip",8,42.5,false,304],["Side Lateral Raise",15,8,false,900],["Triceps Pushdown",15,20,false,1500],["Incline DB press machine",12,0,false,1501],["Zzz thing",9,1200.25,false,5000]]
  .map(([exercise, reps, weight_kg, warmup, s], i) => ({timestamp: new Date(t0 + s * 1000).toISOString(), exercise, reps, weight_kg, ...(i % 2 ? {} : {hr_avg: 121, hr_max: 140 + i}), warmup}))
const codes = exerciseCodes(JSON.parse(fs.readFileSync(new URL('../Apple/Phone/FitExercises.json', import.meta.url))), rows)
for (const r of [...rows, ...priority]) assert.ok(codes(r.name), 'no Strava exercise for ' + r.name)
assert.deepEqual(codes('RDL'), [8, 1]); assert.deepEqual(codes('Pec deck'), [9, 0]); assert.equal(codes('Zzz'), null)

const phone = 'DhBUCHcCAAAuRklUI9NAAAAAAAUAAQABAoQCAoQDBIwEBIYABP8AAABUfY5FVH2ORUEAADEAAQAChAFkAEIAABUAA/0EhgABAAEBAAJUfY5FAABDAAAXAAb9BIYAAQICAoQDBIwEAoQFAoQDVH2ORQD/AFR9jkUAAGQARAAA4QAK/gSGAASGAwKEBAKEBQECBgSGBwKECAKECQKECgKEBHh9jkWgjAAADABAAQFUfY5FAAABAAEAAAAEgH6ORUAHBAD/////AHh9jkX///////8BAASefo5FMHUAAAoAqAIBgH6ORQAAAQABAAIABLZ+jkXAXQAACACoAgGefo5FAAABAAEAAwAE2ICORdBUCAD/////ALZ+jkX///////8EAAQFgY5FyK8AAA8AgAAB2ICORQ4ACwABAAUABDCDjkX4dwgA/////wAFgY5F////////BgAEXYOORcivAAAPAEABATCDjkUeABMAAQAHAASBg45FoIwAAAwAAAABXYOORQAACQABAAgABNyQjkV4KzQA/////wCBg45F////////CQAE95CORXhpAAAJAARLAdyQjkX+////AQAKAAJUkY5FAARFAAATAAz+AoT9BIYAAQABAQACBIYHBIYIBIYLAoQPAQIQAQIZAQAnAQAFAABUkY5FCQFUfY5FACBOAAAgTgArAXmSChRGAAASAA7+AoT9BIYAAQABAQACBIYFAQAGAQAHBIYIBIYLAoQQAQIRAQIZAoQaAoQGAABUkY5FCAFUfY5FChQAIE4AACBOACsBeZIAAAEARwAAIgAH/QSGAASGAQKEAgEAAwEABAEABQSGB1SRjkUAIE4AAQAAGgFkn45FNZc='
assert.equal(Buffer.from(fitFile(sets, codes, {kcal: 299})).toString('base64'), phone)

const w = sessions(sets)[0], m = topMuscles(muscleLoad(sets, n => nearest(n, rows)), bodyLabel)
assert.equal(title(w, m), 'Wednesday Afternoon: Chest, Shoulders & Triceps')
assert.equal(stats(sets).minutes, w.minutes)
const t = text(w, m, calories(w.minutes, 80))
assert.ok(t.includes('Duration: 1h 25m\nCalories: ~397\nHeart rate: avg 121, max 146 bpm\nExercises: 5\n'), t)
assert.ok(t.includes('Barbell Bench Press - Medium Grip\nWarm-up: 12 reps x 20 kg\nSet 1: 10 reps'))

const mem = new Map(), log = postLog({getItem: k => mem.get(k) ?? null, setItem: (k, v) => mem.set(k, v)})
assert.ok(log.waiting('d')); log.save('d', '7'); assert.equal(log.posted('d'), '7'); assert.ok(log.waiting('d'))
log.finish('d'); assert.ok(!log.waiting('d')); log.save('d', null); assert.ok(log.waiting('d')); assert.equal(log.posted('d'), null)
log.skip('d'); assert.ok(!log.waiting('d'))
console.log('Strava post matches the iPhone app')
