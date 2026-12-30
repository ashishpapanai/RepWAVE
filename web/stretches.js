// Warm-up moves and stretches for the muscles in a session. They are kept out of the exercise catalog, so they
// never reach the rep counter, AI plans or stats. Text and photos: Free Exercise DB (public domain).
import data from './stretch-data.js'

// Best fit first. Before training: moves. After: holds. None needs a partner or equipment.
const WARM = {
  chest: ['Dynamic_Chest_Stretch', 'Arm_Circles'],
  shoulders: ['Arm_Circles', 'Shoulder_Circles'],
  triceps: ['Elbow_Circles', 'Arm_Circles'],
  biceps: ['Elbow_Circles', 'Wrist_Circles'],
  forearms: ['Wrist_Circles'],
  lats: ['Dynamic_Back_Stretch', 'Shoulder_Circles'],
  'middle back': ['Dynamic_Chest_Stretch', 'Dynamic_Back_Stretch'],
  traps: ['Shoulder_Circles', 'Arm_Circles'],
  neck: ['Shoulder_Circles'],
  'lower back': ['Standing_Pelvic_Tilt', 'Inchworm'],
  abdominals: ['Inchworm', 'Standing_Pelvic_Tilt'],
  glutes: ['Sit_Squats', 'Standing_Hip_Circles'],
  quadriceps: ['Sit_Squats', 'Front_Leg_Raises'],
  hamstrings: ['Front_Leg_Raises', 'Inchworm'],
  calves: ['Ankle_Circles'],
  adductors: ['Side_Leg_Raises', 'Standing_Hip_Circles'],
  abductors: ['Standing_Hip_Circles', 'Side_Leg_Raises'],
}
const COOL = {
  chest: ['Elbows_Back'],
  shoulders: ['Shoulder_Stretch', 'Side_Wrist_Pull'],
  triceps: ['Triceps_Stretch', 'Tricep_Side_Stretch'],
  biceps: ['Standing_Biceps_Stretch'],
  forearms: ['Kneeling_Forearm_Stretch'],
  lats: ['One_Arm_Against_Wall', 'Side-Lying_Floor_Stretch'],
  'middle back': ['Upper_Back_Stretch', 'Middle_Back_Stretch'],
  traps: ['Upper_Back_Stretch', 'Side_Neck_Stretch'],
  neck: ['Side_Neck_Stretch'],
  'lower back': ['Childs_Pose', 'Hug_Knees_To_Chest'],
  abdominals: ['Standing_Lateral_Stretch', 'Overhead_Stretch'],
  glutes: ['Ankle_On_The_Knee', 'One_Knee_To_Chest'],
  quadriceps: ['On_Your_Side_Quad_Stretch', 'Kneeling_Hip_Flexor'],
  hamstrings: ['Seated_Floor_Hamstring_Stretch', 'Runners_Stretch'],
  calves: ['Calf_Stretch_Hands_Against_Wall', 'Standing_Soleus_And_Achilles_Stretch'],
  adductors: ['Side_Lying_Groin_Stretch', 'The_Straddle'],
  abductors: ['Knee_Across_The_Body', 'Dancers_Stretch'],
}
export const PICKS = {warm: WARM, cool: COOL}
const byId = new Map(data.map(r => [r.image, r]))

/** Up to `max` moves for these muscles (most trained first): one for every muscle, then a second round. */
export function suggest(kind, muscles, max = 4) {
  const lists = [...new Set(muscles)].map(m => PICKS[kind][m] || []), ids = new Set()
  for (let i = 0; i < 2; i++) for (const l of lists) if (l[i] && ids.size < max) ids.add(l[i])
  return [...ids].map(id => byId.get(id))
}

/** Main muscles of some catalog rows, the most frequent first. */
export function mainMuscles(rows) {
  const n = new Map()
  for (const r of rows) { const m = r?.primaryMuscles?.[0]; if (m) n.set(m, (n.get(m) || 0) + 1) }
  return [...n].sort((a, b) => b[1] - a[1]).map(([m]) => m)
}
