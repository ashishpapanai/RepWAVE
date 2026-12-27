// AI planner plumbing without a model: shortlist, grammar shape, answer parsing and swap options.
import assert from 'node:assert/strict'
import data from '../web/data.js'
import {shortlist, planPrompt, planGrammar, parsePlan, slots, minutesFor, swapOptions, swapGrammar, parseSwap} from '../web/ai-plan.js'

const rows = data.rows, gear = ['body only', 'dumbbell']
const pool = shortlist(rows, {gear, size: 30, avoid: ['chest']})
assert.equal(pool.length, 30)
assert.ok(pool.every(r => gear.includes(r.equipment) && r.level !== 'expert'))
assert.equal(new Set(pool.map(r => r.name)).size, 30)
assert.ok(new Set(pool.map(r => r.primaryMuscles[0])).size >= 12, 'spread over muscles')
const chestAt = pool.findIndex(r => r.primaryMuscles[0] === 'chest')
assert.ok(chestAt >= 0 && chestAt % 17 >= 10, 'recovering muscles come last in each round')

const {system, user} = planPrompt('upper body', pool, {minutes: 30, avoid: ['chest']})
assert.match(system, /JSON/); assert.match(user, /^Request: upper body/); assert.match(user, /avoid if possible: chest/)
assert.match(user, /\n30\. /)

const g = planGrammar(30, 5)
assert.match(g, /^root ::= "\{\\"items\\":\[" item \(",".*\)\? "\]\}"/m)
assert.match(g, /num ::= "1" \| "2" .* \| "30"$/m)
assert.equal((g.match(/\(","/g) || []).length, 4)

const ok = parsePlan('{"items":[{"n":3,"sets":3,"reps":8},{"n":3,"sets":3,"reps":8},{"n":5,"sets":4,"reps":12},{"n":99,"sets":3,"reps":8}]}', pool, 30)
assert.deepEqual(ok.map(i => i.row.name), [pool[2].name, pool[4].name], 'duplicates and out-of-range dropped')
const long = parsePlan(JSON.stringify({items: Array.from({length: 6}, (_, i) => ({n: i + 1, sets: 4, reps: 5}))}), pool, 20)
assert.ok(minutesFor(long) <= 20 * 1.15 && long.length < 6, 'trimmed to time')
assert.throws(() => parsePlan('{"items":[', pool, 30), /incomplete/)
assert.equal(slots(45), 5)

const bench = rows.find(r => r.name === 'Dumbbell Bench Press')
const opts = swapOptions(bench, rows, {gear})
assert.ok(opts.length === 12 && opts.every(r => r.primaryMuscles[0] === 'chest' && r.name !== bench.name))
assert.ok(gear.includes(opts[0].equipment), 'own equipment first')
assert.match(swapGrammar(12), /^root ::= num "," num "," num/)
assert.deepEqual(parseSwap('2,2,5', opts).map(r => r.name), [opts[1].name, opts[4].name])
console.log('AI planner checks passed')
