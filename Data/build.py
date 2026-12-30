"""Run from repo root to regenerate all platform catalogs."""
import json,re,pathlib
from urllib.parse import quote
def save(path,data):
 pathlib.Path(path).write_text(data)
def encode(a):return json.dumps(a,ensure_ascii=False,separators=(',',':'))
rows=json.load(open('Data/strength.json'))
rows.append(dict(id='repwave-band-curl',name='Standing band curl',primaryMuscles=['biceps'],secondaryMuscles=['forearms'],equipment='bands',level='beginner',force='pull',mechanic='isolation',instructions=['Stand on the middle of an intact band and keep elbows close as you curl.']))
# Peak threshold (g, with gravity in the signal) and shortest time between reps (s). Fitted on RecoFit.
profiles={
'manual':(0.35,0.9,'Little or inconsistent wrist travel. Count manually.','Relying on wrist movement or rushing the return.'),
'arc':(0.2,1.0,'Wrist follows an arc.','Swinging the torso to gain momentum.'),
'press':(0.12,1.15,'Repeated outward or upward drive.','Letting the wrists collapse or bouncing at the bottom.'),
'pull':(0.2,1.0,'Handle travels toward the torso.','Jerking the load or leaning back for momentum.'),
'lower':(0.18,1.3,'Wrist travels with the torso. Verify each set.','Rushing the descent or losing balance.'),
'mixed':(0.2,1.1,'Variable wrist path. Verify each set.','Using momentum instead of controlling the return.')}
def classify(name,m='',e=''):
 n=name.lower()
 has=lambda regex:re.search(regex,n)
 if has(r'plank|isometric|static|\bhold\b|push.?up|pull.?up|chin.?up| chins?$|dip(s| |$)|crunch|sit.up|leg press|leg curl|leg extension|leg raise|bridge|handstand|hyperextension|ab roller|hanging|glute ham') or m in ['abdominals','neck','abductors','adductors'] or (m in ['quadriceps','calves','hamstrings','glutes'] and e in ['machine','cable']): return 'manual'
 if has('squat|lunge|deadlift|step.up|calf raise'):return 'lower'
 if has('curl|fly|flies|raise|kickback|extension'):return 'arc'
 if has('press|pushdown'):return 'press'
 if has('row|pulldown|pull.down|shrug'):return 'pull'
 return 'mixed'
for r in rows:
 p=classify(r['name'],r['primaryMuscles'][0],r['equipment'])
 t,g,motion,mistake=profiles[p]
 r.update(profile=p,threshold=t,cooldown=g,motion=motion,mistake=mistake,source='Repwave' if r['id'].startswith('repwave') else 'https://github.com/yuhonas/free-exercise-db/blob/main/exercises/'+quote(r['id'])+'.json')
 if not r['instructions']:r['instructions']=['No instructions in source. Review with a qualified coach.']
 r['cue']=next((s for s in r['instructions'] if 25<=len(s)<=220 and 'repeat' not in s.lower() and 'starting position' not in s.lower()),'Review full instructions before starting.')
def similar(a,b):
 return (a['mechanic']==b['mechanic'])*3+(a['force']==b['force'])*3+(a['profile']==b['profile'])*4+(a['equipment']==b['equipment'])*2+len(set(a['secondaryMuscles'])&set(b['secondaryMuscles']))
levels=['beginner','intermediate','expert']
for r in rows:
 others=sorted([x for x in rows if x!=r and x['primaryMuscles']==r['primaryMuscles']],key=lambda x:-similar(x,r))
 r['alternatives']=[x['name'] for x in others[:3]]
 r['progression']=next((x['name'] for x in others if levels.index(x['level'])>levels.index(r['level']) and similar(x,r)>=8),'')
assert len({r['name'] for r in rows})==len(rows)==585
save('Apple/Shared/Exercises.json',encode(rows))
save('Android/src/main/assets/catalog.json',encode(rows))
save('Android/wear/app/src/main/assets/counter.json',encode({r['name']:[r['threshold'],r['cooldown']] for r in rows})+'\n')
save('Zepp/page/catalog.js','export default '+encode([[r['name'],r['threshold'],r['cooldown'],r['profile']] for r in rows])+'\n')
def tags(r):
 s=' '.join([r['name'],r['equipment'],*r['primaryMuscles']]).lower().replace('body only','bodyweight')
 words=set(re.findall('[a-z]+',s))-set('a an of with and over on the in to from one two for at'.split())
 for w in list(words):
  if w.endswith('s') and w not in ('biceps','triceps','press'):words.add(w[:-1])
  if w in ('biceps','triceps'):words.add('arm')
  if w=='shoulders':words.add('delt')
  if w=='quadriceps':words.add('leg')
  if w=='abdominals':words.add('core')
 return ' '.join(sorted(words))
