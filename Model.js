const periods = ["sunrise","day","sunset","night"]
const skies = ["clear","cloud","rain","snow","storm"]
const variants = periods.concat(["light","dark"],skies)
const clockSlot = /^at:([01]\d|2[0-3]):[0-5]\d$/
const appModes = ["pauseApp","muteApp","allowApp"]
const transitions = ["crossfade","blackFade","instant"]

// A zero cap preserves the clip's original frame rate.
const profiles = {
  eco: {cap:15, idle:60, cover:true, release:true},
  balanced: {cap:30, idle:300, cover:true, release:true},
  performance: {cap:0, idle:0, cover:false, release:false}
}

const defaults = {fit:"cover", zoom:100, x:50, y:50, brightness:0, saturation:0,
                  speed:100, fps:0, volume:25, muted:true}

const audioDefaults = {master:100, mute:false, focus:true, other:"silence", windows:"mix", device:""}

function initial() {
  return {version:1, audio:audioDefaults, profile:"balanced", custom:profiles.balanced, steam:false, saver:true, stars:[], styles:{}, outputs:{}}
}

function sceneDigest(value) {
  return typeof value === "string" && /^[a-f0-9]{64}$/.test(value)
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
    // Read legacy metadata revisions without accepting them as consent.
    if (p.sceneRev !== undefined && ((!id(p.sceneRev) && !sceneDigest(p.sceneRev)) || !p.values ||
        Object.keys(p.values).length > 12 || Object.entries(p.values).some(([k,v]) =>
        !/^[a-zA-Z][a-zA-Z0-9_]{0,47}$/.test(k) || !(typeof v === "boolean" || Number.isFinite(v)))))
      throw Error("scene")
    for (const [k,min,max] of [["zoom",100,200],["x",0,100],["y",0,100],["brightness",-50,50],
         ["saturation",-100,100],["speed",50,200],["volume",0,100]]) {
      if (!Number.isInteger(p[k]) || p[k]<min || p[k]>max) throw Error("range")
    }
  }
  for (const o of Object.values(s.outputs)) {
    if (o.rules !== undefined && (!o.rules || typeof o.rules !== "object" || Array.isArray(o.rules) ||
        Object.keys(o.rules).length > 256 || Object.entries(o.rules).some(([k,v]) =>
          (!variants.includes(k) && !clockSlot.test(k) && !/^ws:[^\x00-\x1f]{1,96}$/.test(k)) || !id(v)))) throw Error("assignment")
    if ((o.profile !== undefined && !["global","eco","balanced","performance","custom"].includes(o.profile)) ||
        (o.transition !== undefined && !transitions.includes(o.transition)) ||
        [o.shuffle,o.reactive].some(v => v !== undefined && typeof v !== "boolean")) throw Error("display options")
    if (!(o.current === "" || id(o.current)) || !list(o.queue) || ![0,1,5,15,30,60].includes(o.minutes))
      throw Error("display")
  }
  if (s.profile === undefined) s = Object.assign({profile:"balanced"},s)
  if (s.custom === undefined) s = Object.assign({custom:profiles.balanced},s)
  if (!["eco","balanced","performance","custom"].includes(s.profile) ||
      ![0,15,24,30,60].includes(s.custom?.cap) || ![0,60,300,900].includes(s.custom.idle) ||
      typeof s.custom.cover !== "boolean" || typeof s.custom.release !== "boolean") throw Error("profile")
  if (s.audio === undefined) s = Object.assign({audio:audioDefaults},s)
  if (s.audio && s.audio.windows === undefined)
    s = Object.assign({},s,{audio:Object.assign({windows:"mix"},s.audio)})
  const a = s.audio
  if (!Number.isInteger(a?.master) || a.master < 0 || a.master > 100 ||
      typeof a.focus !== "boolean" || typeof a.mute !== "boolean" ||
      !["mix","duck","silence"].includes(a.other) ||
      !["mix","duck","silence"].includes(a.windows) ||
      typeof a.device !== "string" || a.device.length > 512) throw Error("audio")
  if (s.pauseOnWindow !== undefined && typeof s.pauseOnWindow !== "boolean") throw Error("pauseOnWindow")
  if (s.apps !== undefined && (!Array.isArray(s.apps) || s.apps.length > 64 ||
      s.apps.some(a => !validApp(a?.name) || !appModes.includes(a.mode)))) throw Error("apps")
  if (s.autoplay !== undefined && typeof s.autoplay !== "boolean") throw Error("autoplay")
  if (s.autoClean !== undefined && typeof s.autoClean !== "boolean") throw Error("cache")
  if (s.gpu !== undefined && typeof s.gpu !== "boolean") throw Error("GPU")
  if (s.scenes !== undefined && typeof s.scenes !== "boolean") throw Error("renderer")
  if (s.location != null && (!Number.isFinite(s.location.lat) || Math.abs(s.location.lat)>90 ||
      !Number.isFinite(s.location.lon) || Math.abs(s.location.lon)>180)) throw Error("location")
  return s
}

function toggle(list, id) {
  return list.includes(id) ? list.filter(v => v !== id) : list.concat(id)
}

// An undiscovered revision can only request staging against a saved digest.
// The launcher checks the staged bytes before starting the renderer.
function sceneApproved(row, style) {
  return sceneDigest(style?.sceneRev) && (row?.deferred === true || row?.sceneRev === style.sceneRev)
}

function playable(row, prefs) {
  if (!row || row.kind === "unsupported") return false
  if (row.kind !== "scene") return true
  return !!prefs?.steam && !!prefs.scenes && sceneApproved(row, prefs.styles[row.uid])
}

