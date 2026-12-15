const defaults = {fit:"cover", zoom:100, x:50, y:50, brightness:0, saturation:0,
                  speed:100, fps:0, volume:25, muted:true}

function initial() {
  return {version:1, steam:false, saver:true, stars:[], styles:{}, outputs:{}}
}

function validate(s) {
  const id = v => typeof v === "string" && /^[a-f0-9]{32}$/.test(v)
  const list = a => Array.isArray(a) && a.length <= 10000 && a.every(id)
  if (s.version !== 1 || !list(s.stars) || typeof s.steam !== "boolean" || typeof s.saver !== "boolean"
      || !s.styles || !s.outputs || Array.isArray(s.styles) || Array.isArray(s.outputs)) throw Error("state")
  for (const key of Object.keys(s.styles)) {
    const p = s.styles[key]
    if (!id(key) || !["cover","fit","stretch"].includes(p.fit) || typeof p.muted !== "boolean"
        || ![0,15,24,30,60].includes(p.fps)) throw Error("style")
    for (const [k,min,max] of [["zoom",100,200],["x",0,100],["y",0,100],["brightness",-50,50],
         ["saturation",-100,100],["speed",50,200],["volume",0,100]]) {
      if (!Number.isInteger(p[k]) || p[k]<min || p[k]>max) throw Error("range")
    }
  }
  for (const o of Object.values(s.outputs)) {
    if (!(o.current === "" || id(o.current)) || !list(o.queue) || ![0,1,5,15,30,60].includes(o.minutes))
      throw Error("display")
  }
  return s
}

function toggle(list, id) {
  return list.includes(id) ? list.filter(v => v !== id) : list.concat(id)
}

function next(output, index) {
  const q = output.queue.filter(id => index[id] && index[id].kind !== "unsupported")
  return q.length ? q[(q.indexOf(output.current)+1)%q.length] : ""
}
