-- The air camera, for helicopters and planes: the game's own camera behind the aircraft, better placed. All of it is
-- Vice Flight's flight.lua, taken over as it is, with its half of the plugin (plugin/flight). This file is what joins
-- it to the mod: its settings, its notes, and its pages in the one menu. Beside it are the game's own camera and the
-- game's first person, and the cameras' button (R1 + R3) goes through the three.
local C = require("core")
local SET = require("settings")
local flight = require("flight")
local row = require("menu").row
local cfg = SET.cfg

local M = {tip = "Stunts in helicopters and planes"}

-- What the menu kept. PICTURE 3 is Vice Flight 0.3.0's (1.5.0 here): a plane's picture is a new one there, so the look,
-- height and distance kept from before start anew, once, and the air camera is on again: R1 + R3 now switches it for
-- the moment only.
local PICTURE = 3
local function kept()
  local t = vh.store.get("air", nil)
  if type(t) ~= "table" or (tonumber(t.picture) or 1) >= PICTURE then return t end
  t.camera, t.picture = nil, PICTURE
  if type(t.plane) == "table" then t.plane.look, t.plane.below, t.plane.distance = nil, nil, nil end
  vh.store.set("air", t)
  return t
end
local function keep(t)
  if not t then return vh.store.delete("air") end
  t.picture = PICTURE
  vh.store.set("air", t)
end

