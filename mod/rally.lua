-- The rally side: Vice Rally's stages, championship and time attack, on the dirt roads GTA VI already has.
--
-- A stage is a road that was driven once: its centre line, split points and pace notes are in a stage-<id> file beside
-- this one. This part times the car driven along it, calls the notes ahead, and sets rival times against yours. It
-- changes nothing about how a car drives, but for the grip of a road that is picked damp, wet or soaked
-- (rally_world.lua): no speed limits, no cameras. Those are the other parts'.
--
-- What it asks of the rest, all through core.lua: what the player is on (C.vehicle), whether its engine waits for the
-- key or the kick (C.engineOff: the lights wait for it), that a car just put somewhere is taken as such by the gears
-- (C.placed), and that the spawn point keeps still while a stage is on (C.staging). Its menu is pages of the one menu.
--
-- With no stage on it does nothing at all in a frame.
local C = require("core")
local SET = require("settings")
local menu = require("menu")
local keys = require("keys")
local stage = require("rally_stage")
local notes = require("rally_notes")
local rally = require("rally_sums")
local hud = require("rally_hud")
local world = require("rally_world")

local M = {tip = "Stages, a championship, time attack"}

local floor, sqrt, abs = math.floor, math.sqrt, math.abs
local N = vh.native

local HAS = {
  layers = vh.has("layer_begin") and vh.has("draw.layer"),
  draw = vh.has("draw.rect") and vh.has("draw.text") and vh.has("draw.poly"),
  audio = vh.has("audio.play"), playing = vh.has("audio.playing"), marker = vh.has("marker_add"),
  joaat = vh.has("joaat"), model = vh.has("model_key") and vh.has("model_name"),
}

-- This part's settings are the ones that begin with rally_ (settings.lua), here by the rest of their name.
local cfg = setmetatable({}, {__index = function(_, k) return SET.cfg["rally_" .. k] end})
local function keep(key, value) return SET.keep("rally_" .. key, value) end
local LEADS = {2.4, 3.2, 4.0, 4.8, 5.6}

local function log(text) vh.log(C.TAG .. ": rally: " .. tostring(text)) end
local function note(text) C.note(tostring(text)) end
local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end

