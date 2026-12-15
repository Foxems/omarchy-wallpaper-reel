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
