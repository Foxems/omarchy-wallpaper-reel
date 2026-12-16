const assert = require("node:assert/strict")
const test = require("node:test")
const vm = require("node:vm")
const fs = require("node:fs")
const m = {}
vm.runInNewContext(fs.readFileSync(__dirname+"/../Model.js","utf8"),m)
test("legacy files, profile validation and per-video limits",()=>{
  const prefs=m.validate({version:1,steam:true,saver:false,styles:{},outputs:{},stars:[]})
  assert.equal(m.policy(prefs).cap,30)
  assert.equal(m.rate({fps:60,speed:200},30),15)
  assert.equal(m.rate({fps:24,speed:100},0),24)
  assert.throws(()=>m.validate({...prefs,profile:"__proto__"}))
  assert.throws(()=>m.validate({...prefs,custom:{...prefs.custom,idle:-1}}))
})
test("window rules only count visible clients on this display",()=>{
  const monitor={id:0,activeWorkspace:{id:2},lastIpcObject:{specialWorkspace:{name:"special:term"}}}
  const visible=(workspace,extra={})=>m.visibleClient({workspace,lastIpcObject:{mapped:true,...extra}},monitor)
  assert(visible({id:2}))
  assert(!visible({id:2},{hidden:true}))
  assert(!visible({id:2},{mapped:false}))
  assert(!visible({id:1}))
  assert(visible({id:-98,name:"special:term"}))
  assert(!visible({id:-99,name:"special:other"}))
  assert(visible({id:1},{pinned:true,monitor:0}))
  assert(!visible({id:1},{pinned:true,monitor:1}))
})
test("window audio preserves legacy behavior and uses the quieter rule without stacking",()=>{
  const prefs=m.initial()
  const {windows,...legacy}=prefs.audio
  const audio=m.validate({...prefs,audio:legacy}).audio
  assert.equal(m.audioGain(audio,false,true),1)
  const both={...audio,windows:"duck",other:"duck",master:50}
  assert.equal(m.audioGain(both,true,true),0.1)
  assert.equal(m.audioGain(both,false,false),0.5)
  assert.equal(m.audioGain({...both,other:"silence"},true,true),0)
  assert.equal(m.audioGain({...both,windows:"silence"},false,true),0)
  assert.equal(m.audioGain({...both,mute:true},false,false),0)
  assert.throws(()=>m.validate({...prefs,audio:{...audio,windows:"invalid"}}))
  assert.throws(()=>m.validate({...prefs,pauseOnWindow:"false"}))
})
test("monitor coverage excludes reserved bar, handles overlapping tiles and gaps",()=>{
  const mon={x:-100,y:0,width:125,height:125,scale:1.25,reserved:[0,10,0,0]}
  const tile=x=>({mapped:true,at:[x,10],size:[60,90]})
  assert(m.covered(mon,[tile(-100),tile(-60)]))
  assert(!m.covered(mon,[tile(-100),tile(-100)]))
  assert(!m.covered(mon,[tile(-100),tile(-39)]))
  assert(!m.covered(mon,[tile(-100),{...tile(-60),hidden:true}]))
})
test("daily schedules carry across midnight and skip unavailable media",()=>{
  const rules={"at:06:30":"d","at:19:05":"n","at:23:59":"missing"}
  const resolve=(hour,minute)=>m.resolve({rules},{d:{},n:{}},m.scheduled(rules,+new Date(2026,1,1,hour,minute)))
  assert.equal(resolve(0,0),"n")
  assert.equal(resolve(6,29),"n")
  assert.equal(resolve(6,30),"d")
  assert.equal(resolve(19,5),"n")
  assert.equal(resolve(23,59),"n")
  const o={current:"",queue:[],minutes:0,rules:{"at:24:00":"a".repeat(32)}}
  assert.throws(()=>m.validate({...m.initial(),outputs:{DP:o}}))
})
test("shuffle excludes current and missing entries; preferences remain scoped",()=>{
  const o={current:"a",queue:["bad","a","b","c"],shuffle:true}
  for(let i=0;i<50;i++) assert(["b","c"].includes(m.next(o,{a:{},b:{},c:{}})))
  assert.equal(m.next(o,{a:{}}),"a")
  const prefs=m.initial()
  assert.equal(m.policy(prefs,"eco").cap,15)
  assert.equal(m.policy(prefs,"global").cap,30)
  assert.throws(()=>m.validate({...prefs,apps:[{name:"term",mode:"bad"}]}))
  const rules=m.windowRules([{class:"term"},{initialClass:"editor"},{class:"browser"}],
    [{name:"term",mode:"muteApp"},{name:"editor",mode:"pauseApp"}])
  assert(rules.normal && rules.pause && rules.mute)
})
test("workspace pins override only their output and ignore missing files",()=>{
  const uid = "a".repeat(32)
  const o = {current:"",queue:[],minutes:0,rules:{"ws:2":uid}}
  assert(m.assigned(o))
  assert.equal(m.resolve(o,{[uid]:{kind:"motion"}},[m.workspaceKey({id:2})]),uid)
  assert.equal(m.resolve(o,{},["ws:2"]),"")
  assert.equal(m.resolve(o,{[uid]:{kind:"still"}},["ws:3"]),"")
  assert.equal(m.workspaceKey({id:-1337,name:"dev"}),"ws:dev")
  assert.throws(()=>m.validate({...m.initial(),outputs:{DP:{...o,rules:{bad:uid}}}}))
})
test("local clock, actual sun times, weather expiry and priorities",()=>{
  for (const [h,slot] of [[5,"night"],[6,"sunrise"],[8,"day"],[18,"sunset"],[20,"night"]])
    assert.equal(m.period(+new Date(2026,1,1,h),[]),slot)
  const time=1700000000
  const data={daily:{sunrise:[time],sunset:[time+36000]},current:{time,weather_code:85}}
  const f=m.forecast(data,time*1000)
  assert.equal(f.weather,"snow")
  assert.equal(m.period(time*1000,f.days),"sunrise")
  assert.equal(m.period((time+36000)*1000,f.days),"sunset")
  assert.equal(m.forecast(data,(time+8000)*1000),null)
  assert.throws(()=>m.validate({...m.initial(),location:{lat:91,lon:20}}))
  assert.equal(m.resolve({rules:{rain:"r",day:"d"}},{r:{},d:{}},["ws:5","rain","day"]),"r")
})
test("an unapproved or changed scene never replaces a usable rule",()=>{
  const uid="a".repeat(32), rev="b".repeat(64)
  const scene={uid,sceneRev:rev,kind:"scene"}
  const prefs={...m.initial(),steam:true,scenes:true,styles:{[uid]:{sceneRev:rev}}}
  const index={[uid]:scene}
  const output={current:"base",queue:[uid],rules:{day:uid}}
  assert.equal(m.resolve(output,index,["day"],prefs),uid)
  assert.equal(m.next(output,index,{...prefs,scenes:false}),"")
  scene.sceneRev="c".repeat(64)
  assert.equal(m.resolve(output,index,["day"],prefs),"base")
  const deferred={uid,kind:"scene",deferred:true}
  assert.equal(m.playable(deferred,prefs),true)
  assert.equal(m.playable(deferred,{...prefs,styles:{}}),false)
  assert.equal(m.playable(deferred,{...prefs,styles:{[uid]:{sceneRev:"b".repeat(32)}}}),false)
  assert.equal(m.playable({...deferred,deferred:false},prefs),false)
  const legacy="c".repeat(32)
  const style={fit:"fit",muted:true,fps:0,zoom:100,x:0,y:0,brightness:0,saturation:0,speed:100,volume:0,values:{}}
  for (const sceneRev of [legacy,rev]) {
    const state=m.validate({...prefs,styles:{[uid]:{...style,sceneRev}}})
    assert.equal(m.playable({...scene,sceneRev},state),sceneRev===rev)
  }
})