-- The buttons held in a stage to be put back on the road, or to start it again
local RESET = {}
for b in cfg.pad_reset:gmatch("[^+%s]+") do
  if SET.PAD_READ[b] then RESET[#RESET + 1] = b end
end
local RESET_TEXT
do
  local names = {}
  for i, b in ipairs(RESET) do names[i] = SET.PAD_NAME[b] end
  RESET_TEXT = #names > 0 and table.concat(names, " + ") or "the menu"
end

-- ---- the state --------------------------------------------------------------------------------------------------

local S = {
  state = "idle",   -- idle, travel, placing, ready, count, run, done, rec
  frame = 0,
}
M.S = S
local RUN        -- the stage that is on (from its start to the result's dismissal)
local REC        -- a recording that is on
local RALLY      -- a rally that is on: kept in the store, so it lasts through a reload and a restart of the game
local CHAMP      -- a championship that is on: the same
local WEATHER = {set = false}
local VOICE = {ok = false, has = {}, queue = {}, at = 1, busy = false}

local function gameMs()
  return C.gameTime() or N("MISC::GET_GAME_TIMER")
end

local function emit(name, value)
  pcall(vh.emit, C.EV .. "rally_" .. name, value)
end

local function setState(state)
  if S.state == state then return end
  S.state = state
  C.staging = state ~= "idle" and state ~= "done"
  C.locked = C.staging and state ~= "travel"  -- (the way to the start is only a drive)
  emit("state", {state = state, stage = RUN and RUN.st.id or nil, mode = RUN and RUN.mode or nil})
end

-- The car or the bike the player drives, and the player; nil on foot, as a passenger, or in anything else.
local function driving()
  local ped, car, drives = C.seat()
  if not (ped and car and drives) then return nil end
  if C.vehicle(car, ped).kind == "other" then return nil end
  return car, ped
end
local GET_IN = "Get in a car or on a bike first"

local function carName(car)
  if not HAS.model then return "car", "car" end
  local ok, key = pcall(vh.model_key, car)
  if not ok or key == nil then return "car", "car" end
  local ok2, name = pcall(vh.model_name, key)
  return ok2 and type(name) == "string" and name ~= "" and name or "car", tostring(key)
end

-- The car made whole, the way the spawn point does it: the body, and the engine's health.
local function repair(car)
  pcall(N, "VEHICLE::SET_VEHICLE_FIXED", car)
  pcall(N, "VEHICLE::SET_VEHICLE_ENGINE_HEALTH", car, 1000.0)
end

-- A message in the middle of the screen; seconds: how long (nil: until it is taken away).
local function say(text, color, sub, seconds)
  hud.message(text, color, sub)
  S.msgUntil = seconds and vh.ticks() + seconds * 1000 or nil
end
local function unsay() hud.message(nil) S.msgUntil = nil end

local function ordinal(n)
  local t = n % 100
  if t >= 11 and t <= 13 then return n .. "th" end
  local u = n % 10
  return n .. (u == 1 and "st" or u == 2 and "nd" or u == 3 and "rd" or "th")
end

local function km(m) return ("%.1f km"):format(m / 1000) end

-- ---- weather ----------------------------------------------------------------------------------------------------

-- The game's own weather, set for a stage and given back after. One call when it is set and two when it is given
-- back: nothing is held frame by frame.
local function weatherSet(id)
  local w = rally.WEATHER_BY_ID[id]
  if not w or not w.game or not HAS.joaat then return false end
  if not WEATHER.set then
    local ok, was = pcall(N, "MISC::GET_PREV_WEATHER_TYPE_HASH_NAME")
    WEATHER.was = ok and math.type(was) == "integer" and was ~= 0 and was or nil
    WEATHER.set = true
  end
  N("MISC::SET_WEATHER_TYPE", vh.joaat(w.game), true, true, true, 0.0, true, false)
  WEATHER.id = id
  return true
end

local function weatherBack()
  if not WEATHER.set then return end
  WEATHER.set, WEATHER.id = false, nil
  if WEATHER.was then pcall(N, "MISC::SET_WEATHER_TYPE", WEATHER.was, true, true, true, 0.0, true, false) end
  pcall(N, "MISC::CLEAR_WEATHER_TYPE_PERSIST")
end

-- All of it given back: the weather and the clock.
local function worldBack()
  weatherBack()
  world.clockBack()
end

local function weatherName(id)
  if id == "forecast" then return "Forecast" end
  if id == "random" then return "Random" end
  local w = rally.WEATHER_BY_ID[id]
  return w and w.name or "As it is"
end

-- ---- the stages there are ---------------------------------------------------------------------------------------

local COURSES = {areas = {}, rallies = {}, championship = {name = "Championship", rounds = {}}, custom_slots = 8}
do
  local ok, t = pcall(require, "courses")
  if ok and type(t) == "table" then
    COURSES.areas = type(t.areas) == "table" and t.areas or {}
    COURSES.rallies = type(t.rallies) == "table" and t.rallies or {}
    if type(t.championship) == "table" and type(t.championship.rounds) == "table" then
      COURSES.championship = t.championship
    end
    if type(t.custom_slots) == "number" then COURSES.custom_slots = clamp(floor(t.custom_slots), 0, 12) end
  else
    log("courses.lua could not be read (" .. tostring(t) .. "): only your own slots are there")
  end
end

local CAT = {list = {}, by_id = {}, ready = false}

local function idOk(id) return type(id) == "string" and #id <= 24 and id:find("^[%l%d][%l%d%-]*$") ~= nil end

-- A stage's file: the player's own recording of it before the one that came with the mod
local function readStage(e)
  for _, f in ipairs({e.file, e.other}) do
    local ok, text = pcall(vh.read_file, f)
    if ok and type(text) == "string" then return text end
  end
end

local function loadEntry(e)
  e.recorded, e.err, e.info = false, nil, nil
  local text = readStage(e)
  if not text then return end
  local raw, why = stage.parse(text)
  if not raw then e.err = why return end
  local info, why2 = stage.describe(raw)
  if not info then e.err = why2 return end
  e.recorded, e.info = true, info
  e.shape = hud.shape(raw.line, not info.loop and info.length or nil)  -- the course's outline, for the menu
  if e.custom and info.name then e.name = info.name end
end

local function catalog(again)
  if CAT.ready and not again then return CAT end
  CAT.list, CAT.by_id, CAT.areas = {}, {}, {}
  local function add(area, id, name, custom)
    if not idOk(id) or CAT.by_id[id] then
      return log("courses.lua: the course id \"" .. tostring(id) ..
        "\" is left out (small letters, digits, dashes; each once)")
    end
    -- (a recording is saved as .txt: ViceHook loads the whole mod again whenever a .lua file of it is saved, and that
    -- would let go of the gears and the camera in the middle of a drive. One from Vice Rally itself is a .lua)
    local e = {id = id, name = type(name) == "string" and name or id, area = area, custom = custom,
               file = "stage-" .. id .. ".txt", other = "stage-" .. id .. ".lua"}
    loadEntry(e)
    CAT.list[#CAT.list + 1] = e
    CAT.by_id[id] = e
    area.entries[#area.entries + 1] = e
  end
  for _, a in ipairs(COURSES.areas) do
    if type(a) == "table" and type(a.courses) == "table" then
      local area = {name = type(a.name) == "string" and a.name or "Courses", entries = {}}
      CAT.areas[#CAT.areas + 1] = area
      for _, c in ipairs(a.courses) do
        if type(c) == "table" then add(area, c.id, c.name, false) end
      end
    end
  end
  local own = {name = "Your own spots", entries = {}, custom = true}
  CAT.areas[#CAT.areas + 1] = own
  for i = 1, COURSES.custom_slots do add(own, "custom-" .. i, "Custom " .. i, true) end
  CAT.ready = true
  return CAT
end

-- The rallies that can be run: those of courses.lua, with the stages that are recorded, and one of your own spots.
local function rallyList()
  local cat = catalog()
  local out = {}
  local function push(id, name, stages)
    local list, missing = {}, 0
    for _, s in ipairs(stages) do
      local e = type(s) == "table" and cat.by_id[s.course]
      if e and e.recorded then
        list[#list + 1] = {course = e.id, reverse = s.reverse == true, service = s.service == true}
      else
        missing = missing + 1
      end
    end
    out[#out + 1] = {id = id, name = name, stages = list, missing = missing}
  end
  for _, r in ipairs(COURSES.rallies) do
    if type(r) == "table" and type(r.id) == "string" and type(r.stages) == "table" then
      push(r.id, type(r.name) == "string" and r.name or r.id, r.stages)
    end
  end
  local own = {}
  for _, e in ipairs(cat.list) do
    if e.custom and e.recorded then own[#own + 1] = {course = e.id, service = #own == 3} end
  end
  if #own >= 2 then push("custom", "Open Roads Rally", own) end
  return out
end

-- ---- records ----------------------------------------------------------------------------------------------------

local RECORDS
local function records()
  if not RECORDS then
    RECORDS = vh.store.get("rally_records", {})
    if type(RECORDS) ~= "table" then RECORDS = {} end
  end
  return RECORDS
end

-- What a stage's records are kept under. COND: "" on a dry road, "~w" in the game's own rain, or a road's own key.
local function recordKey(id, reverse, cond)
  return id .. (reverse and "~r" or "") .. cond
end
local CONDS = {{"", ""}, {"~w", " in the wet"}}
for _, r in ipairs(rally.ROADS) do
  if r.key and r.key ~= "" then CONDS[#CONDS + 1] = {r.key, " on a " .. r.name:lower() .. " road"} end
end
local function condText(cond)
  for _, c in ipairs(CONDS) do if c[1] == cond then return c[2] end end
  return ""
end

local function bestOf(id, reverse, cond)
  local r = records()[recordKey(id, reverse, cond)]
  return type(r) == "table" and type(r.best) == "table" and r.best or nil
end

-- A finished run goes in the records. Gives the best before it (ms, or nil) and whether this one beat it.
local function recordRun(R, total)
  local all = records()
  local key = recordKey(R.st.id, R.st.reverse, R.cond)
  local r = type(all[key]) == "table" and all[key] or {}
  if type(r.cars) ~= "table" then r.cars = {} end
  local old = type(r.best) == "table" and r.best.t or nil
  local new = not old or total < old
  if new then r.best = {t = total, splits = R.splits, trace = R.trace, car = R.car_name} end
  local mine = r.cars[R.car_key]
  if type(mine) ~= "table" or total < mine.t then r.cars[R.car_key] = {t = total, name = R.car_name} end
  all[key] = r
  vh.store.set("rally_records", all)
  return old, new
end

-- ---- the co-driver's voice --------------------------------------------------------------------------------------

-- voice.lua names the clips there are: return {ext = "wav", clips = {"left", "right", "1", ...}}. Each clip is a
-- file v-<name>.<ext> in the mod's folder. With no voice.lua the notes are shown and not spoken. headset = true says
-- that there is a second file of each, h-<name>.<ext>, as heard through a helmet's headset (rally_voice_headset).
local function voiceLoad()
  if not HAS.audio then return end
  local ok, text = pcall(vh.read_file, "voice.lua")
  if not ok or type(text) ~= "string" then return end
  local f = load(text, "=voice.lua", "t", {})
  local okRun, t = pcall(f or error)
  if not okRun or type(t) ~= "table" or type(t.clips) ~= "table" then
    return log("voice.lua is not used: it must return {ext = \"wav\", clips = {...}}")
  end
  VOICE.ext = type(t.ext) == "string" and t.ext:match("^%w+$") or "wav"
  VOICE.lengths = type(t.lengths) == "table" and t.lengths or {}
  VOICE.headset = t.headset == true
  local n = 0
  for _, name in ipairs(t.clips) do
    if type(name) == "string" and name:find("^[%w%-_]+$") then VOICE.has[name] = true n = n + 1 end
  end
  VOICE.ok = n > 0
  if VOICE.ok then log("the co-driver has " .. n .. " clips") end
end

local function voicePlayNext(now)
  local name = VOICE.queue[VOICE.at]
  if not name then
    VOICE.queue, VOICE.at, VOICE.busy, VOICE.id = {}, 1, false, nil
    return
  end
  VOICE.at = VOICE.at + 1
  local file, how = name .. "." .. VOICE.ext, {volume = cfg.voice_volume}
  local ok, id
  if VOICE.headset and cfg.voice_headset then ok, id = pcall(vh.audio.play, "h-" .. file, how) end
  if not (ok and id) then ok, id = pcall(vh.audio.play, "v-" .. file, how) end
  VOICE.id = ok and id or nil
  VOICE.until_ = now + (VOICE.lengths[name] or 380)
  if not VOICE.id then VOICE.until_ = now end
end

local function voicePump()
  local now = vh.ticks()
  if VOICE.id and HAS.playing then
    local ok, on = pcall(vh.audio.playing, VOICE.id)
    if ok and on and now < VOICE.until_ + 3000 then return end
  elseif now < VOICE.until_ then
    return
  end
  voicePlayNext(now)
end

-- A note's words are put in line to be said: the corner's own words as one clip where the voice has it.
local function voiceSay(words, nt)
  if not (VOICE.ok and cfg.voice) then return end
  local q = VOICE.queue
  if #q - VOICE.at > 14 then return end  -- (far behind: this call is dropped, so it never talks about corners gone by)
  local skip = 0
  for i, w in ipairs(words) do
    if skip > 0 then
      skip = skip - 1
    elseif nt and nt.combo and i == nt.corner_at and VOICE.has[nt.combo] then
      q[#q + 1] = nt.combo
      skip = nt.corner_n - 1
    elseif VOICE.has[w] then
      q[#q + 1] = w
    end
  end
  if not VOICE.busy and q[VOICE.at] then
    VOICE.busy = true
    voicePlayNext(vh.ticks())
  end
end

local function voiceStop()
  if VOICE.id then pcall(vh.audio.stop, VOICE.id) end
  VOICE.queue, VOICE.at, VOICE.busy, VOICE.id = {}, 1, false, nil
end

-- The notes just called are read out and sent to whoever listens.
local function readCalls(caller)
  local calls = caller.calls
  if #calls == 0 then return end
  for _, nt in ipairs(calls) do
    voiceSay(nt.words, nt)
    if nt.link then voiceSay({nt.link}) end
    emit("note", {text = nt.say, link = nt.link, d = floor(nt.d)})
  end
  caller.calls = {}
end

-- ---- moving the car ---------------------------------------------------------------------------------------------

local function freeze(car, on)
  pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", car, on)
  S.frozen = on and car or nil
end

local function putCar(car, pos, rot)
  N("ENTITY::SET_ENTITY_COORDS", car, {x = pos.x, y = pos.y, z = pos.z + cfg.place_lift}, false, false, false,
    false, -1.0)
  N("ENTITY::SET_ENTITY_ROTATION", car, {x = rot.x, y = rot.y, z = rot.z}, 2, true)
  N("ENTITY::SET_ENTITY_VELOCITY", car, {x = 0.0, y = 0.0, z = 0.0})
  N("ENTITY::SET_ENTITY_ANGULAR_VELOCITY", car, {x = 0.0, y = 0.0, z = 0.0})
  C.placed(car)
end

local function markerOff()
  if S.marker then pcall(vh.marker_remove, S.marker) S.marker = nil end
end

-- The dots on the minimap: the next two checkpoints ahead of the car and no more (the finish is the last). A dot
-- goes as the car comes to within 8 m of it along the stage, and the one after the next comes up.
local function dotsOff()
  local d = S.dots
  if d then
    for i = 1, 2 do
      if d[i] then pcall(vh.marker_remove, d[i].id) d[i] = nil end
    end
  end
end

local function dots(R, s)
  local cps = R.cps
  local no = R.cpNo
  while cps[no] and cps[no] - 8 <= s do no = no + 1 end
  R.cpNo = no
  local d = S.dots
  if not d then d = {} S.dots = d end
  for slot = 1, 2 do
    local want = cps[no + slot - 1] and no + slot - 1 or nil
    local have = d[slot]
    if have and have.no ~= want then
      -- the second dot becomes the first as it is: only its colour changes
      if slot == 1 and d[2] and d[2].no == want then
        pcall(vh.marker_remove, have.id)
        d[1], d[2] = d[2], nil
        pcall(vh.marker_colour, d[1].id, "yellow")
        have = d[1]
      else
        pcall(vh.marker_remove, have.id)
        d[slot], have = nil, nil
      end
    end
    if want and not have then
      local pos = stage.place(R.st, cps[want])
      local okM, id = pcall(vh.marker_add, pos, "objective")
      if okM and id then
        d[slot] = {id = id, no = want}
        pcall(vh.marker_colour, id, slot == 1 and "yellow" or "grey")
      end
    end
  end
end

-- ---- a stage: from the menu to the start line ------------------------------------------------------------------

local rallyStageDone, rallySave  -- (below, with the rally)

-- Everything a stage had on the screen and in the world is taken away. The weather stays for a rally that goes on
-- (and when keepWeather says another stage begins this moment).
local function leaveStage(keepWeather)
  if S.frozen then freeze(S.frozen, false) end
  markerOff()
  dotsOff()
  voiceStop()
  hud.clear()
  world.rainStop()
  world.clockRun()
  S.msgUntil, S.curtain, S.fadeAt = nil, nil, nil
  C.noteY = 0.05
  RUN = nil
  if not keepWeather and RALLY and RALLY.single then RALLY = nil end  -- (one stage against the field: not kept)
  if not keepWeather and not (RALLY and not RALLY.finished) then worldBack() end
  setState("idle")
end

local function clockTitle(R)
  local name = R.st.name .. (R.st.reverse and " (reverse)" or "")
  if R.mode == "rally" and not R.single then return ("SS%d  %s"):format(R.ss, name) end
  return name
end

local function clockPanel(now)
  local R = RUN
  if cfg.hud ~= 1 then return end
  local t = S.state == "run" and now - R.t0 or R.shown or 0
  hud.clock({
    title = R.title, time = rally.clock(t, 1),
    tag = R.pen > 0 and ("+%d s"):format(R.pen // 1000) or nil, tag_color = hud.BAD,
    line = R.line, line_color = R.line_color, right = R.right, right_color = R.right_color,
    progress = R.cur and R.cur.s / R.st.finish or 0, marks = R.marks,
  })
end

local function restLine(R)
  if R.best then
    R.line, R.line_color = "Best " .. rally.clock(R.best.t, R.places), hud.DIM
  elseif R.mode == "rally" then
    R.line, R.line_color = ("Stage %d of %d"):format(R.ss, R.of), hud.DIM
  else
    R.line, R.line_color = km(R.st.length), hud.DIM
  end
  if R.gap then
    R.right, R.right_color = rally.gap(R.gap, 1), R.gap <= 0 and hud.GOOD or hud.BAD
  else
    R.right = nil
  end
end

local function enterReady(now)
  local R = RUN
  markerOff()
  R.readyAt, R.still = now, nil
  setState("ready")
  say("HOLD ON THE START LINE", hud.WHITE)
end

local function doPut()
  local R = RUN
  putCar(R.car, R.st.start, R.st.start.rot)
  freeze(R.car, true)
  R.putAt = vh.ticks()
end

-- The car is put on the start line. From far away the screen goes dark first, so the jump is not seen.
local function place()
  local R = RUN
  markerOff()
  unsay()
  local pos = N("ENTITY::GET_ENTITY_COORDS", R.car, true)
  local dx, dy = pos.x - R.st.start.x, pos.y - R.st.start.y
  R.far = dx * dx + dy * dy > 150 * 150
  R.placeAt, R.putAt = vh.ticks(), nil
  setState("placing")
  if not R.far then doPut() end
end

local function placingFrame(now, ticks)
  local R = RUN
  if not R.putAt then
    local t = ticks - R.placeAt
    S.curtain = clamp(t / 350, 0, 1)
    if t >= 350 then doPut() end
    return
  end
  local since = ticks - R.putAt
  local loaded = N("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY", R.car)
  if (loaded and since >= (R.far and 450 or 0)) or since > 5000 then
    freeze(R.car, false)
    if R.far then S.fadeAt = ticks end
    enterReady(now)
  end
end

local function travelFrame(now)
  local R = RUN
  local st = R.st
  local pos = N("ENTITY::GET_ENTITY_COORDS", R.car, true)
  local dx, dy = pos.x - st.start.x, pos.y - st.start.y
  if dx * dx + dy * dy > 64 then return end
  if N("ENTITY::GET_ENTITY_SPEED", R.car) > 0.7 then return end
  local fv = N("ENTITY::GET_ENTITY_FORWARD_VECTOR", R.car)
  if fv.x * st.start.dx + fv.y * st.start.dy > 0.5 then
    enterReady(now)
  else
    say("TURN THE CAR TO FACE ALONG THE STAGE", hud.WARN, nil, 2)
  end
end

local function readyFrame(now)
  local R = RUN
  -- the lights wait for an engine that is off: its start is the player's, by the key or the kick
  local off = C.engineOff(R.car)
  if off then
    if R.off ~= off then
      R.off = off
      say("START THE ENGINE", hud.WARN, off == "kick" and "Hold the throttle: left stick up, then flick it down" or
        "Turn the left stick round half a circle")
    end
    R.readyAt, R.still = now, nil
    return
  elseif R.off then
    R.off = nil
    say("HOLD ON THE START LINE", hud.WHITE)
  end
  local v = N("ENTITY::GET_ENTITY_SPEED", R.car)
  if v < 0.6 then R.still = R.still or now else R.still = nil end
  if not ((R.still and now - R.still >= 800) or now - R.readyAt > 8000) then return end
  -- the lights
  local pos = N("ENTITY::GET_ENTITY_COORDS", R.car, true)
  R.cur = stage.cursor()
  R.s0 = stage.advance(R.st, R.cur, pos.x, pos.y)
  R.countAt, R.lit, R.jump = now, 0, false
  unsay()
  setState("count")
  R.shown, R.line, R.line_color, R.right = 0, km(R.st.length), hud.DIM, nil
  clockPanel(now)
  if cfg.notes and notes.first(R.caller) then
    if cfg.hud ~= 3 then hud.strip(R.caller.shown) end
    readCalls(R.caller)
  end
end

local function nextMark(R)
  local st = R.st
  local at = st.finish
  local split = st.splits[R.splitNo]
  if split and split < at then at = split end
  if R.traceAt < at then at = R.traceAt end
  local cp = R.cps and R.cps[R.cpNo]
  if cp and cp - 8 < at then at = cp - 8 end
  R.nextAt = at
end

-- Which time the rivals are set against, in seconds, and whether it is the player's own on such a road.
local function referenceFor(st, cond)
  if cfg.rival_pace == 1 then
    local own = bestOf(st.id, st.reverse, cond)
    if own then return own.t / 1000, true end
    if cond ~= "" then
      local dry = bestOf(st.id, st.reverse, "")
      if dry then return dry.t / 1000, false end
    end
  end
  return st.reference, false
end

local function go(now)
  local R = RUN
  local pos = N("ENTITY::GET_ENTITY_COORDS", R.car, true)
  R.t0, R.prevT, R.prevS = now, now, R.cur.s
  R.x, R.y, R.v = pos.x, pos.y, N("ENTITY::GET_ENTITY_SPEED", R.car)
  R.tenth, R.checkS, R.back = -1, R.cur.s, 0
  local okRain, rain = pcall(N, "MISC::GET_RAIN_LEVEL")
  local wet = okRain and type(rain) == "number" and rain > 0.2
  local road = rally.ROAD_BY_ID[R.road]
  R.cond = road and road.key or (wet and "~w" or "")
  world.rainStop()  -- (what wetted the road)
  R.grip = world.grip(road, C.vehicle(R.car, C.seat()).kind)
  local ref, own = referenceFor(R.st, R.cond)
  R.ref = ref
  R.slow = own and 1.0 or rally.slow(R.weather, R.road, R.time, wet)
  R.best = bestOf(R.st.id, R.st.reverse, R.cond)
  restLine(R)
  if R.cps then dots(R, R.cur.s) end
  nextMark(R)
  hud.lamps(cfg.countdown, cfg.countdown, true, "GO")
  R.lampsOff = vh.ticks() + 1300
  if R.jump then
    R.pen = R.pen + rally.PENALTY
    say("JUMP START", hud.BAD, "10 seconds are added", 4)
  end
  setState("run")
  clockPanel(now)
end

local function countFrame(now, f)
  local R = RUN
  local e = now - R.countAt
  if f % 2 == 0 and not R.jump then
    local pos = N("ENTITY::GET_ENTITY_COORDS", R.car, true)
    if stage.advance(R.st, R.cur, pos.x, pos.y) > R.s0 + 1.5 then R.jump = true end
  end
  if e >= cfg.countdown * 1000 then return go(now) end
  local lit = e // 1000 + 1
  if lit ~= R.lit then
    R.lit = lit
    hud.lamps(lit, cfg.countdown, false, tostring(cfg.countdown - lit + 1))
  end
end

-- ---- a stage: the run -------------------------------------------------------------------------------------------

-- A run that ends without a time. In time attack it is over; in a rally the stage counts as not finished.
local function endRun(why)
  local R = RUN
  if R.mode == "rally" and RALLY and not R.single and S.state == "run" then
    local info = rallyStageDone(nil, true)
    note(("%s. SS%d counts as not finished: %s"):format(why, R.ss, rally.clock(info.yours, 1)))
  else
    note(why)
  end
  leaveStage()
end

local function finish(tf)
  local R, st = RUN, RUN.st
  local raw = floor(tf - R.t0 + 0.5)
  if raw < 0 then raw = 0 end
  local total = raw + R.pen
  R.shown, R.total = raw, total
  local old, new = recordRun(R, total)
  log(("%s%s finished in %s"):format(tostring(st.id), st.reverse and " reverse" or "", rally.clock(total, 1)))
  if R.grip then
    log(("road %s: at most %.1f m/s2 in corners and %.1f under braking"):format(R.road, R.grip.side_most,
      R.grip.brake_most))
  end
  local P = R.places
  local lines = {}
  lines[#lines + 1] = {"Time", rally.clock(total, P), new and old and hud.GOOD or nil}
  if R.pen > 0 then
    lines[#lines + 1] = {"Driven " .. rally.clock(raw, P) .. ", penalties", ("+%d s"):format(R.pen // 1000), hud.BAD}
  end
  if old then
    lines[#lines + 1] = {new and "Your best before" or "Your best", rally.clock(old, P) .. "  " ..
      rally.gap(total - old, P), total <= old and hud.GOOD or hud.BAD}
  else
    lines[#lines + 1] = {"First time on this stage" .. condText(R.cond), nil, hud.DIM}
  end
  for k, t in ipairs(R.splits) do
    local b = R.best and R.best.splits and R.best.splits[k]
    lines[#lines + 1] = {"Split " .. k, rally.clock(t, P) .. (b and "  " .. rally.gap(t - b, P) or ""), hud.DIM}
  end
  local tag, rank, among = "TIME ATTACK", nil, nil
  if R.mode == "rally" and RALLY then
    local info = rallyStageDone(total, false)
    rank, among = info.stage_pos, info.field
    lines[#lines + 1] = {R.single and "Place" or "Stage", ordinal(info.stage_pos) .. " of " .. info.field ..
      (info.stage_gap > 0 and "  " .. rally.gap(info.stage_gap, P) or ""), info.stage_pos == 1 and hud.GOOD or nil}
    if R.single then
      tag = "STAGE"
    else
      lines[#lines + 1] = {"Rally", ordinal(info.pos) .. (info.gap > 0 and "  " .. rally.gap(info.gap, P) or ""),
        info.pos == 1 and hud.GOOD or nil}
      tag = ("SS%d of %d"):format(R.ss, R.of)
    end
  end
  hud.strip({})
  hud.lamps(nil)
  unsay()
  voiceStop()
  dotsOff()
  local foot = cfg.auto_menu and "Stop the car: the menu opens" or (C.opener() or "ViceMenu") .. ": the menu"
  R.card = {title = st.name .. (st.reverse and " (reverse)" or ""), tag = tag, lines = lines, foot = foot,
            color = new and hud.GOOD or nil, place = rank, field = among, map = R.shape, marks = R.marks}
  hud.card(R.card)
  R.line, R.right = new and old and "New best" or "Finished", nil
  R.line_color = new and old and hud.GOOD or hud.DIM
  R.cur.s = st.finish
  setState("done")
  R.doneAt, R.stopAt = vh.ticks(), nil
  clockPanel(0)
  emit("finish", {stage = st.id, reverse = st.reverse, time = total, penalties = R.pen, best = new})
end

-- The car reached a split, a 100 m mark of the trace, or the finish.
local function marks(now, s)
  local R, st = RUN, RUN.st
  local span = s - R.prevS
  local function timeAt(at)
    if span <= 0 or R.cur.joined then return now end
    local f = (at - R.prevS) / span
    if f < 0 then f = 0 elseif f > 1 then f = 1 end
    return R.prevT + f * (now - R.prevT)
  end
  while R.traceAt <= s and R.traceAt < st.finish do
    local k = #R.trace + 1
    R.trace[k] = floor(timeAt(R.traceAt) - R.t0 + 0.5)
    R.traceAt = R.traceAt + 100
    local b = R.best and R.best.trace and R.best.trace[k]
    if b then
      R.gap = R.trace[k] - b
      if not R.splitUntil then restLine(R) end
    end
  end
  local split = st.splits[R.splitNo]
  while split and split <= s do
    local t = floor(timeAt(split) - R.t0 + 0.5)
    R.splits[R.splitNo] = t
    local b = R.best and R.best.splits and R.best.splits[R.splitNo]
    R.line, R.line_color = ("Split %d  %s"):format(R.splitNo, rally.clock(t, 1)), hud.WHITE
    if b then
      R.right, R.right_color = rally.gap(t - b, R.places), t <= b and hud.GOOD or hud.BAD
    else
      R.right = nil
    end
    R.splitUntil = vh.ticks() + 4500
    emit("split", {stage = st.id, split = R.splitNo, time = t, gap = b and t - b or nil})
    R.splitNo = R.splitNo + 1
    split = st.splits[R.splitNo]
  end
  if s >= st.finish then return finish(timeAt(st.finish)) end
  if R.cps then dots(R, s) end
  nextMark(R)
end

-- Back on the road where the car left it, standing, with ten seconds added.
local function resetToRoad()
  local R = RUN
  local s = R.cur.s - 4
  local pos, rot = stage.place(R.st, s)
  putCar(R.car, pos, rot)
  R.x, R.y, R.v = pos.x, pos.y, 0
  R.cur.on, R.cur.off = true, 0.0
  world.gripRest(R.grip)
  R.pen = R.pen + rally.PENALTY
  R.offAt, R.offShown, R.back = nil, false, 0
  say("BACK ON THE ROAD", hud.WARN, "10 seconds are added", 3)
  log(("back on the road %d m into %s"):format(floor(s), tostring(R.st.id)))
  R.tenth = -1
end

local function runFrame(now, ticks)
  local R = RUN
  local car = R.car
  local pos = N("ENTITY::GET_ENTITY_COORDS", car, true)
  local v = N("ENTITY::GET_ENTITY_SPEED", car)
  local px, py = pos.x, pos.y

  -- moved by something that was not driving: the run can't count
  local mx, my = px - R.x, py - R.y
  local allow = 6 + ((v > R.v and v or R.v) + 15) * (now - R.prevT) * 0.0015
  if mx * mx + my * my > allow * allow then
    -- (for the log: what was seen, so that a run ended here can be explained afterwards)
    log(("the car moved %.0f m in %d ms, at %.0f km/h (%.0f the frame before), %d m into %s"):format(
      sqrt(mx * mx + my * my), now - R.prevT, v * 3.6, R.v * 3.6, floor(R.cur.s), tostring(R.st.id)))
    return endRun("the car was moved, so the run does not count")
  end
  -- how fast the car is gathering or losing speed, evened out over a third of a second (for when a note is called)
  local dtm = now - R.prevT
  if dtm > 0 then
    local a = (v - R.v) * 1000 / dtm
    if a > 15 then a = 15 elseif a < -15 then a = -15 end
    R.acc = R.acc + (a - R.acc) * (dtm < 300 and dtm / 300 or 1)
  end
  R.x, R.y, R.v = px, py, v
  if R.grip then world.gripTick(R.grip, car, dtm, px, py, v) end

  local s, on = stage.advance(R.st, R.cur, px, py)
  if on and s >= R.nextAt then
    marks(now, s)
    if S.state ~= "run" then return end
  end
  R.prevS, R.prevT = s, now

  if on then
    if R.offAt then
      R.offAt = nil
      if R.offShown then R.offShown = false unsay() end
    end
  else
    if not R.offAt then
      R.offAt = now
    elseif not R.offShown and now - R.offAt > 1500 then
      R.offShown = true
      say("OFF THE ROUTE", hud.BAD, R.mode == "rally"
        and "Drive back to the road, or hold " .. RESET_TEXT .. " to be put back (+10 s)"
        or "Drive back to the road, or hold " .. RESET_TEXT .. " to start again")
    end
  end

  if cfg.notes and notes.update(R.caller, s, v, LEADS[cfg.call_lead], R.acc) then
    if cfg.hud ~= 3 then hud.strip(R.caller.shown) end
    readCalls(R.caller)
  end

  local tenth = (now - R.t0) // 100
  if tenth ~= R.tenth then
    R.tenth = tenth
    if R.splitUntil and ticks > R.splitUntil then R.splitUntil = nil restLine(R) end
    if R.lampsOff and ticks > R.lampsOff then R.lampsOff = nil hud.lamps(nil) end
    clockPanel(now)
    -- twice a second: the wrong way?
    if tenth % 5 == 0 then
      if on and v > 3 and s < R.checkS - 4 then R.back = R.back + 1 else R.back = 0 end
      R.checkS = s
      if R.back >= 3 and not R.wrong then
        R.wrong = true
        say("WRONG WAY", hud.BAD)
      elseif R.wrong and R.back == 0 then
        R.wrong = false
        unsay()
      end
    end
    -- once a second: still in the car?
    if tenth % 10 == 0 then
      world.clockTick()
      local ped = N("PLAYER::PLAYER_PED_ID")
      if not ped or N("PED::GET_VEHICLE_PED_IS_USING", ped, false) ~= car then
        R.outAt = R.outAt or now
        if now - R.outAt > 10000 then return endRun("you left the car") end
        say("GET BACK IN THE CAR", hud.WARN)
      elseif R.outAt then
        R.outAt = nil
        unsay()
      end
    end
  end
end

local function anyDown()
  local p = C.pad()
  if not p then return false end
  for _, b in ipairs({"a", "b", "x", "y", "up", "down", "left", "right"}) do if p[b] == true then return true end end
  return false
end

local function doneFrame(ticks)
  local R = RUN
  if ticks - R.doneAt > 60000 and not C.menuOpen then return leaveStage() end
  if R.menuShown or not cfg.auto_menu or C.menuOpen then return end
  if N("ENTITY::GET_ENTITY_SPEED", R.car) < 1 then
    R.stopAt = R.stopAt or ticks
    -- (not under a thumb that is still on a button the menu is worked with: that press would pick a row)
    if anyDown() then R.stopAt = ticks
    elseif ticks - R.stopAt > 700 and menu.open("rally_result") then
      R.menuShown = true
      R.card.foot = nil
      hud.card(R.card)
    end
  else
    R.stopAt = nil
  end
end

local function setup()
  hud.setup({scale = cfg.hud_scale, clock_x = cfg.clock_x, clock_y = cfg.clock_y, notes_x = cfg.notes_x,
             notes_y = cfg.notes_y, layers = HAS.layers, screen = C.HAS.screen and {C.screen()} or nil,
             look = cfg.look, outline = cfg.hud_outline})
  S.scale = cfg.hud_scale
end

local FAR_START = 2500  -- metres

-- A stage is begun. entry: a course of the catalog. o: {reverse, mode = "attack" | "rally", weather = id, time = id,
-- road = id, drive, single (one stage against the field)}.
-- Gives true, or false and why not.
local function beginStage(entry, o)
  local car = driving()
  if not car then return false, GET_IN end
  local text = readStage(entry)
  if not text then return false, entry.name .. " is not recorded yet" end
  local raw, why = stage.parse(text)
  if not raw then return false, entry.file .. ": " .. why end
  raw.id = entry.id
  if not entry.custom or type(raw.name) ~= "string" then raw.name = entry.name end
  local st, why2 = stage.prepare(raw, {reverse = o.reverse, order = cfg.call_order})
  if not st then return false, entry.file .. ": " .. why2 end
  for _, w in ipairs(st.note_warnings) do log(entry.file .. ": " .. w) end

  if RUN then leaveStage(true) end
  if st.rot_warning then log(entry.file .. ": " .. st.rot_warning) end
  if not st.yaw_documented then
    log(entry.file .. ": the game writes a car's facing another way than ViceHook's pages say; the file's own is used")
  end
  local name, key = carName(car)
  RUN = {
    st = st, entry = entry, mode = o.mode, car = car, car_name = name, car_key = key,
    caller = notes.caller(st.notes), pen = 0, splits = {}, splitNo = 1, trace = {}, traceAt = 100, acc = 0.0,
    weather = o.weather or "keep", time = o.time or "keep", road = o.road or "keep",
    places = o.mode == "rally" and 1 or 3, ss = o.ss, of = o.of, single = o.single == true,
  }
  RUN.title = clockTitle(RUN)
  log(("%s%s, %s: to the start"):format(tostring(st.id), st.reverse and " reverse" or "", tostring(o.mode)))
  if cfg.map_dots and HAS.marker then
    RUN.cps, RUN.cpNo = {}, 1
    for i, c in ipairs(st.checks) do RUN.cps[i] = c end
    RUN.cps[#RUN.cps + 1] = st.finish
  end
  RUN.shape, RUN.marks = hud.shape(st.X, st.Y, st.finish), {}  -- the outline and where the splits are, for the display
  for i, s in ipairs(st.splits) do RUN.marks[i] = s / st.finish end
  setup()
  if RUN.weather == "random" then
    RUN.weather = rally.WEATHER[math.random(2, #rally.WEATHER)].id
  end
  if RUN.time == "random" then RUN.time = rally.TIMES[math.random(2, #rally.TIMES)].id end
  if RUN.road == "random" then RUN.road = rally.ROADS[math.random(2, #rally.ROADS)].id end
  if RUN.road ~= "keep" then log("road: " .. RUN.road) end
  if RUN.weather ~= "keep" then
    local okW, err = pcall(weatherSet, RUN.weather)
    if not okW then log("the weather could not be set: " .. tostring(err)) end
  elseif o.mode ~= "rally" or o.single then
    weatherBack()
  end
  world.clockSet(RUN.time)
  world.rainStart(rally.ROAD_BY_ID[RUN.road], rally.WEATHER_BY_ID[RUN.weather])
  if o.repair then repair(car) end
  -- driving to the start is for a start that is near: from further off than FAR_START the car is put on the line
  local drive = o.drive
  if drive then
    local okP, pos = pcall(N, "ENTITY::GET_ENTITY_COORDS", car, true)
    if okP and type(pos) == "table" then
      local dx, dy = pos.x - st.start.x, pos.y - st.start.y
      if dx * dx + dy * dy > FAR_START * FAR_START then drive = false end
    end
  end
  if drive then
    setState("travel")
    if HAS.marker then
      local okM, id = pcall(vh.marker_add, {x = st.start.x, y = st.start.y, z = st.start.z}, "objective")
      S.marker = okM and id or nil
    end
    say("DRIVE TO THE START", hud.WHITE, "It is marked on the map. Stop on the line, facing along the stage.", 7)
  else
    place()
  end
  return true
end

-- ---- a rally ----------------------------------------------------------------------------------------------------

rallySave = function()
  if RALLY and not RALLY.single then vh.store.set("rally_on", RALLY) else vh.store.delete("rally_on") end
end

local function levelOf(i) return rally.LEVELS[clamp(tonumber(i) or 2, 1, #rally.LEVELS)] end

-- The stages run so far with the rivals' times on each, for the classifications.
local function rallyRun(Ra)
  local out = {}
  for k, d in ipairs(Ra.done) do
    out[k] = {times = rally.stage_times(Ra.seed, k, d.ref, levelOf(Ra.level), d.slow), yours = d.yours}
  end
  return out
end

local function champSave()
  if CHAMP then vh.store.set("rally_season", CHAMP) else vh.store.delete("rally_season") end
end

local function rallyFinish()
  local Ra = RALLY
  Ra.finished = true
  local got, final = rally.points(rallyRun(Ra))
  for _, r in ipairs(final) do
    if r.you then Ra.pos, Ra.total = r.pos, r.time end
  end
  if Ra.champ and CHAMP and not CHAMP.finished then
    CHAMP.you = (CHAMP.you or 0) + got.you
    for d = 1, #rally.DRIVERS do CHAMP.rivals[d] = (CHAMP.rivals[d] or 0) + got[d] end
    CHAMP.results[#CHAMP.results + 1] = {id = Ra.id, name = Ra.name, pos = Ra.pos, points = got.you}
    CHAMP.round = CHAMP.round + 1
    if CHAMP.round > #CHAMP.rounds then CHAMP.finished = true end
    Ra.points = got.you
    champSave()
  end
  worldBack()
  emit("rally", {id = Ra.id, position = Ra.pos, time = Ra.total, points = Ra.points})
end

-- The stage that was on is entered in the rally: with its time, or as not finished. Gives where that leaves you.
rallyStageDone = function(total, retired)
  local Ra, R = RALLY, RUN
  local k = Ra.idx
  local ref, slow = R.ref, R.slow
  if not ref then  -- (given up before the lights went green)
    ref = referenceFor(R.st, "")
    slow = rally.slow(R.weather, R.road, R.time)
  end
  local times = rally.stage_times(Ra.seed, k, ref, levelOf(Ra.level), slow)
  local yours = retired and rally.retired_time(times) or total
  Ra.done[k] = {yours = yours, ref = ref, slow = slow, retired = retired or nil, weather = R.weather,
                course = R.st.id, reverse = R.st.reverse or nil}
  Ra.idx = k + 1
  local info = {yours = yours, field = #times + 1}
  for _, r in ipairs(rally.stage_table(times, yours)) do
    if r.you then info.stage_pos, info.stage_gap = r.pos, r.gap end
  end
  for _, r in ipairs(rally.overall(rallyRun(Ra))) do
    if r.you then info.pos, info.gap = r.pos, r.gap end
  end
  if Ra.idx > #Ra.stages then rallyFinish() end
  rallySave()
  return info
end

-- single: one stage against the field (the menu's "Stage"). It takes its weather from the stage's own setting, is
-- not kept in the store and is gone when the stage is left.
local function rallyStart(def, champ, single)
  if #def.stages == 0 then return false, "none of its stages is recorded yet" end
  local seed = (os and os.time and os.time() or vh.ticks()) % 2000000000
  if champ and CHAMP then seed = (CHAMP.seed + CHAMP.round * 7919) % 2000000000 end
  local Ra = {id = def.id, name = def.name, seed = seed, level = champ and CHAMP and CHAMP.level or cfg.level,
              champ = champ == true, stages = def.stages, idx = 1, done = {}, single = single == true or nil}
  local mode = single and "keep" or cfg.weather_rally
  if mode == "forecast" then
    Ra.weather = rally.forecast(seed, #def.stages)
  elseif mode ~= "keep" and rally.WEATHER_BY_ID[mode] then
    Ra.weather = {}
    for i = 1, #def.stages do Ra.weather[i] = mode end
  end
  if not single then
    local function each(id)
      local out = {}
      for i = 1, #def.stages do out[i] = id end
      return out
    end
    Ra.time = cfg.time_rally == "day" and rally.day(#def.stages) or each(cfg.time_rally)
    Ra.road = cfg.road_rally == "random" and rally.roads(seed, #def.stages) or each(cfg.road_rally)
  end
  RALLY = Ra
  rallySave()
  return true
end

local function rallyNext(again)
  local Ra = RALLY
  if not Ra or Ra.finished then return false, "no rally is on" end
  local s = Ra.stages[Ra.idx]
  local e = s and catalog().by_id[s.course]
  if not e or not e.recorded then return false, "the stage's file is not there any more" end
  -- A rally begins with a whole car and a service makes it whole again; between those the damage is carried from
  -- stage to stage. A stage that is started again (where the settings allow that) starts whole, as any stage
  -- started again does.
  local service = not Ra.single and not again and (s.service or Ra.idx == 1) and cfg.repair_service
  local o = {reverse = s.reverse, mode = "rally", ss = Ra.idx, of = #Ra.stages}
  if Ra.single then
    o.single, o.drive = true, cfg.drive_attack
    o.weather, o.time, o.road = cfg.weather_attack, cfg.time_attack, cfg.road_attack
    o.repair = cfg.repair_start
  else
    o.weather, o.drive = Ra.weather and Ra.weather[Ra.idx], cfg.drive_rally
    o.time, o.road = Ra.time and Ra.time[Ra.idx], Ra.road and Ra.road[Ra.idx]
    o.repair = service or (again and cfg.repair_start)
  end
  local ok, why = beginStage(e, o)
  if ok and service then
    note(s.service and "Service: the car is repaired" or "The rally starts with the car repaired")
  end
  return ok, why
end

-- A rally that is given up: the stages left count as not finished, so a championship round still gives its points.
local function rallyAbandon()
  local Ra = RALLY
  if not Ra then return end
  if RUN then leaveStage() end
  if Ra.champ and not Ra.finished then
    for k = Ra.idx, #Ra.stages do
      local e = catalog().by_id[Ra.stages[k].course]
      local ref = 120.0
      if e and e.recorded then
        local raw = stage.parse(readStage(e) or "")
        local st = raw and stage.prepare(raw, {reverse = Ra.stages[k].reverse})
        if st then ref = referenceFor(st, "") end
      end
      local times = rally.stage_times(Ra.seed, k, ref, levelOf(Ra.level), 1.0)
      Ra.done[k] = {yours = rally.retired_time(times), ref = ref, slow = 1.0, retired = true}
    end
    Ra.idx = #Ra.stages + 1
    rallyFinish()
  end
  RALLY = nil
  rallySave()
  worldBack()
end

-- The season's rounds that can be run (the rallies of courses.lua's championship that have a stage, and the rally
-- of your own spots), and how many stages they have together.
local function champRounds()
  local have = {}
  for _, r in ipairs(rallyList()) do if #r.stages > 0 then have[r.id] = #r.stages end end
  local rounds, stages = {}, 0
  for _, id in ipairs(COURSES.championship.rounds) do
    if have[id] then rounds[#rounds + 1] = id stages = stages + have[id] end
  end
  if have.custom then rounds[#rounds + 1] = "custom" stages = stages + have.custom end
  return rounds, stages
end

local function champStart()
  local rounds = champRounds()
  if #rounds == 0 then return false, "no rally has a stage yet" end
  CHAMP = {seed = (os and os.time and os.time() or vh.ticks()) % 2000000000, level = cfg.level, rounds = rounds,
           round = 1, you = 0, rivals = {}, results = {}}
  for d = 1, #rally.DRIVERS do CHAMP.rivals[d] = 0 end
  champSave()
  return true
end

local function champTable()
  local totals = {you = CHAMP.you or 0}
  for d = 1, #rally.DRIVERS do totals[d] = CHAMP.rivals[d] or 0 end
  return rally.table(totals)
end

-- ---- the recorder -----------------------------------------------------------------------------------------------

local function recPanel()
  local R = REC
  hud.clock({title = "RECORDING  " .. R.entry.name, time = ("%d m"):format(floor(R.dist)),
             line = R.n .. " points", right = RESET_TEXT .. ": finish", color = hud.BAD, right_color = hud.DIM})
end

local function recStart(entry)
  local car = driving()
  if not car then return false, GET_IN end
  if RUN then leaveStage() end
  local pos = N("ENTITY::GET_ENTITY_COORDS", car, true)
  local rot = N("ENTITY::GET_ENTITY_ROTATION", car, 2)
  REC = {entry = entry, car = car, X = {pos.x}, Y = {pos.y}, Z = {pos.z}, n = 1, dist = 0.0,
         start_rot = {x = rot.x, y = rot.y, z = rot.z}, t0 = gameMs(), shown = 0, car_name = carName(car)}
  setup()
  recPanel()
  setState("rec")
  say("RECORDING", hud.BAD, "Drive the course down the middle of the road. A lap: stop where you started.", 6)
  return true
end

local function recStop()
  REC = nil
  hud.clear()
  S.msgUntil = nil
  setState("idle")
end

local function recFinish()
  local R = REC
  local okPos, pos = pcall(N, "ENTITY::GET_ENTITY_COORDS", R.car, true)
  local okRot, rot = pcall(N, "ENTITY::GET_ENTITY_ROTATION", R.car, 2)
  if okPos and type(pos) == "table" then
    local dx, dy = pos.x - R.X[R.n], pos.y - R.Y[R.n]
    if dx * dx + dy * dy > 0.25 then
      R.n = R.n + 1
      R.X[R.n], R.Y[R.n], R.Z[R.n] = pos.x, pos.y, pos.z
    end
  end
  local text, info = stage.compose({
    id = R.entry.id, name = R.entry.name, X = R.X, Y = R.Y, Z = R.Z, start_rot = R.start_rot,
    end_rot = okRot and type(rot) == "table" and {x = rot.x, y = rot.y, z = rot.z} or nil,
    car = R.car_name, driven = (gameMs() - R.t0) / 1000, date = os and os.date and os.date("%Y-%m-%d") or nil,
  })
  if not text then
    note("Nothing was saved: " .. tostring(info))
    return recStop()
  end
  local told = ("%s is saved: %s, %d notes drafted%s"):format(R.entry.name, km(info.length), info.notes,
    info.loop and ", a lap" or "")
  local okW, err = pcall(vh.write_file, R.entry.file, text)
  if not okW then
    note("The stage could not be saved: " .. tostring(err))
    return recStop()
  end
  note(told)
  emit("recorded", {id = R.entry.id, length = floor(info.length), loop = info.loop})
  CAT.ready = false
  recStop()
end

local function recFrame()
  local R = REC
  local pos = N("ENTITY::GET_ENTITY_COORDS", R.car, true)
  local dx, dy = pos.x - R.X[R.n], pos.y - R.Y[R.n]
  local d2 = dx * dx + dy * dy
  if d2 < 25 then return end
  if d2 > 60 * 60 then  -- (the car was moved: what is recorded up to here is all there is)
    note("The car jumped, so the recording ends here")
    return recFinish()
  end
  R.n = R.n + 1
  R.X[R.n], R.Y[R.n], R.Z[R.n] = pos.x, pos.y, pos.z
  R.dist = R.dist + sqrt(d2)
  if R.n - R.shown >= 4 then
    R.shown = R.n
    recPanel()
  end
  if R.n >= 12000 then recFinish() end
end

-- ---- the menu's pages ------------------------------------------------------------------------------------------

-- Drawn in the one menu (menu.lua), which has the cursor, the way back and the line at the foot. The page a row leads
-- to is asked for with goPage; "close" shuts the menu.
local PAGES = {}
local row = menu.row
local at  -- the page being drawn
local function full(name) return name == "main" and "rally" or "rally_" .. name end
local function goPage(name)
  if name == "close" then menu.close() else menu.go(full(name)) end
end
local function page(name, title, parent, draw, status)
  local up
  if type(parent) == "function" then up = function() return full(parent()) end else up = parent and full(parent) end
  PAGES[full(name)] = {title = title, up = up, status = status, draw = function()
    at = name
    draw()
  end}
end

-- What each row does, for the line at the foot: by how its label begins (the longest beginning that fits).
local TIPS = {
  {"Stage", "One run of one stage against the field's times"},
  {"Championship", "Rallies of several stages, and a season of them"},
  {"Carry on", "Closes this menu and back to driving"},
  {"Time attack", "A stage as often as you like, against your own best"},
  {"Record your own stage", "Drive a road once: the mod works out the corners"},
  {"Rally settings", "The display, the pace notes, the start and the rivals"},
  {"Help", "The buttons and how the notes read"},
  {"Close the rally", "The rally is over: its result is kept"},
  {"Done", "Back to the page before"},
  {"Start the stage again", "The car goes back to the start line"},
  {"Start round", "The next rally of the season"},
  {"Start", "The lights go when the car stands still at the start"},
  {"Weather", "The game's own weather. Given back after the stage"},
  {"Time of day", "The clock stands still in the stage. Given back after"},
  {"Road", "Whatever the weather. Damp, wet, soaked: ever less grip"},
  {"Direction", "The stage as it was recorded, or driven the other way"},
  {"Rivals", "How fast they are: Clubman, National or World"},
  {"Drive to", "Drive to the start yourself. Off: put straight there"},
  {"Put me on the start line", "The car is put on the start, facing along the stage"},
  {"Put me back on the road", "The car is put back on the line. Ten seconds are added"},
  {"Leave the stage", "The run ends and nothing of it is kept"},
  {"Retire from this stage", "The stage counts as not finished: a slow time is given"},
  {"Not now", "The stage waits: back to the rally's page"},
  {"Result", "The time, the splits and the place of the last run"},
  {"Rally result", "Every stage's time and the final order"},
  {"Rally:", "The rally that is on: its stages and the order so far"},
  {"Standings", "Who leads, and by how much"},
  {"The field's times", "Every driver's time on this stage"},
  {"The season", "The championship's rounds and its points"},
  {"Round", "This round's stages"},
  {"Next", "On to the next stage"},
  {"To the rally", "Back to the rally's page"},
  {"Another stage", "Back to the list of stages"},
  {"Run it again", "The same stage, the same way"},
  {"Run it the other way", "The same stage from its finish to its start"},
  {"Abandon the rally", "The rally ends here, its other stages not finished"},
  {"Finish and save", "The recording ends here and becomes a stage"},
  {"Throw the recording away", "Nothing of the recording is kept"},
  {"Read the stage files again", "Looks in the mod's folder for new or changed stages"},
  {"Display size", "How big the clock and the notes are drawn"},
  {"Display", "Shown in a stage: the clock, the notes, or neither"},
  {"Pace notes and voice", "The calls, the co-driver's voice, the headset"},
  {"Race rules", "Start lights, rival times, restarts, repairs"},
  {"Pace notes", "The corners ahead, called before you reach them"},
  {"Minimap dots", "The next two checkpoints, as dots on the minimap"},
  {"Notes called early", "How far ahead a note is called: 1 late, 5 early"},
  {"A corner is called", "Direction first, or the number first"},
  {"Co-driver's voice", "The notes are spoken as well as shown"},
  {"Headset sound", "The co-driver as heard in a helmet. Off: as recorded"},
  {"Start lights", "How many seconds the lights count before the start"},
  {"Rival times", "How fast they are set: your best, or the stage's"},
  {"A rally's service", "The car is repaired where a rally has a service"},
  {"Rally stages can be started again", "Off is the real thing: one try at each stage"},
  {"Repair the car", "Stage and Time attack: whole at every start"},
  {"Open the menu", "The menu opens by itself once the car has stopped"},
}

-- What is said of a row no line above is for, by its page: the rows of a list (stages, rallies, weathers).
local PAGE_TIPS = {
  stages = "Pick the stage: its conditions and Start come next",
  attack = "Pick the stage: its conditions and Start come next",
  champ = "Pick the rally: its stages and Start come next",
  record = "Drive the course once: it is kept as this stage",
}
local function tipFor(text)
  local says, long = nil, 0
  for _, t in ipairs(TIPS) do
    if #t[1] > long and text:sub(1, #t[1]) == t[1] then says, long = t[2], #t[1] end
  end
  return says or PAGE_TIPS[at] or ""
end
local ui = {
  label = row.label,
  button = function(text, value) return row.button(text, tipFor(text), value) end,
  page = function(name, text, value) row.page(full(name), text, tipFor(text), value) end,
  sure = function(id, text, warn, value) return row.sure(id, text, tipFor(text), warn, value) end,
  checkbox = function(text, on) return row.check(text, on, tipFor(text)) end,
  slider = function(text, v, lo, hi, step, unit) return (row.slide(text, v, lo, hi, step, tipFor(text), unit)) end,
  pick = function(text, names, was) return row.pick(text, names, was, tipFor(text)) end,
}
local separator = row.line

local function startAttack(entry, reverse)
  local ok, why = beginStage(entry, {reverse = reverse, mode = "attack",
                                     weather = cfg.weather_attack, time = cfg.time_attack,
                                     road = cfg.road_attack, drive = cfg.drive_attack, repair = cfg.repair_start})
  if ok then goPage("close") else note(why) end
end

-- The menu's "Stage": one stage against the field's times. A rally of one stage that is not kept.
local function startSingle(entry, reverse, again)
  if RALLY and not RALLY.single then return note("Finish or abandon the rally that is on first") end
  if not driving() then return note(GET_IN) end
  local ok, why = rallyStart({id = "single", name = entry.name,
                              stages = {{course = entry.id, reverse = reverse == true}}}, false, true)
  if ok then ok, why = rallyNext(again) end
  if ok then
    goPage("close")
  else
    if RALLY and RALLY.single then RALLY = nil end
    note(why)
  end
end

local function restartStage()
  local R = RUN
  if not R then return end
  if R.single then return startSingle(R.entry, R.st.reverse, true) end
  if R.mode == "rally" then
    if not (cfg.restarts and RALLY and not RALLY.finished and S.state ~= "done") then return end
    local ok, why = rallyNext(true)
    if not ok then note(why) end
    return
  end
  local ok, why = beginStage(R.entry, {reverse = R.st.reverse, mode = "attack",
                                       weather = cfg.weather_attack, time = cfg.time_attack,
                                     road = cfg.road_attack, drive = false, repair = cfg.repair_start})
  if not ok then note(why) end
end

local function stageTitle() return C.locked and (S.state == "rec" and "Recording" or "Stage") or "Rally" end
-- The line under a stage's title: which one, and that the clock runs
local function stageLine()
  if S.state == "rec" then return ("%s: %d m so far"):format(REC.entry.name, floor(REC.dist)) end
  if C.locked and RUN then return RUN.title .. (S.state == "run" and ": the clock is running" or "") end
end

-- The switch between the voice as recorded and as heard through a headset. A few words are said at each change, to
-- hear the difference; not in a stage, where they would be taken for a corner: there the next call has the new sound.
local function headsetSwitch()
  if not (VOICE.headset and cfg.voice) then return end
  local on = ui.checkbox("Headset sound", cfg.voice_headset)
  if on == cfg.voice_headset then return end
  keep("voice_headset", on)
  if C.locked then return end
  voiceStop()
  if cfg.call_order == "number" then voiceSay({"4-left", "into", "3-right", "tightens"})
  else voiceSay({"left-4", "into", "right-3", "tightens"}) end
end

page("main", stageTitle, nil, function()
  local st = S.state
  if st == "rec" then
    if ui.button("Carry on") then goPage("close") end
    if ui.button("Finish and save") then recFinish() goPage("close") end
    if ui.sure("throw", "Throw the recording away", "What you drove is lost") then recStop() goPage("close") end
    return
  end
  if RUN and st ~= "done" then
    local R = RUN
    if C.locked then
      if ui.button("Carry on") then goPage("close") end
    else
      ui.label(R.title, hud.WHITE)
    end
    if st == "travel" then
      if ui.button("Put me on the start line") then place() goPage("close") end
    end
    if st == "run" and R.mode == "rally" then
      if ui.button("Put me back on the road", "+10 s") then resetToRoad() goPage("close") end
    end
    local alone = R.mode ~= "rally" or R.single
    if alone or cfg.restarts then
      if ui.sure("again", "Start the stage again", "This run is lost") then restartStage() goPage("close") end
    end
    if alone then
      if ui.sure("leave", "Leave the stage", "This run is lost") then leaveStage() end
    elseif st == "run" then
      if ui.sure("retire", "Retire from this stage", "It counts as not finished: a slow time") then
        endRun("you retired from the stage")
      end
    elseif ui.button("Not now: back to the rally") then
      leaveStage()
    end
    if C.locked then
      menu.cameraRow()
      return headsetSwitch()
    end
    separator()
  end
  if RUN and st == "done" then ui.page("result", "Result") end
  local rallyOn = RALLY and not RALLY.single
  if rallyOn then
    if RALLY.finished then ui.page("rally", "Rally result") else ui.page("rally", "This rally", RALLY.name) end
  else
    ui.page("stages", "Stage")
  end
  ui.page("champ", "Championship")
  if not rallyOn then ui.page("attack", "Time attack") end
  if not RUN then ui.page("record", "Record your own stage") end
  ui.page("settings", "Rally settings")
  ui.page("help", "Help")
end, stageLine)

-- What stands beside a stage's name: your best time, else how long it is
local function entryValue(e)
  local best = bestOf(e.id, false, "")
  return best and rally.clock(best.t, 3) or km(e.info.length) .. (e.info.loop and ", lap" or "")
end

-- The stages there are, to pick one: for "Stage" (mode "stage") and for "Time attack" (mode "attack").
local function listPage(mode)
  local cat = catalog()
  local any = false
  for _, area in ipairs(cat.areas) do
    local shown = false
    for _, e in ipairs(area.entries) do
      if e.recorded or not e.custom then
        if not shown then ui.label(area.name) shown = true end
        if e.recorded then
          any = true
          if row.page(full("stage"), e.name, PAGE_TIPS[at], entryValue(e)) then
            S.sel, S.selRev, S.mode = e, false, mode
          end
        else
          ui.label(e.name, hud.DIM, e.err or "not recorded yet")
        end
      end
    end
  end
  if not any then ui.label("No stage is there: record one first", hud.WARN) end
end

page("stages", "Pick a stage", "main", function() listPage("stage") end)
page("attack", "Time attack", "main", function() listPage("attack") end)

local function listOf() return S.mode == "stage" and "stages" or "attack" end

local DIRECTIONS = {"As recorded", "Reverse"}
local FIELD = {}
for i, l in ipairs(rally.LEVELS) do FIELD[i] = l.name end
-- One of a stage's conditions, on one row. KEY: the setting; LIST: what there is, "as it is" first; ID, NAME: what the
-- setting can be besides (LAST: after "as it is")
local function condPick(label, key, list, id, name, last)
  local ids, names, was = {}, {}, 1
  local function add(i, n)
    ids[#ids + 1], names[#names + 1] = i, n
    if cfg[key] == i then was = #ids end
  end
  if not last then add(id, name) end
  add("keep", "As it is")
  if last then add(id, name) end
  for i = 2, #list do add(list[i].id, list[i].name) end
  local new = ui.pick(label, names, was)
  if new then keep(key, ids[new]) end
end
local function fieldPick()
  local new = ui.pick("Rivals", FIELD, clamp(cfg.level, 1, #FIELD))
  if new then keep("level", new) end
end

-- A stage that was picked: Start, and how it is to be driven.
page("stage", "Start", listOf, function()
  local e = S.sel
  if not e or not e.recorded then return goPage(listOf()) end
  local single = S.mode == "stage"
  local side = {{"Layout", e.info.loop and "A lap" or "Point to point"},
                {"Direction", S.selRev and "Reverse" or "As recorded"}}
  local dry = records()[recordKey(e.id, S.selRev, "")]
  if type(dry) == "table" and type(dry.best) == "table" then
    side[#side + 1] = {"Best", rally.clock(dry.best.t, 3), hud.GOOD}
  end
  S.side = ({title = e.name, tag = km(e.info.length), map = e.shape, reverse = S.selRev, rows = side,
            foot = e.area and e.area.name})
  if ui.button("Start", single and "against the field" or "against your best") then
    if single then startSingle(e, S.selRev) else startAttack(e, S.selRev) end
  end
  condPick("Time of day", "time_attack", rally.TIMES, "random", "Random", true)
  condPick("Weather", "weather_attack", rally.WEATHER, "random", "Random", true)
  condPick("Road", "road_attack", rally.ROADS, "random", "Random", true)
  local way = ui.pick("Direction", DIRECTIONS, S.selRev and 2 or 1)
  if way then S.selRev = way == 2 end
  if single then fieldPick() end
  keep("drive_attack", ui.checkbox("Drive to the start myself", cfg.drive_attack))
  for _, cond in ipairs(CONDS) do
    local r = records()[recordKey(e.id, S.selRev, cond[1])]
    if type(r) == "table" and type(r.best) == "table" then
      ui.label(("Best%s, %s"):format(cond[2], tostring(r.best.car or "car")), nil,
        rally.clock(r.best.t, 3))
      if S.state == "idle" then
        local car = driving()
        local _, key = carName(car)
        local mine = car and type(r.cars) == "table" and r.cars[key]
        if type(mine) == "table" and mine.t ~= r.best.t then
          ui.label("In this car", hud.DIM, rally.clock(mine.t, 3))
        end
      end
    end
  end
end, function()
  local e = S.sel
  return e and e.recorded and e.name .. ", " .. km(e.info.length) .. (e.info.loop and ", a lap" or "") or nil
end)

local function stageName(s)
  local e = catalog().by_id[s.course]
  return (e and e.name or s.course) .. (s.reverse and " (reverse)" or "")
end

local function rallyDef(list, id)
  for _, r in ipairs(list) do
    if r.id == id then return r end
  end
end

-- A rally or the season that was picked: its conditions, and Start.
page("event", "Rally start", "champ", function()
  local ev = S.event
  if not ev or (RALLY and not RALLY.single) or (ev.season and CHAMP) then return goPage("champ") end
  local list = rallyList()
  local rounds = ev.season and champRounds() or nil
  local r = rallyDef(list, ev.season and rounds[1] or ev.rally)
  if not r or #r.stages == 0 then return goPage("champ") end
  if ev.season then
    ui.label(COURSES.championship.name or "Championship", hud.WHITE, #rounds .. " rallies")
  else
    ui.label(r.name, hud.WHITE, ("%d stage%s"):format(#r.stages, #r.stages == 1 and "" or "s"))
  end
  if ui.button("Start") then
    if not driving() then
      note(GET_IN)
    else
      if RALLY then RALLY = nil end  -- (a single stage that was left on the result)
      local ok, why = true, nil
      if ev.season then ok, why = champStart() end
      if ok then ok, why = rallyStart(r, ev.season == true) end
      if ok then ok, why = rallyNext() end
      if ok then goPage("close") else note(why) end
    end
  end
  condPick("Time of day", "time_rally", rally.TIMES, "day", "Morning to night", true)
  condPick("Weather", "weather_rally", rally.WEATHER, "forecast", "Forecast")
  condPick("Road", "road_rally", rally.ROADS, "random", "Changing", true)
  fieldPick()
  keep("drive_rally", ui.checkbox("Drive to each start myself", cfg.drive_rally))
  if ev.season then
    for i, id in ipairs(rounds) do
      local rr = rallyDef(list, id)
      ui.label(("Round %d  %s"):format(i, rr.name), hud.DIM,
        ("%d stage%s"):format(#rr.stages, #rr.stages == 1 and "" or "s"))
    end
  else
    for k, sk in ipairs(r.stages) do
      ui.label(("SS%d  %s"):format(k, stageName(sk)), hud.DIM, sk.service and "after service" or nil)
    end
  end
end)

local function standingsRows(rows, places, limit)
  for i, r in ipairs(rows) do
    if i <= limit or r.you then
      ui.label(("%d  %s"):format(r.pos, r.name), r.you and hud.GOOD or nil, r.points and tostring(r.points) or
        r.gap > 0 and rally.gap(r.gap, places) or rally.clock(r.time, places))
    end
  end
end

page("rally", "This rally", "main", function()
  local Ra = RALLY
  if not Ra or Ra.single then return goPage("main") end
  ui.label(Ra.name, hud.WHITE, levelOf(Ra.level).name)
  if Ra.champ then ui.label("A round of the championship", hud.DIM) end
  if Ra.finished then
    ui.label(("You finished %s%s"):format(ordinal(Ra.pos or 0),
      Ra.points and (": %d points"):format(Ra.points) or ""), hud.GOOD)
    standingsRows(rally.overall(rallyRun(Ra)), 1, 8)
    if ui.button("Close the rally") then
      RALLY = nil
      rallySave()
      if RUN then leaveStage() end
      goPage(Ra.champ and "champ" or "main")
    end
    return
  end
  local busy = RUN and S.state ~= "done"
  local s = Ra.stages[Ra.idx]
  if not busy then
    if ui.button(("%s SS%d"):format(Ra.idx == 1 and "Start" or "Next:", Ra.idx), stageName(s)) then
      local ok, why = rallyNext()
      if ok then goPage("close") else note(why) end
    end
    local time, road = rally.TIME_BY_ID[Ra.time and Ra.time[Ra.idx]], rally.ROAD_BY_ID[Ra.road and Ra.road[Ra.idx]]
    if time and time.h then ui.label("Time of day", hud.DIM, time.name) end
    if road and road.key then ui.label("Road", hud.DIM, road.name) end
    if s.service then
      ui.label("Service before this stage" .. (cfg.repair_service and ": the car is repaired" or ""), hud.DIM)
    end
  end
  for k = 1, #Ra.stages do
    local d = Ra.done[k]
    local sk = Ra.stages[k]
    local wk = Ra.weather and Ra.weather[k]
    local value = wk and weatherName(wk) or nil
    if d then value = d.retired and "not finished" or rally.clock(d.yours, 1) end
    ui.label(("SS%d  %s"):format(k, stageName(sk)), k == Ra.idx and hud.WHITE or hud.DIM, value)
  end
  if #Ra.done > 0 then ui.page("standings", "Standings") end
  if ui.sure("abandon", "Abandon the rally", "The rest counts as not finished") then
    local champ = Ra.champ
    rallyAbandon()
    goPage(champ and "champ" or "main")
  end
end)

local function standingsBack() return RALLY and RALLY.single and "result" or "rally" end

page("standings", "Standings", standingsBack, function()
  local Ra = RALLY
  if not Ra or #Ra.done == 0 then return goPage(Ra and Ra.single and "main" or "rally") end
  local run = rallyRun(Ra)
  local last = run[#run]
  if Ra.single then
    ui.label(stageName(Ra.stages[1]), hud.WHITE, levelOf(Ra.level).name)
    standingsRows(rally.stage_table(last.times, last.yours), 1, 12)
  else
    ui.label(("After SS%d of %d"):format(#run, #Ra.stages), hud.WHITE)
    standingsRows(rally.overall(run), 1, 8)
    separator()
    ui.label(("SS%d  %s"):format(#run, stageName(Ra.stages[#run])), hud.WHITE)
    standingsRows(rally.stage_table(last.times, last.yours), 1, 5)
  end
end)

page("champ", "Championship", "main", function()
  local Ch = CHAMP
  local list = rallyList()
  if not Ch then
    ui.label(COURSES.championship.name or "Championship", hud.WHITE)
    if RALLY and not RALLY.single then
      ui.label("A rally is on: " .. RALLY.name, hud.WARN)
      ui.page("rally", "To the rally")
    else
      local rounds, stages = champRounds()
      if #rounds > 0 then
        if row.page(full("event"), "The season", tipFor("The season"), ("%d rall%s, %d stages"):format(#rounds,
            #rounds == 1 and "y" or "ies", stages)) then
          S.event = {season = true}
        end
        ui.label("One rally")
        for _, r in ipairs(list) do
          if #r.stages > 0 then
            local value = r.missing > 0 and ("%d, %d to record"):format(#r.stages, r.missing) or
              ("%d stage%s"):format(#r.stages, #r.stages == 1 and "" or "s")
            if row.page(full("event"), r.name, PAGE_TIPS.champ, value) then S.event = {rally = r.id} end
          end
        end
      else
        ui.label("No rally has a stage yet: record one", hud.WARN)
      end
    end
      return
  end
  ui.label(COURSES.championship.name or "Championship", hud.WHITE, levelOf(Ch.level).name)
  if Ch.finished then
    for _, r in ipairs(champTable()) do
      if r.you then
        ui.label(("The season is over: you are %s with %d points"):format(ordinal(r.pos), r.points), hud.GOOD)
      end
    end
  elseif RALLY and RALLY.champ then
    ui.page("rally", ("Round %d of %d"):format(Ch.round, #Ch.rounds), RALLY.name)
  elseif not RALLY or RALLY.single then
    local r = rallyDef(list, Ch.rounds[Ch.round])
    if r and #r.stages > 0 then
      if ui.button(("Start round %d of %d"):format(Ch.round, #Ch.rounds), r.name) then
        if RALLY then RALLY = nil end
        local ok, why = rallyStart(r, true)
        if ok then goPage("rally") else note(why) end
      end
    else
      ui.label("The next round has no stage any more.", hud.WARN)
    end
  else
    ui.label("Finish or abandon the rally that is on first.", hud.WARN)
  end
  for i, res in ipairs(Ch.results) do
    ui.label(("Round %d  %s"):format(i, tostring(res.name)), hud.DIM, ("%s, %d points"):format(ordinal(res.pos or 0),
      res.points or 0))
  end
  separator()
  standingsRows(champTable(), 1, 8)
  if ui.sure("season", Ch.finished and "Start a new season" or "End this season", "This season's points are gone") then
    if RALLY and RALLY.champ then
      if RUN then leaveStage() end
      RALLY = nil
      rallySave()
      worldBack()
    end
    CHAMP = nil
    champSave()
  end
end)

page("result", "Result", "main", function()
  local R = RUN
  if not R or S.state ~= "done" then return goPage("main") end
  ui.label(R.title, hud.WHITE, rally.clock(R.total or 0, R.places))
  if R.mode == "rally" and not R.single then
    if RALLY and not RALLY.finished then
      local s = RALLY.stages[RALLY.idx]
      if ui.button(("Next: SS%d"):format(RALLY.idx), stageName(s)) then
        local ok, why = rallyNext()
        if ok then goPage("close") else note(why) end
      end
    end
    if RALLY and RALLY.finished then ui.page("rally", "Rally result") elseif RALLY then
      ui.page("standings", "Standings")
    end
  else
    if R.single and RALLY and #RALLY.done > 0 then ui.page("standings", "The field's times") end
    if ui.button("Run it again") then restartStage() goPage("close") end
    if ui.button("Run it the other way") then
      if R.single then
        startSingle(R.entry, not R.st.reverse, true)
      else
        local ok, why = beginStage(R.entry, {reverse = not R.st.reverse, mode = "attack",
                                             weather = cfg.weather_attack, time = cfg.time_attack,
                                             road = cfg.road_attack, drive = false,
                                             repair = cfg.repair_start})
        if ok then goPage("close") else note(why) end
      end
    end
    if ui.button("Another stage") then
      S.mode = R.single and "stage" or "attack"
      leaveStage()
      goPage(listOf())
    end
  end
  if ui.button("Done") then leaveStage() goPage("close") end
end)

page("record", "Record", "main", function()
  local cat = catalog()
  ui.label("Stop at the start, facing along the road")
  ui.label("Pick a slot and drive the stage once")
  ui.label("Hold " .. RESET_TEXT .. " to finish. A lap: end where you began")
  for _, area in ipairs(cat.areas) do
    local free, shown = false, false
    for _, e in ipairs(area.entries) do
      -- your own slots (those recorded, and the first free one) and a course of courses.lua whose file is missing:
      -- a stage that came with the mod is not recorded over here (its file can be copied to a slot's name instead)
      if (e.custom and (e.recorded or not free)) or (not e.custom and not e.recorded) then
        if not shown then ui.label(area.name) shown = true end
        if e.custom and not e.recorded then free = true end
        local yes
        if e.recorded then
          yes = row.sure(e.id, e.name, "Record it again, over the stage that is there",
            "The stage that is there is lost", km(e.info.length))
        else
          yes = row.button(e.name, PAGE_TIPS.record, e.err and "broken: record again" or "Empty")
        end
        if yes then
          local ok, why = recStart(e)
          if ok then goPage("close") else note(why) end
        end
      end
    end
  end
  if ui.button("Read the stage files again") then catalog(true) end
end)

local HUD_NAMES = {"Clock and notes", "Notes only", "Neither"}
local ORDERS = {"right 6", "6 right"}
local PACES = {"My best times", "The stage's own"}

page("settings", "Rally settings", "main", function()
  ui.page("calls", "Pace notes and voice")
  ui.page("rules", "Race rules")
  local shown = ui.pick("Display", HUD_NAMES, cfg.hud)
  if shown then keep("hud", shown) end
  local scale = ui.slider("Display size", cfg.hud_scale, 0.6, 1.6, 0.05)
  if abs(scale - cfg.hud_scale) > 0.01 then keep("hud_scale", floor(scale * 100 + 0.5) / 100) end
  keep("map_dots", ui.checkbox("Minimap dots", cfg.map_dots))
  keep("auto_menu", ui.checkbox("Open the menu after the finish", cfg.auto_menu))
end)

page("calls", "Pace notes", "settings", function()
  keep("notes", ui.checkbox("Pace notes", cfg.notes))
  if VOICE.ok then
    keep("voice", ui.checkbox("Co-driver's voice", cfg.voice))
  else
    ui.label("Co-driver's voice", hud.DIM, "no voice files (README)")
  end
  headsetSwitch()
  local lead = floor(ui.slider("Notes called early", cfg.call_lead, 1, 5, 1) + 0.5)
  if lead ~= cfg.call_lead then keep("call_lead", lead) end
  local order = ui.pick("A corner is called", ORDERS, cfg.call_order == "number" and 2 or 1)
  if order then keep("call_order", order == 2 and "number" or "direction") end
end)

page("rules", "Race rules", "settings", function()
  local lights = floor(ui.slider("Start lights", cfg.countdown, 3, 10, 1, " s") + 0.5)
  if lights ~= cfg.countdown then keep("countdown", lights) end
  local pace = ui.pick("Rival times", PACES, cfg.rival_pace == 1 and 1 or 2)
  if pace then keep("rival_pace", pace) end
  keep("restarts", ui.checkbox("Rally stages can be started again", cfg.restarts))
  keep("repair_start", ui.checkbox("Repair the car at each start", cfg.repair_start))
  keep("repair_service", ui.checkbox("A rally's service repairs the car", cfg.repair_service))
end)

page("help", "Help", "main", function()
  ui.label("Stage: one run against the field", hud.WHITE)
  ui.label("Championship: rallies, and a season of them", hud.WHITE)
  ui.label("Time attack: against your own best", hud.WHITE)
  separator()
  ui.label("Hold " .. RESET_TEXT .. " in a stage:")
  ui.label("back on the road (+10 s), or the stage again")
  ui.label("in time attack. In a recording: finish.")
  separator()
  ui.label("Notes: 1 is the slowest corner, 6 the fastest")
  ui.label("Then into, and, or the metres to the next one")
  ui.label("Junctions, narrows, jumps, cautions are called too")
end)

-- ---- every frame ------------------------------------------------------------------------------------------------

local function resetButtons(ticks)
  local p = not C.menuOpen and not C.nav and #RESET > 0 and C.pad() or nil
  local held = p ~= nil
  if p then for i = 1, #RESET do held = held and p[RESET[i]] == true end end
  if not held then
    S.resetAt, S.resetDone = nil, false
    return
  end
  S.resetAt = S.resetAt or ticks
  if S.resetDone or ticks - S.resetAt < cfg.hold_ms then return end
  S.resetDone = true
  local st = S.state
  if st == "rec" then
    recFinish()
  elseif st == "run" and RUN.mode == "rally" then
    resetToRoad()
  elseif (st == "run" or st == "count" or st == "ready") and RUN.mode ~= "rally" then
    restartStage()
  end
end

-- A stage, a recording or a result that is on is dropped (the mod switched off, a part that failed, a reload)
local function drop()
  if REC then recStop() end
  if RUN then leaveStage() end
  if S.frozen then freeze(S.frozen, false) end
  worldBack()
end

function M.frame(ticks)
  if S.state == "idle" then  -- (no stage on: the words the headset's switch says, and that is all)
    if VOICE.busy then voicePump() end
    return
  end
  if not SET.cfg.mod_on or C.rival then return drop() end
  if C.paused then return end
  local f = S.frame + 1
  S.frame = f
  if S.state ~= "done" then resetButtons(ticks) end
  local now, st = gameMs(), S.state
  if st == "run" then runFrame(now, ticks)
  elseif st == "count" then countFrame(now, f)
  elseif st == "ready" then if f % 3 == 0 then readyFrame(now) end
  elseif st == "placing" then placingFrame(now, ticks)
  elseif st == "travel" then if f % 15 == 0 then travelFrame(now) end
  elseif st == "rec" then if f % 2 == 1 then recFrame() end
  elseif st == "done" then if f % 6 == 0 then doneFrame(ticks) end
  end
  if S.msgUntil and ticks > S.msgUntil then unsay() end
  if S.fadeAt then
    local a = 1 - (ticks - S.fadeAt) / 400
    if a <= 0 then S.curtain, S.fadeAt = nil, nil else S.curtain = a end
  end
  if VOICE.busy then voicePump() end
  if S.state == "idle" or not HAS.draw or C.shy or C.faded then return end
  -- (a size changed in the menu, once its slider has stood still: each size makes letter styles of its own)
  if S.scale ~= cfg.hud_scale then
    if S.wantScale ~= cfg.hud_scale then S.wantScale, S.wantAt = cfg.hud_scale, ticks
    elseif ticks - S.wantAt > 500 then setup() end
  end
  if S.curtain then hud.curtain(S.curtain) end
  if S.curtain or hud.any() then C.drew = true end
  C.noteY = cfg.notes_y < 0.3 and hud.stripOn() and 0.36 or 0.05
  hud.draw(ticks)
end

function M.stop()
  pcall(drop)
  markerOff()
  dotsOff()
  pcall(voiceStop)
  pcall(hud.clear)
  C.staging, C.locked, C.noteY = false, false, 0.05
  S.state = "idle"
end
function M.unload()
  M.stop()
  hud.free()
end

-- ---- loading ----------------------------------------------------------------------------------------------------

vh.on("player_died", function()
  if RUN and S.state ~= "done" and S.state ~= "idle" then
    pcall(endRun, "You died")
  elseif REC then
    pcall(recStop)
  end
end)

keys.pad("rally_pad_reset", "in a rally stage, held: back on the road, or the stage again")

-- a rally and a season last between sessions
do
  local r = vh.store.get("rally_on", nil)
  if type(r) == "table" and type(r.stages) == "table" and type(r.done) == "table" and type(r.idx) == "number" then
    RALLY = r
  end
  local c = vh.store.get("rally_season", nil)
  if type(c) == "table" and type(c.rounds) == "table" and type(c.rivals) == "table" then
    c.results = type(c.results) == "table" and c.results or {}
    CHAMP = c
  end
end
voiceLoad()

M.pages = PAGES
-- (The page a stage has all to itself, menu.lua's C.locked, is "rally", the main one above.)
-- The menu opens on this page while a stage, a recording or a result is on.
function M.first() return S.state == "done" and "rally_result" or S.state ~= "idle" and "rally" or nil end
-- What stands beside the rally's name on the first page
function M.sum()
  if RUN and S.state ~= "done" then return "Stage on" end
  if RALLY and not RALLY.single then return RALLY.finished and "Result" or "Rally on" end
  local n = 0
  for _, a in ipairs(COURSES.areas) do
    if type(a) == "table" and type(a.courses) == "table" then n = n + #a.courses end
  end
  return n > 0 and n .. " stages" or nil
end
-- The menu is open on one of these pages or another: the display makes room, and a stage's card stands beside it.
function M.beside(left, top, right)
  local d = S.side
  S.side = nil
  if not d and S.state == "idle" then return end
  if d then hud.look(cfg.look, cfg.hud_outline) end
  hud.beside(d, left, top, right, C.screen())
end
return M