local A = flight.start({
  tag = C.TAG .. ", air camera", version = C.TAG .. " " .. C.VERSION,
  plugin = "ViceUnleashed.asi", events = C.EV .. "air_",
  settings = cfg.air, whose = "config.lua, air",
  kept = kept, keep = keep,
  note = C.note, seat = C.seat,
  aside = C.phoneOpen,  -- (with the phone out every camera is the game's own, as in a car)
  -- a weapon in the hand, and is it fired? (The aircraft's own guns are none: there has to be a thing in the hand, or
  -- the game's word that it isn't put away.)
  gun = function()
    if not (C.aimMay and C.aimMay()) then return nil end
    local me = C.seat()
    if not me then return nil end
    local out, _, _, holstered, thing = C.weapon(me)
    if not (out and (thing or holstered == false)) then return nil end
    return true, C.try("PED::IS_PED_SHOOTING", me) == true or nil
  end,
  aim = function(mode, sx, sy, top, air, high)
    if C.aimSay then C.aimSay(mode, sx, mode and cfg.cam_look_invert and -sy or sy, top, air, high) end
  end,
  topOf = function(car) return C.topOf and C.topOf(car) end,
  stunting = function() return C.stunting ~= nil and C.stunting() end,  -- (stunts.lua's)
  load = function() return C.stuntLoad and C.stuntLoad() or 0 end,
})

-- Nothing of it runs with the mod switched off, beside a mod the whole of this one stands aside for (C.rival), or
-- beside a separate Vice Flight, which does the same work.
local function rests() return not cfg.mod_on or C.rival ~= nil or C.flightTwice == true end

-- ---- the three views -----------------------------------------------------------------------------------------------

-- flight.lua has them, and its half of the plugin asks the game for its first person. A change with the button is for
-- now only; a pick in the menu of the air camera or the game's own is kept.
local VIEWS = {"Air camera", "Game's own", "First person"}
local function pickView(to)
  if to == 3 then return A.view(3) end
  if A.view() == 3 then A.view(2) end
  A.switch("camera", to == 1)
end
-- (the game's drones are Vice Drone's to fly, with cameras of its own)
local function mine()
  local S = A.inside()
  return A.flying() ~= nil and not (S.name or ""):find("^dzy")
end
C.airView = {
  can = function() return C.plugin == true and not rests() and mine() and not C.menuOpen and not C.paused end,
  next = function(how)
    local new = A.nextView()
    C.note("Camera: " .. VIEWS[new]:lower())
    vh.log(string.format("%s: the aircraft's camera was switched to %s with %s", C.TAG, VIEWS[new]:lower(), how))
  end,
}

function M.frame(now)
  if rests() then A.rest(now) else A.frame(now, A.flying() and C.pad() or nil) end
end
function M.stop()
  C.airView = nil
  A.stop()
end
M.flying, M.inside = A.flying, A.inside

-- ---- the pages -----------------------------------------------------------------------------------------------------

local GOOD, BAD = 0x7DF5B0FF, 0xFF6B5BFF

local function status()
  if C.flightTwice then return "Resting: take the separate Vice Flight out", BAD end
  local says, how = A.status(C.now)
  return says, how == "good" and GOOD or how == "bad" and BAD or nil
end
-- Whose settings the page is on: a row to change it, first what he flies
local KINDS, HOLDS = {"Helicopters", "Planes"}, {"Free", "Fixed"}
local STUNTS = {"Goes round with it", "Stays behind you"}
local function whose()
  local kind = A.shown(C.now)
  local to = row.pick("Settings for", KINDS, kind == "plane" and 2 or 1, "Each has its own, picked by what you fly")
  return to and A.shown(C.now, to == 2 and "plane" or "helicopter") or kind
end
local PRESET_TIPS = {  -- (a helicopter's, a plane's)
  Close = {"Close behind, no closer than the game's own", "Right on its tail, leaning into the turns"},
  Normal = {"A little further back than the game's own", "Low and close behind its tail"},
  Far = {"Well back, with more of the ground in view", "Well back, with a nearly level horizon"},
  Cinematic = {"Low and slow, leaning into the turns", "Far back through a long lens, slow and soft"}}
-- The ready-made pictures. One whose sliders were moved since is the player's own.
local function preset(kind)
  local names, at = {}, 0
  for i, p in ipairs(A.PRESETS) do
    names[i] = p
    if p == A.preset(kind) then at = i end
  end
  if at == 0 then names[0] = "Your own" end
  local tips = PRESET_TIPS[names[at]]
  local to = row.pick("Preset", names, at,
    tips and tips[kind == "plane" and 2 or 1] or "You moved a slider. Pick one to replace it")
  if to and names[to] ~= "Your own" then A.preset(kind, names[to]) end
end
local function slider(kind, name, text, tip, unit)
  local low, high, step = A.range(name)
  local v, moved = row.slide(text, A.get(kind, name), low, high, step, tip, unit)
  if moved then A.set(kind, name, v) end
end
local DEG = "\u{B0}"

M.pages = {}
M.pages.air = {title = "Aircraft", status = status, draw = function()
  A.shown(C.now)
  if M.stunts then M.stunts.rows() else row.label("The stunts stopped: ViceHook.log says why", 0xFFB000FF) end
end}

M.pages.aircam = {title = "Aircraft camera", up = "camera", status = status, draw = function()
  local combo = cfg.view_combo
  local to = row.pick("Camera", VIEWS, A.view(), combo and "Next camera, in the air: " ..
    C.buttons(table.concat(combo, "+")) or "Behind the aircraft, or in its cockpit")
  if to then pickView(to) end
  if A.view() == 1 then
    local kind = whose()
    preset(kind)
    local fixed = A.get(kind, "fixed") > 0.5
    local free = row.pick("Camera is", HOLDS, fixed and 2 or 1,
      fixed and "Bolted to it: the horizon turns with every move" or "Level horizon, and it follows with some weight")
    if free then A.set(kind, "fixed", free - 1) end
    row.page("aircruise", "Cruise", "How far back, how high, where it looks")
    row.page("airmore", "Landing and speed", "The view near the ground, and at full speed")
    row.page("airmoves", "Movement", "Climbs, turns, how quickly it follows")
  else
    A.shown(C.now)
  end
  if row.sure("air", "Reset the air camera", "Its settings back to the config file's",
     "What you set for it will be lost") then
    A.reset()
    C.note(C.TAG .. ": the air camera is back at its defaults")
  end
end}

M.pages.aircruise = {title = "Cruise", up = "aircam", status = status, draw = function()
  local kind = whose()
  slider(kind, "distance", "Distance", "How far behind it sits. 1 is the game's own", " x")
  slider(kind, "below", "Aircraft lower", "How far below the middle the aircraft sits", DEG)
  slider(kind, "look", "Look down", "How far down the camera looks", DEG)
  slider(kind, "lens", "Wider lens", "Wider than the game's lens. Under 0: narrower", DEG)
end}

M.pages.airmore = {title = "Landing and speed", up = "aircam", status = status, draw = function()
  local kind = whose()
  slider(kind, "landing_look", "Landing: look down", "How far down it looks as you come in", DEG)
  slider(kind, "landing_height", "Landing: below", "How high up the landing view begins", " m")
  slider(kind, "fast_distance", "Fast: further back", "How much further back it goes at full speed", " x")
  slider(kind, "fast_lens", "Fast: wider view", "How much wider the view gets at full speed", DEG)
  slider(kind, "shake", "Fast: shake", "How much the view shakes at full speed. 0: off", " %")
end}

M.pages.airmoves = {title = "Movement", up = "aircam", status = status, draw = function()
  local kind = whose()
  local stays = A.get(kind, "stunt_view") > 0.5
  local to = row.pick("In a stunt it", STUNTS, stays and 2 or 1,
    stays and "Level, with a lean: you see it turn over" or "It turns over with the aircraft, a little late")
  if to then A.set(kind, "stunt_view", to - 1) end
  slider(kind, "swing", "Swing", "How far the view trails, in stunts too. 0: least", " %")
  slider(kind, "height_lock", "Height lock", "100: it keeps its height. Lower: it rises and sinks", " %")
  slider(kind, "climb", "Follow climbs", "How far the view tilts in a climb or a dive", " %")
  slider(kind, "bank", "Tilt the horizon", "How far the horizon leans in a turn. 0: level", " %")
  slider(kind, "smoothing", "Smoothing", "Higher: the camera follows more slowly")
end}

-- What the first page says of it
function M.sum()
  if C.stuntsTwice then return "Resting" end
  return M.stunts and cfg.stunts and "Stunts on" or "Stunts off"
end
-- (its camera's page is under Camera)
M.camera = {page = "aircam", label = "Aircraft camera", tip = "For helicopters and planes",
  sum = function() return C.flightTwice and "Resting" or VIEWS[A.view()] end}
function M.here() return A.flying() ~= nil end
-- The line at the top, for a vehicle that is an aircraft (V: core.lua's word on it)
function M.status(v)
  local kind = v.kind == "other" and v.name and A.kindOf(v.name)
  if not kind then return nil end
  local what = (kind == "plane" and "Plane: " or "Helicopter: ") .. v.name
  if A.view() == 3 and not rests() then return what .. ", first person", GOOD end
  local on = A.switch("camera") and not rests()
  return what .. (on and ", air camera on" or ", the game's own camera"), on and GOOD or nil
end
M.reset, M.shut = A.reset, A.save

return M
