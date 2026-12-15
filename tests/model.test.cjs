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
