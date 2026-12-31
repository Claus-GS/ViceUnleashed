-- The airboat: quicker, easier to steer, at home on land as well, and once round like a jet boat on water.
-- boatdrive.lua does the driving; this file is what joins it to the mod: the button, the Boats and Airboats pages and
-- when it keeps out.
--
-- X (Cross) and Space have no work of the mod's in a boat, and are kept from nothing. core.lua takes a boat for
-- "other": no key, no kick, no gears and no clutch, so L1 does nothing of the mod's here either.
local C = require("core")
local SET = require("settings")
local menu = require("menu")
local row, cfg = menu.row, SET.cfg

local M = {tip = "Motorboats that plane, and the airboat",
  motor = nil}  -- motor: the motorboats' side (motorboat.lua), given by main.lua
local GOOD, WARN = 0x7DF5B0FF, 0xFFB000FF

-- What the button is called: X on a PlayStation pad, as players say it (claus, 2026-12-28), A on an Xbox pad
local function button()
  if not C.onPad() then return "Space" end
  local name = C.button("a")
  return name == "Cross" and "X" or name
end

local TOLD = 3  -- so many drives begin with how a spin is done
local greeted = false
local function first()
  if greeted or not cfg.airboat_spins then return end
  greeted = true
  local told = tonumber(vh.store.get("airboat_told", 0)) or 0
  if told >= TOLD then return end
  vh.store.set("airboat_told", told + 1)
  C.note("Airboat: at speed on water, stick hard over and hold " .. button() .. " for a 360")
end

local boats = {}
for _, n in ipairs(cfg.airboat_models) do if type(n) == "string" then boats[n:lower()] = true end end

local P = require("boatdrive").start({
  tag = C.TAG .. ", airboat", boats = boats, set = cfg, seat = C.seat, first = first,
  busy = function() return C.menuOpen or C.menuDrain == true or C.viceMenu or C.phoneOpen() end,
})

-- A separate Vice Airboat would push the same boat a second time, so the one in here rests for as long as it runs. It
-- says nothing of itself: the list of running mods is looked at every two seconds in an airboat, and on the Airboats
-- page.
local twice, lookAt, said = false, -1e9, false
local function other()
  if C.now - lookAt < 2000 then return twice end
  lookAt = C.now
  local good, list = pcall(vh.imports)
  twice = good and type(list) == "table" and list["vice-airboat"] ~= nil
  if twice and not said then
    said = true
    vh.log(C.TAG .. ": Vice Airboat is installed too. It is built in here, and rests until the other is taken out " ..
      "(the folder scripts\\vice-airboat)")
    C.note("Vice Airboat is built into " .. C.TAG .. ": take the separate one out")
  end
  return twice
end

-- (in a rally stage the times are driven with the game's own vehicles)
local function rests() return not (cfg.mod_on and cfg.airboat) or C.rival ~= nil or C.staging end
function M.frame(now)
  if rests() or P.driving() and other() then return P.rest() end
  if twice and other() then return end
  P.frame(now, P.driving() and C.pad() or nil)
end
M.stop, M.inside = P.rest, P.inside

-- ---- the pages -----------------------------------------------------------------------------------------------------

local function status()
  if other() then return "Resting: take the separate Vice Airboat out", WARN end
end
-- A speed of the settings (km/h), in the units on the screen
local function speed(key, text, tip)
  local mph = cfg.units == "mph"
  local per, r = mph and 1.609344 or 1, SET.RANGES[key]
  local got, moved = row.slide(text, math.floor(cfg[key] / per + 0.5), math.floor(r[1] / per / 5 + 0.5) * 5,
    math.floor(r[2] / per / 5) * 5, 5, tip, mph and " mph" or " km/h")
  if moved then SET.keep(key, math.max(r[1], math.min(r[2], math.floor(got * per + 0.5)))) end
end

M.pages = {}
M.pages.boats = {title = "Boats", draw = function()
  local motor = M.motor
  if motor then row.page("motorboat", "Motorboats", "Bow up, planing, weight in the turns", motor.sum()) end
  row.page("airboat", "Airboats", "Speed, steering, land, 360 spins", M.own())
  row.link("boatcam", "Camera", "Behind the boat, first person or the bow", menu.camName("boat"))
end}
M.pages.airboat = {title = "Airboats", up = "boats", status = status, draw = function()
  row.switch("airboat", "Better airboat", "Quicker, turns better, runs on land. Off: the game's")
  if not cfg.airboat then return end
  row.switch("airboat_spins", "360 spins", "On water at speed: stick hard over, hold " .. button())
  if cfg.airboat_spins then row.page("spins", "360 settings", "How quick a spin is, and what it costs") end
  speed("airboat_speed", "Top speed", "On water, with the throttle all the way down")
  row.slider("airboat_push", "Acceleration", "How hard it pulls away")
  row.slider("airboat_land", "Speed on land", "Its top speed on grass, mud and sand")
  row.slider("airboat_steering", "Steering", "How quickly the nose turns")
  row.slider("airboat_grip", "Grip", "Higher: it slides less in a turn")
end}
M.pages.spins = {title = "360 spins", up = "airboat", status = status, draw = function()
  row.slider("airboat_spin_speed", "Spin speed", "110: once round in 4 s. 65: as slow as a real one")
  row.slider("airboat_spin_cost", "Speed lost", "How much of its speed a spin costs the boat")
end}

function M.own() return twice and "Resting" or cfg.airboat and "On" or "Off" end
-- (beside Boats on the first page: which of the two are on)
function M.sum()
  local motor = M.motor and M.motor.sum() == "On"
  local own = M.own()
  if own == "Resting" then return own end
  return motor and own == "On" and "All on" or motor and "Motorboats" or own == "On" and "Airboats" or "Off"
end
function M.here() return P.driving() or M.motor ~= nil and M.motor.here() end
-- The line at the top, for a vehicle that is an airboat (V: core.lua's word on it)
function M.status(v)
  local says, color
  if M.motor then says, color = M.motor.status(v) end
  if says then return says, color end
  if not (v.name and boats[v.name:lower()]) then return nil end
  if twice then return status() end
  local on = not rests()
  return "Airboat: " .. v.name .. (on and "" or ", as the game has it"), on and GOOD or nil
end

return M
