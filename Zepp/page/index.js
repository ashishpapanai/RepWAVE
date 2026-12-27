import * as ui from '@zos/ui'
import { Accelerometer, FREQ_MODE_HIGH } from '@zos/sensor'
import { localStorage } from '@zos/storage'
import rows from './catalog'
import { Counter } from './counter'

// A set ends by itself 8 s after the last rep and the review saves itself after 5 s unless a button is pressed.
const IDLE_END=8000, AUTOSAVE=5
let elements=[], index=Number(localStorage.getItem('selected','0')), sensor, counter, started, count, lastRep, timer
if (!rows[index]) index=0
function clear(){
  elements.forEach(w=>ui.deleteWidget(w))
  elements=[]
}
function text(value,y,h,size=26){
  const w=ui.createWidget(ui.widget.TEXT,{x:52,y,w:362,h,text:value,text_size:size,color:0xffffff,
    align_h:ui.align.CENTER_H,align_v:ui.align.CENTER_V,text_style:ui.text_style.WRAP})
  elements.push(w)
  return w
}
function button(label,x,y,w,action){
  elements.push(ui.createWidget(ui.widget.BUTTON,{x,y,w,h:56,radius:24,normal_color:0x6144c1,
    press_color:0x9775ff,text:label,text_size:23,color:0xffffff,click_func:action}))
}
function move(delta){
  index=(index+delta+rows.length)%rows.length
  home()
}
function history(){
  return JSON.parse(localStorage.getItem('sets','[]')||'[]')
}
function log(i){
  clear()
  const records=history(), r=records[i]
  text('Recent sets · '+records.length,46,54)
  if(r){
    text(r.exercise,104,96,23)
    text(r.reps+' reps · '+r.timestamp.slice(0,10),200,50)
    if(i>0)button('Newer',83,260,140,()=>log(i-1))
    if(i+1<records.length)button('Older',243,260,140,()=>log(i+1))
  }
  button('Back',153,330,160,home)
}
function home(){
  clear()
  text((index+1)+' / '+rows.length+' · '+rows[index][3],38,44,21)
  text(rows[index][0],82,100,23)
  ;[-20,-1,1,20].forEach((d,i)=>button((d>0?'+':'')+d,45+i*95,190,88,()=>move(d)))
  button(rows[index][3]==='manual'?'Manual set':'Start',108,264,250,start)
  button('History',143,334,180,()=>log(0))
}
function sample(){
  if(!sensor)return
  const a=sensor.getCurrent()
  counter.push(Date.now()/1000,a.x/980.665,a.y/980.665,a.z/980.665)
  if(count!==counter.reps){
    count=counter.reps
    lastRep=Date.now()
    elements[1].setProperty(ui.prop.TEXT,''+count)
  }
  if(count>0 && Date.now()-lastRep>IDLE_END)review(true)
}
function cancel(){ if(timer){clearTimeout(timer); timer=null} }
function stop(){
  cancel()
  if(sensor){sensor.offChange(sample); sensor.stop(); sensor=null}
}
function start(){
  started=new Date().toISOString()
  localStorage.setItem('selected',''+index)
  count=0
  if(rows[index][3]==='manual'){
    clear()
    text('Wrist motion may be unreliable.',58,100)
    button('Manual set',91,168,284,()=>review(false))
    button('Try sensor anyway',91,236,284,record)
    button('Back',143,310,180,home)
    return
  }
  record()
}
function record(){
  clear()
  text(rows[index][0],65,98,22)
  text('0',162,110,70)
  button('End set',120,290,226,()=>review(true))
  counter=new Counter(rows[index][1],rows[index][2])
  lastRep=Date.now()
  counter.raw=true
  try {
    sensor=new Accelerometer()
    sensor.setFreqMode(FREQ_MODE_HIGH)
    sensor.onChange(sample)
    sensor.start()
  } catch(e){ review(false) }
}
function review(sensed){
  stop()
  clear()
  const title=text('Confirm reps',50,55)
  const value=text(''+count,105,78,50)
  function change(n){cancel();title.setProperty(ui.prop.TEXT,'Confirm reps');count=Math.max(0,count+n);value.setProperty(ui.prop.TEXT,''+count)}
  function save(){
    cancel()
    if(!count)return
    const list=history()
    list.unshift({timestamp:started,exercise:rows[index][0],reps:count,weight_kg:null,rpe:null})
    localStorage.setItem('sets',JSON.stringify(list.slice(0,30)))
    home()
  }
  button('−1',77,190,146,()=>change(-1))
  button('+1',243,190,146,()=>change(1))
  button('Save',106,264,254,save)
  button('Discard',143,334,180,()=>{cancel();home()})
  // Sensor sets save themselves; pressing −1/+1 or Discard stops the countdown.
  if(sensed===true && count>0){
    let left=AUTOSAVE
    const tick=()=>{
      if(left<=0)return save()
      title.setProperty(ui.prop.TEXT,'Saving in '+left--+' s')
      timer=setTimeout(tick,1000)
    }
    tick()
  }
}
Page({build(){home()},onDestroy(){stop()}})