save('Apple/Phone/Expanded.inc',''.join('{'+','.join(encode(s.replace('"',"'").replace(chr(92),' ').replace(chr(10),' ')) for s in (r['name'],tags(r),r['cue']))+'},\n' for r in rows))
save('Directory.html',pathlib.Path('Data/catalog.html').read_text().replace('__ROWS__',encode(rows).replace('</','<\\/')))
hpp=pathlib.Path('Apple/Phone/Catalog.hpp').read_text()
priority=[dict(name=a,tags=b,cue=c,profile=classify(a)) for a,b,c in re.findall(r'\{"([^"]+)","([^"]+)","([^"]+)"\}',hpp.split('entries[] = {')[1].split('};')[0])]
for t in priority:t.update(threshold=profiles[t['profile']][0],cooldown=profiles[t['profile']][1])
# Templates only have search tags; map them to catalog muscle names for the body map.
TAG_MUSCLE=[('rear','shoulders'),('delt','shoulders'),('shoulder','shoulders'),('chest','chest'),('triceps','triceps'),('biceps','biceps'),
 ('lat','lats'),('core','abdominals'),('abs','abdominals'),('back','middle back'),('quad','quadriceps'),('hamstring','hamstrings'),('glute','glutes'),('calf','calves')]
for t in priority:
 words=t['tags'].split()
 found=sorted(dict.fromkeys(m for w,m in TAG_MUSCLE if w in words),key=lambda m:not any(w in t['name'].lower() for w,x in TAG_MUSCLE if x==m))
 t.update(primaryMuscles=found[:1],secondaryMuscles=found[1:])
keep='name equipment level primaryMuscles secondaryMuscles instructions profile threshold cooldown motion mistake cue alternatives progression source'.split()
# Start/end photos from Free Exercise DB (public domain), resized to web/img/<id>/{0,1}.webp.
has_img=lambda i:i and all(pathlib.Path(f'web/img/{i}/{n}.webp').exists() for n in (0,1))
TEMPLATE_IMG={'Bent-over dumbbell row':'Bent_Over_Two-Dumbbell_Row','Dumbbell reverse fly':'Reverse_Flyes','Dumbbell lateral raise':'Side_Lateral_Raise',
 'Standing dumbbell press':'Standing_Dumbbell_Press','Dumbbell hammer curl':'Hammer_Curls','Dumbbell floor press':'Alternating_Floor_Press',
 'Dumbbell bench press':'Dumbbell_Bench_Press','Dumbbell goblet squat':'Goblet_Squat','Dumbbell Romanian deadlift':'Stiff-Legged_Dumbbell_Deadlift',
 'Band pull-apart':'Band_Pull_Apart','Seated band row':'Seated_Cable_Rows','Band squat':'Squats_-_With_Bands','Bodyweight squat':'Bodyweight_Squat',
 'Reverse lunge':'Dumbbell_Rear_Lunge','Glute bridge':'Butt_Lift_Bridge','Push-up':'Pushups','Standing calf raise':'Standing_Calf_Raises',
 'Dead bug':'Dead_Bug','Kettlebell goblet squat':'Goblet_Squat','Barbell bench press':'Barbell_Bench_Press_-_Medium_Grip','Barbell bent-over row':'Bent_Over_Barbell_Row'}
for t in priority:
 if has_img(TEMPLATE_IMG.get(t['name'])):t['image']=TEMPLATE_IMG[t['name']]
web=dict(priority=priority,rows=[dict({k:r[k] for k in keep},tags=tags(r),**({'image':r['id']} if has_img(r['id']) else {})) for r in rows])
save('web/data.js','// Generated by Data/build.py. Do not edit.\nexport default '+encode(web)+'\n')
# Warm-up moves and stretches: suggested around a session (web/stretches.js), not part of the catalog.
save('web/stretch-data.js','// Generated by Data/build.py. Do not edit.\nexport default '+encode([dict(name=r['name'],image=r['id'],primaryMuscles=r['primaryMuscles'],instructions=r['instructions']) for r in json.load(open('Data/stretches.json'))])+'\n')