function next(output, index, prefs) {
  const q = output.queue.filter(id => playable(index[id],prefs))
  if (output.shuffle && q.length > 1) {
    const choices = q.filter(id => id !== output.current)
    if (choices.length) return choices[Math.floor(Math.random()*choices.length)]
  }
  return q.length ? q[(q.indexOf(output.current)+1)%q.length] : ""
}

function policy(s, override) {
  const profile = override && override !== "global" ? override : s.profile
  return profile === "custom" ? s.custom : profiles[profile]
}

function validApp(name) {
  return typeof name === "string" && /^[^\x00-\x1f]{1,128}$/.test(name) && !!name.trim()
}

function windowRules(clients, apps) {
  let pause = false, mute = false, normal = false
  for (const c of clients) {
    const mode = apps?.find(a => a.name === c.class || a.name === c.initialClass)?.mode
    if (mode === "pauseApp") pause = true
    else if (mode === "muteApp") mute = true
    else if (mode !== "allowApp") normal = true
  }
  return {pause,mute,normal}
}

function scheduled(rules, now) {
  const slots = Object.keys(rules || {}).filter(k => clockSlot.test(k)).sort()
  if (!slots.length) return []
  const d = new Date(now)
  const time = "at:"+("0"+d.getHours()).slice(-2)+":"+("0"+d.getMinutes()).slice(-2)
  const i = slots.findIndex(k => k > time)
  return slots.slice(0,i < 0 ? slots.length : i).reverse().concat(i < 0 ? [] : slots.slice(i).reverse())
}

function visibleClient(t, monitor) {
  const c = t?.lastIpcObject
  if (!c?.mapped || c.hidden || !monitor) return false
  if (c.pinned) return c.monitor === monitor.id
  const ws = t.workspace
  return !!ws && (ws.id === monitor.activeWorkspace?.id ||
      (!!ws.name && ws.name === monitor.lastIpcObject?.specialWorkspace?.name))
}

function audioGain(settings, competing, windowOpen) {
  if (settings.mute) return 0
  const level = mode => mode === "silence" ? 0 : mode === "duck" ? 0.2 : 1
  return settings.master / 100 * Math.min(competing ? level(settings.other) : 1,
      windowOpen ? level(settings.windows) : 1)
}

function rate(style, limit) {
  const cap = limit && style.fps ? Math.min(limit,style.fps) : limit || style.fps
  return Math.floor(cap * 100 / style.speed)
}

// Subtract each visible client from the usable monitor rectangle. Gaps and
// uncovered corners must not count twice when windows overlap.
function covered(m, clients) {
  if (!m?.scale || !m.width || !m.height || clients.length > 128) return false
  const [l,t,r,b] = m.reserved || [0,0,0,0]
  const rotated = m.transform % 2 === 1
  let gaps = [[m.x+l,m.y+t,m.x+Math.floor((rotated?m.height:m.width)/m.scale)-r,
               m.y+Math.floor((rotated?m.width:m.height)/m.scale)-b]]
  for (const c of clients) {
    if (!c?.mapped || c.hidden || !c.at || !c.size) continue
    const [x,y] = c.at, right = x+c.size[0], bottom = y+c.size[1]
    const next = []
    for (const [a,b,d,e] of gaps) {
      const x1 = Math.max(a,x), y1 = Math.max(b,y), x2 = Math.min(d,right), y2 = Math.min(e,bottom)
      if (x1 >= x2 || y1 >= y2) { next.push([a,b,d,e]); continue }
      if (b < y1) next.push([a,b,d,y1])
      if (y2 < e) next.push([a,y2,d,e])
      if (a < x1) next.push([a,y1,x1,y2])
      if (x2 < d) next.push([x2,y1,d,y2])
    }
    if (!next.length) return true
    if (next.length > 512) return false
    gaps = next
  }
  return false
}

function workspaceKey(workspace) {
  if (!workspace || !Number.isInteger(workspace.id) || !workspace.id) return ""
  const name = workspace.id > 0 ? String(workspace.id) : workspace.name
  return name && name.length <= 96 && !/[\x00-\x1f]/.test(name) ? "ws:"+name : ""
}

function assigned(output) {
  return !!(output.current || output.minutes || Object.keys(output.rules || {}).length)
}

function resolve(output, index, slots, prefs) {
  for (const slot of slots) {
    const uid = output.rules?.[slot]
    if (uid && playable(index[uid],prefs)) return uid
  }
  return output.current
}

function sky(code) {
  if (!Number.isInteger(code) || code < 0 || code > 99) return ""
  if (code >= 95) return "storm"
  if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snow"
  return code >= 51 ? "rain" : code <= 1 ? "clear" : "cloud"
}

function forecast(data, now) {
  const daily = data?.daily
  const days = []
  const current = data?.current
  if (!sky(current?.weather_code) || !Number.isInteger(current.time) ||
      Math.abs(current.time*1000 - now) > 3600000) return null
  for (let i=0; i<3; i++) {
    const rise = daily?.sunrise?.[i], set = daily?.sunset?.[i]
    if (Number.isInteger(rise) && Number.isInteger(set) && rise < set && set-rise < 86400 &&
        Math.abs(rise*1000-now) < 3*86400000) days.push([rise*1000,set*1000])
  }
  return {time:now, weather:sky(current.weather_code), days}
}

function period(now, days) {
  const hour = 3600000
  if (days?.length) {
    for (const [rise,set] of days) {
      if (Math.abs(now-rise) < hour/2) return "sunrise"
      if (Math.abs(now-set) < hour/2) return "sunset"
      if (now >= rise && now < set) return "day"
    }
    return "night"
  }
  const h = new Date(now).getHours()
  return h < 6 || h >= 20 ? "night" : h < 8 ? "sunrise" : h < 18 ? "day" : "sunset"
}
