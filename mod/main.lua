-- ViceUnleashed: the gears, the key, the drift camera and the in-car view of Vice Shift, the wheelies, the bunny hop
-- and the kickstart of Vice Wheelie, the stages of Vice Rally and the air camera of Vice Flight, as one mod for GTA VI
-- story mode (MIT licence).
--
-- How it is put together. Every part stands on core.lua and none knows of another:
--   settings.lua  every setting, one table for all of them
--   core.lua      what the player is on, who may turn its engine off, the one word to ViceUnleashed.asi, and when to
--                 keep off the screen
--   gears.lua     cars: all of it. Motorbikes and quads: the gears only
--   wheelie.lua   motorbikes, quads and bicycles only
--   rally.lua     anything he drives: the stages, their clock, notes and rivals (rally_*.lua, courses.lua, stage-*)
--   air.lua       helicopters and planes: the air camera (flight.lua, Vice Flight's own file)
--   stunts.lua    helicopters and planes: flips, loops and rolls (stuntfly.lua, Vice Stunts' flying)
--   boats.lua     the airboat: its speed, steering, land and spins (boatdrive.lua, Vice Airboat's driving)
--   steering.lua  cars: the steering wheel's turning and the driver's hands (ViceSteering's own file)
--   motorboat.lua every other motorboat: planing, weight (hull.lua: how it rides)
--   menu.lua      the one menu (buttons.lua: its pages for the buttons and the keys)
--   keys.lua      the keys and the buttons, bound and said in one place
-- A part that fails is stopped, gives back what it held and is said to be off; the others go on.
--
-- A ViceHook Lua mod (it runs under ViceLua or ViceMenu), with a small native plugin, ViceUnleashed.asi.
local C = require("core")
local SET = require("settings")
local keys = require("keys")
local buttons = require("buttons")
local cfg, try = SET.cfg, C.try
local TAG = C.TAG

-- The parts, in the order of a frame. The bikes' side first: it says whether an engine waits for its kick, and the
-- gears go by that in the same frame.
local PARTS = {{file = "wheelie", what = "the bike side"}, {file = "gears", what = "the car side and the gears"},
  {file = "rally", what = "the rally side"}, {file = "air", what = "the air camera"},
  {file = "stunts", what = "the stunt side"}, {file = "boats", what = "the airboat side"},
  {file = "motorboat", what = "the motorboat side"}, {file = "steering", what = "the steering wheel"}}

local menu
local function off(part, err)
  if part.mod then pcall(part.mod.stop) end
  part.mod, part.failed = nil, true
  if menu then menu.drop(part.file) end
  if part.file == "motorboat" and PARTS[6].mod then PARTS[6].mod.motor = nil end
  if part.file == "stunts" and PARTS[4].mod then PARTS[4].mod.stunts = nil end  -- (its rows are on the aircraft's page)
  vh.log(string.format("%s: %s stopped after an error: %s", TAG, part.what, tostring(err)))
  C.note(string.format("%s: %s stopped after an error (see ViceHook.log)", TAG, part.what))
end

for _, part in ipairs(PARTS) do
  local ok, mod = pcall(require, part.file)
  if ok and type(mod) == "table" and type(mod.frame) == "function" then part.mod = mod else off(part, mod) end
end
menu = require("menu")
local function tellMenu() menu.use(PARTS[2].mod, PARTS[1].mod) end
tellMenu()
keys.bind()
do
  local rally, air, boats = PARTS[3].mod, PARTS[4].mod, PARTS[6].mod
  if air then air.stunts = PARTS[5].mod end
  if air then menu.add("air", "air", "Aircraft", air.tip, air.pages, air) end
  if boats then menu.add("boats", "boats", "Boats", boats.tip, boats.pages, boats) end
  if boats and PARTS[7].mod then
    boats.motor = PARTS[7].mod
    menu.put("motorboat", PARTS[7].mod.pages)
  end
  if PARTS[8].mod then menu.put("steering", PARTS[8].mod.pages) end
  if rally then menu.add("rally", "rally", "Rally", rally.tip, rally.pages, rally) end
  menu.failed = function(name, err)
    for _, part in ipairs(PARTS) do if part.file == name then off(part, err) end end
  end
end

-- Switched off in its menu the mod does nothing at all. Once in a run it says so, the first time the player is then
-- seen getting into something: a slip of the thumb turns it off, and nothing else would ever say why nothing works.
local foot, looked, said = false, -1e9, false
local function offNote(now)
  if cfg.mod_on then foot = false return end
  if said or now - looked < 1000 then return end
  looked = now
  local me = try("PLAYER::PLAYER_PED_ID")
  local car = me and try("PED::GET_VEHICLE_PED_IS_USING", me, false)
  if not car or car == 0 then foot = true return end
  if not foot then return end  -- (in it already as the mod went off: he has just been told)
  said = true
  local with = C.opener()
  C.note(TAG .. " is switched off" .. (with and ": " .. with .. " opens its menu" or ""))
end

local failed = false
local function frame()
  local now = vh.ticks()
  C.begin(now)
  buttons.tick(now)
  local gears = PARTS[2].mod
  if gears then  -- (first: a button pressed for one of its pairs is nothing else in this frame)
    local ok, err = pcall(gears.quick, now)
    if not ok then
      off(PARTS[2], err)
      tellMenu()
    end
  end
  menu.combo(now)
  if not C.paused then offNote(now) end
  for _, part in ipairs(PARTS) do
    if part.mod then
      local ok, err = pcall(part.mod.frame, now)
      if not ok then
        off(part, err)
        tellMenu()
      end
    end
  end
  if C.paused or C.shy then menu.shut() end
  menu.draw()
  C.menuTold()
  C.drawNote(now)
  C.finish(now)
end

vh.on_frame(function()
  if failed then return end
  local ok, err = pcall(frame)
  if ok then return end
  failed = true
  for _, part in ipairs(PARTS) do if part.mod then pcall(part.mod.stop) end end
  pcall(menu.shut)
  pcall(C.menuTold, true)
  C.stopped = true
  vh.log(TAG .. ": stopped after an error: " .. tostring(err))
  vh.notify(TAG .. " stopped after an error (see ViceHook.log). Save config.lua to start it again.")
end)

vh.on_unload(function()
  for _, part in ipairs(PARTS) do if part.mod then pcall(part.mod.unload or part.mod.stop) end end
  pcall(menu.unload)
  pcall(C.menuTold, true)
  pcall(keys.free)
end)

-- The gear he is in with manual gears on, 0 in neutral (nil: it shifts by itself). For the hand on the lever in
-- steering.lua
function C.gearNow()
  local G = PARTS[2].mod
  if not G or not G.S.on or G.S.skip then return nil end
  return G.S.neutral and 0 or G.S.gear
end

-- What the mod is doing, for other mods and the offline tests: a copy, so nothing can change it from outside.
vh.exports.state = function()
  local G, W = PARTS[2].mod, PARTS[1].mod
  local v = G and G.S.car and C.nowOn(G.S.car)
  return {version = C.VERSION, vehicle = v and v.name, kind = v and v.kind, sure = v and v.sure,
    bike = W and W.state(), menu = C.menuOpen, drew = C.drewLast == true, stopped = C.stopped,
    note = C.said and C.said.text, noteAt = C.said and C.said.at,
    gear = G and G.S.on and not G.S.skip and G.S.gear or nil, keyOff = G and G.S.engineCut == true,
    rally = PARTS[3].mod and PARTS[3].mod.S and PARTS[3].mod.S.state, aside = C.rival,
    air = PARTS[4].mod and PARTS[4].mod.flying() or nil}
end

vh.exports.stunts = function() if PARTS[5].mod then return PARTS[5].mod.inside() end end  -- (for the tests)
vh.exports.boats = function() if PARTS[6].mod then return PARTS[6].mod.inside() end end

vh.exports.steering = function() if PARTS[8].mod then return PARTS[8].mod.inside() end end
vh.exports.motorboat = function() if PARTS[7].mod then return PARTS[7].mod.inside() end end

vh.log(string.format("%s %s loaded: the key %s in cars, the kickstart %s on bikes, manual gears %s / %s, menu on %s",
  TAG, C.VERSION, cfg.ignition and "on" or "off", cfg.kickstart and "on" or "off", cfg.manual_cars and "on" or "off",
  cfg.manual_bikes and "on" or "off", C.opener() or "nothing"))
