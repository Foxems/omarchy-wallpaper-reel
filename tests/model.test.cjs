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
test("monitor coverage excludes reserved bar, handles overlapping tiles and gaps",()=>{
  const mon={x:-100,y:0,width:125,height:125,scale:1.25,reserved:[0,10,0,0]}
  const tile=x=>({mapped:true,at:[x,10],size:[60,90]})
  assert(m.covered(mon,[tile(-100),tile(-60)]))
  assert(!m.covered(mon,[tile(-100),tile(-100)]))
  assert(!m.covered(mon,[tile(-100),tile(-39)]))
  assert(!m.covered(mon,[tile(-100),{...tile(-60),hidden:true}]))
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
  const uid="a".repeat(32), rev="b".repeat(32)
  const scene={uid,sceneRev:rev,kind:"scene"}
  const prefs={...m.initial(),steam:true,scenes:true,styles:{[uid]:{sceneRev:rev}}}
  const index={[uid]:scene}
  const output={current:"base",queue:[uid],rules:{day:uid}}
  assert.equal(m.resolve(output,index,["day"],prefs),uid)
  assert.equal(m.next(output,index,{...prefs,scenes:false}),"")
  scene.sceneRev="c".repeat(32)
  assert.equal(m.resolve(output,index,["day"],prefs),"base")
})
