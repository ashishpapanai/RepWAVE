// Smart weights: starting weights stay in sane ranges and progression follows the logged sets.
import assert from 'node:assert/strict'
import {rows} from '../web/search.js'
import {startWeight, suggest, pattern} from '../web/weights.js'

const row = n => rows.find(r => r.name === n) || assert.fail('missing ' + n)
const man = {sex: 'male', bw: 80, level: 'experienced', goal: 'muscle', step: 2.5}
const newbie = {sex: 'female', bw: 60, level: 'new', goal: 'muscle', step: 1}

assert.equal(pattern(row('Romanian Deadlift')).name, 'hinge')
assert.equal(pattern(row('Standing Dumbbell Press')).name, 'overhead')
assert.equal(startWeight(row('Pushups'), man), null)                       // bodyweight
assert.ok(startWeight(row('Barbell Bench Press - Medium Grip'), newbie) >= 20) // empty bar
for (const r of rows.filter(r => r.equipment === 'dumbbell')) {
  const kg = startWeight(r, man)
  assert.ok(kg >= 1 && kg <= 45, `${r.name}: ${kg} kg per dumbbell`)
}
assert.ok(startWeight(row('Barbell Squat'), man) > startWeight(row('Barbell Squat'), newbie) * 2)

const curl = row('Dumbbell Bicep Curl'), day = (d, kg, reps, rpe) => ({timestamp: `2026-12-${d}T10:00:00.000Z`, exercise: curl.name, reps, weight_kg: kg, rpe})
assert.equal(suggest(curl, [], man).action, 'start')
const up = suggest(curl, [day(20, 10, 12, 8), day(20, 10, 12, 8), day(20, 10, 13, 8)], man)
assert.deepEqual([up.action, up.kg], ['up', 12.5])                          // one 2.5 kg step per dumbbell
const keep = suggest(curl, [day(20, 10, 12, 8), day(20, 10, 10, 9)], man)
assert.deepEqual([keep.action, keep.kg], ['keep', 10])
const down = suggest(curl, [day(20, 10, 6, 9)], man)
assert.equal(down.action, 'down'); assert.ok(down.kg < 10)
const failure = suggest(curl, [day(20, 10, 9, 10)], man)
assert.equal(failure.action, 'down')
// Only the latest session counts: an old easy session doesn't override a hard recent one.
assert.equal(suggest(curl, [day(10, 10, 15, 6), day(20, 10, 6, 9)], man).action, 'down')
// Strength goal uses a lower rep range.
assert.deepEqual(suggest(curl, [], {...man, goal: 'strength'}).reps, [4, 6])
assert.equal(suggest(row('Pushups'), [], man).action, 'bodyweight')
console.log('Smart weight checks passed')
