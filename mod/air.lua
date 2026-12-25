-- The air camera, for helicopters and planes: the game's own camera behind the aircraft, better placed. All of it is
-- Vice Flight's flight.lua, taken over as it is, with its half of the plugin (plugin/flight). This file is what joins
-- it to the mod: its settings, its notes, and its pages in the one menu.
local C = require("core")
local SET = require("settings")
local flight = require("flight")
local row = require("menu").row
local cfg = SET.cfg

local M = {tip = "The camera behind helicopters and planes"}

local A = flight.start({
  tag = C.TAG .. ", air camera", version = C.TAG .. " " .. C.VERSION,
  plugin = "ViceUnleashed.asi", events = C.EV .. "air_",
  settings = cfg.air, whose = "config.lua, air",
  kept = function() return vh.store.get("air", nil) end,
  keep = function(t) if t then vh.store.set("air", t) else vh.store.delete("air") end end,
  note = C.note, seat = C.seat,
  aside = C.phoneOpen,  -- (with the phone out every camera is the game's own, as in a car)
})

-- Nothing of it runs with the mod switched off, beside a mod the whole of this one stands aside for (C.rival), or
-- beside a separate Vice Flight, which does the same work.
local function rests() return not cfg.mod_on or C.rival ~= nil or C.flightTwice == true end

function M.frame(now)
  if rests() then return A.rest(now) end
  A.frame(now, A.flying() and C.pad() or nil)
end
M.stop, M.flying, M.inside = A.stop, A.flying, A.inside

-- ---- the pages -----------------------------------------------------------------------------------------------------

local GOOD, BAD = 0x7DF5B0FF, 0xFF6B5BFF

local function status()
  if C.flightTwice then return "Resting: take the separate Vice Flight out", BAD end
  local says, how = A.status(C.now)
  return says, how == "good" and GOOD or how == "bad" and BAD or nil
end
-- Whose settings the page is on: a row to change it, first what he flies
local KINDS = {"Helicopters", "Planes"}
local function whose()
  local kind = A.shown(C.now)
  local to = row.pick("Settings for", KINDS, kind == "plane" and 2 or 1, "Each has its own, picked by what you fly")
  return to and A.shown(C.now, to == 2 and "plane" or "helicopter") or kind
end
local PRESET_TIPS = {Close = "Close behind, as far back as the game's own",
  Normal = "A little further back than the game's own",
  Far = "Well back, with more of the ground in view", Cinematic = "Low, wide and slow, leaning into the turns",
  ["Your own"] = "You moved a slider. Pick one to replace it"}
-- The ready-made pictures. One whose sliders were moved since is the player's own.
local function preset(kind)
  local names, at = {}, 0
  for i, p in ipairs(A.PRESETS) do
    names[i] = p
    if p == A.preset(kind) then at = i end
  end
  if at == 0 then names[0] = "Your own" end
  local to = row.pick("Preset", names, at, PRESET_TIPS[names[at]])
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
  A.switch("camera", row.check("Air camera", A.switch("camera"), "Off: the game's own camera behind an aircraft"))
  if A.switch("camera") then
    preset(whose())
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

M.pages.aircruise = {title = "Cruise", up = "air", status = status, draw = function()
  local kind = whose()
  slider(kind, "look", "Look down", "How far down the camera looks", DEG)
  slider(kind, "below", "Aircraft lower", "How far below the middle the aircraft sits", DEG)
  slider(kind, "distance", "Distance", "How far behind it sits. 1 is the game's own", " x")
end}

M.pages.airmore = {title = "Landing and speed", up = "air", status = status, draw = function()
  local kind = whose()
  slider(kind, "landing_look", "Landing: look down", "How far down it looks as you come in", DEG)
  slider(kind, "landing_height", "Landing: below", "How high up the landing view begins", " m")
  slider(kind, "fast_distance", "Fast: further back", "How much further back it goes at full speed", " x")
  slider(kind, "fast_lens", "Fast: wider view", "How much wider the view gets at full speed", DEG)
  slider(kind, "shake", "Fast: shake", "How much the view shakes at full speed. 0: off", " %")
end}

M.pages.airmoves = {title = "Movement", up = "air", status = status, draw = function()
  local kind = whose()
  slider(kind, "climb", "Follow climbs", "How far the view tilts in a climb or a dive", " %")
  slider(kind, "bank", "Tilt the horizon", "How far the horizon leans in a turn. 0: level", " %")
  slider(kind, "smoothing", "Smoothing", "Higher: the camera follows more slowly")
end}

-- What the first page says of it
function M.sum() return C.flightTwice and "Resting" or A.switch("camera") and "Air camera" or "Game's own" end
function M.here() return A.flying() ~= nil end
-- The line at the top, for a vehicle that is an aircraft (V: core.lua's word on it)
function M.status(v)
  local kind = v.kind == "other" and v.name and A.kindOf(v.name)
  if not kind then return nil end
  local what = (kind == "plane" and "Plane: " or "Helicopter: ") .. v.name
  local on = A.switch("camera") and not rests()
  return what .. (on and ", air camera on" or ", the game's own camera"), on and GOOD or nil
end
M.reset, M.shut = A.reset, A.save

return M
