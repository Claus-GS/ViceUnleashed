-- Vice Flight's air camera, without a menu key, a window or a settings file of its own: those are its host's. In Vice
-- Flight the host is main.lua. A bigger mod can load this file as it is and be the host instead
-- (docs/HOW-IT-WORKS.md, "Inside another mod").
--
--   local part = require("flight").start(host)
--   host.tag, host.version       what its log lines and notices begin with, and the mod's version
--   host.settings, host.whose    the player's settings file as a table (or nil), and that file's name
--   host.kept() / host.keep(t)   the menu's changes as they were last kept (or nil); keep them (nil: forget them)
--   host.note(text)              shows a notice
--   host.plugin, host.events     (may be left out) the DLL the camera is in, and what its messages begin with
--   host.seat()                  (may be left out) the player, the vehicle he uses and whether he is at its controls
--   host.aside()                 (may be left out) true: the camera is the game's own for now, and eases there and back
--   host.stunting()              (may be left out) true: a stunt is being flown, and the view goes round with it
--   host.load()                  (may be left out) how hard a stunt pulls, 0 to 1: the view shakes with it
--   part.frame(now, pad)         on every frame. pad: vh.pad()'s answer, asked for only while part.flying() isn't nil
--   part.shown(now), .status(now), .get, .set, .range, .preset, .switch, .reset, .kindOf
--                                for the host's menu pages: it draws them its own way, and says shown() on every
--                                frame one is up
--   part.flying()                "helicopter", "plane" or nil
--   part.save()                  keeps the menu's changes now (the menu closes)
--   part.rest()                  instead of frame(): the air camera is off for now, as if he flew nothing
--   part.stop()                  lets go of the camera and keeps the menu's changes (the mod unloads or has failed)
--
-- It writes no files, speaks to its own plugin alone (host.events), and hides no buttons.

local M = {}
local host, TAG
local function emit(name, v) vh.emit(host.events .. name, v) end
local function on(name, f) vh.on(host.events .. name, f) end
local PLUGIN_PROTOCOL = 1  -- what the plugin says in "plugin"

-- ---- the aircraft --------------------------------------------------------------------------------------------------

-- By their models' names, from the game's vehicle data (GTA VI 1.0.2.1) and ViceHook's spawn lists.
local KINDS = {}
for _, n in ipairs({"buzzard", "cargobob", "crake", "dzy", "dzy200", "dzy80", "maverick", "polmav", "seasparrow",
  "supervolito", "swift", "valkyrie", "volatus"}) do KINDS[n] = "helicopter" end
for _, n in ipairs({"216cstreamer", "dodo", "duster", "duster2", "jet", "jet2", "lazer", "mallard", "mammatus",
  "nimbus", "shamal"}) do KINDS[n] = "plane" end
local KIND_NUMBER = {helicopter = 1, plane = 2}  -- (the plugin's)

-- ---- settings ------------------------------------------------------------------------------------------------------

-- The picture's settings: {name here, helicopter's, plane's, least, most, the menu's step}
local PICTURE = {
  {"look", 9, -5, -10, 35, 1}, {"below", 9, 11, 0, 20, 1}, {"distance", 1.2, 0.55, 0.4, 2.5, 0.05},
  {"lens", 0, 6, -15, 25, 1},
  {"landing_look", 20, 9, -5, 50, 1}, {"landing_below", 11, 9, 0, 20, 1},
  {"landing_height", 40, 50, 2, 300, 5}, {"landing_speed", 25, 45, 1, 200, 5},
  {"fast_tilt", -2, 0, -20, 20, 1}, {"fast_distance", 1.15, 1.25, 1, 2, 0.05}, {"fast_lens", 5, 8, 0, 20, 1},
  {"fast_from", 30, 45, 0, 200, 5}, {"fast_full", 55, 90, 5, 300, 5},
  {"climb", 25, 60, 0, 100, 5}, {"bank", 0, 60, 0, 100, 5}, {"smoothing", 1, 1, 0.4, 4, 0.2},
  {"swing", 10, 50, 0, 100, 5},
  {"fixed", 0, 0, 0, 1, 1}, {"stunt_view", 1, 0, 0, 1, 1},
  {"height_lock", 100, 100, 0, 100, 5}, {"shake", 0, 0, 0, 100, 10},
}
local ROW = {}
for _, p in ipairs(PICTURE) do ROW[p[1]] = p end
local function builtIn(kind)
  local t = {}
  for _, p in ipairs(PICTURE) do t[p[1]] = kind == "plane" and p[3] or p[2] end
  return t
end

-- An aircraft's top speed, m/s, where a flight log has it and the game's own word for it isn't to be trusted alone
local TOP = {duster = 53}

-- Ready-made pictures: the settings each has of its own, {a helicopter's, a plane's}. "Normal" is the built-in one.
-- (A plane's are unlike the game's own camera on purpose: that one is 16 to 20 m behind and some 14 degrees above.)
local PRESETS = {
  {"Close", {look = {8, -6}, below = {7, 12}, distance = {1.0, 0.45}, lens = {0, 6}, bank = {0, 70}}},
  {"Normal", {}},
  {"Far", {look = {11, 3}, below = {8, 5}, distance = {1.6, 1.6}, lens = {0, 0}, bank = {0, 15}}},
  {"Cinematic", {look = {5, -7}, below = {6, 10}, distance = {1.4, 1.5}, lens = {0, -12},
    smoothing = {2.2, 2.2}, swing = {60, 60},
    bank = {10, 35}, climb = {15, 35}, fast_lens = {8, 12}}},
}
local PRESET_KEYS = {"look", "below", "distance", "lens", "smoothing", "swing", "bank", "climb", "fast_lens"}
local function presetValue(preset, kind, name)
  local own = preset[2][name]
  if own then return own[kind == "plane" and 2 or 1] end
  return ROW[name][kind == "plane" and 3 or 2]
end

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end

local function acceptPicture(into, from, whose)
  if type(from) ~= "table" then return end
  for k, v in pairs(from) do
    local p = ROW[k]
    if not p then vh.log(TAG .. ": " .. whose .. ": unknown setting " .. tostring(k) .. " (ignored)")
    elseif type(v) ~= "number" or v ~= v then
      vh.log(TAG .. ": " .. whose .. ": " .. k .. " should be a number (ignored)")
    else into[k] = clamp(v, p[4], p[5]) end
  end
end

local cfg, extra
local chosen  -- the air camera on or off by the menu's switch: a change of view (R1 + R3) isn't kept for the next time
local base  -- the pictures before the menu's changes: what is the same there isn't kept

-- What the player set: the settings file's over the built-in ones, and the menu's over both.
local function loadSettings()
  cfg = {camera = true, first = false, helicopter = builtIn("helicopter"), plane = builtIn("plane")}
  extra = {}
  local t, whose = host.settings or {}, host.whose or "settings"
  if type(t.camera) == "boolean" then cfg.camera = t.camera
  elseif t.camera ~= nil then vh.log(TAG .. ": " .. whose .. ": camera should be a boolean (ignored)") end
  acceptPicture(cfg.helicopter, t.helicopter, whose .. ", helicopter")
  acceptPicture(cfg.plane, t.plane, whose .. ", plane")
  for k, kind in pairs({extra_helicopters = "helicopter", extra_planes = "plane"}) do
    for _, n in ipairs(type(t[k]) == "table" and t[k] or {}) do
      if type(n) == "string" then extra[n:lower()] = kind end
    end
  end
  base = {}
  for kind in pairs(KIND_NUMBER) do
    base[kind] = {}
    for k, v in pairs(cfg[kind]) do base[kind][k] = v end
  end
  local kept = host.kept()
  if type(kept) == "table" then
    if type(kept.camera) == "boolean" then cfg.camera = kept.camera end
    acceptPicture(cfg.helicopter, kept.helicopter, "the menu's, helicopter")
    acceptPicture(cfg.plane, kept.plane, "the menu's, plane")
  end
  chosen = cfg.camera
end

-- ---- natives -------------------------------------------------------------------------------------------------------

-- A native that may be missing on this game build or runner: three failures in a row stop it for this run (logged
-- once), never the mod.
local failures, broken = {}, {}
local function try(name, ...)
  if broken[name] then return nil end
  local good, r = pcall(vh.native, name, ...)
  if good then failures[name] = nil return r end
  local n = (failures[name] or 0) + 1
  failures[name] = n
  if n == 1 then vh.log(TAG .. ": " .. name .. " failed: " .. tostring(r)) end
  if n >= 3 then
    broken[name] = true
    vh.log(TAG .. ": " .. name .. " is not used again this run")
  end
  return nil
end

local LOOK_LR, LOOK_UD = vh.joaat("INPUT_LOOK_LR"), vh.joaat("INPUT_LOOK_UD")

-- ---- state ---------------------------------------------------------------------------------------------------------

local S = {
  car = nil, kind = nil, name = nil,       -- the vehicle the player is in; its kind when it is an aircraft
  top = nil,                               -- the most it does, m/s, when that is known
  flying = false,                          -- he is at its controls
  lookAt = 0, saidAt = 0, look = false,    -- when to look again; when the plugin was last told, and the look in it
  plugin = nil, askedAt = -1e9, asked = 0, -- the plugin: true once it has answered, false when it didn't
  status = nil, statusAt = 0, why = nil,   -- its last word on how it goes
  page = nil, pageAt = -1e9, saveMenuAt = nil,  -- the menu page: whose settings, when it was last on the screen
  mouseSince = nil, mouseOff = false,      -- the mouse's look, and whether what the game says of it can be trusted
}

-- ---- to the plugin -------------------------------------------------------------------------------------------------

-- One kind's picture, in the plugin's names. The landing view is whole at the same share of its height and speed as
-- in the starting values. A slow aircraft has both the landing view and the one at speed at lower speeds: a Duster
-- cruises at what is a jet's approach, and never gets to a jet's cruise.
local function sendPicture(kind)
  local c, d = cfg[kind], kind == "plane"
  local top = S.kind == kind and S.top or 1e3
  local land, from, full = math.min(c.landing_speed, 0.5 * top), math.min(c.fast_from, 0.75 * top),
    math.min(c.fast_full, 0.95 * top)
  emit("set", {
    kind = KIND_NUMBER[kind], look = c.look, below = c.below, back = c.distance,
    low_look = c.landing_look, low_below = c.landing_below,
    low_high = c.landing_height, low_full = c.landing_height * (d and 0.4 or 0.3),
    low_fast = land, low_slow = land * (d and 0.78 or 0.32),
    fast_look = c.look + c.fast_tilt, fast_back = c.fast_distance, fast_lens = c.fast_lens,
    fast_from = from, fast_full = math.max(full, from + 1),
    climb = c.climb / 100, climb_most = d and 15 or 8, bank = c.bank / 100, shake = c.shake / 100,
    swing = c.swing / 100, lens = c.lens, fixed = c.fixed, stay = c.stunt_view, loose = 1 - c.height_lock / 100,
    tilt_time = 0.25 * c.smoothing, place_time = 0.8 * c.smoothing,
  })
end

local function sendState(now, height)
  S.saidAt = now
  emit("state", {
    kind = cfg.camera and KIND_NUMBER[S.kind] or 0,  -- (off: the plugin keeps out of the game)
    on = cfg.camera and not S.aside and not S.gun and 1 or 0, first = cfg.first and 1 or 0,
    look = S.look and 1 or 0, stunt = S.stunt and 1 or 0, g = S.load or 0,
    high = height or -1,
    say = (now - S.pageAt < 300 or not S.status) and 1 or 0,
  })
end

-- ---- flying --------------------------------------------------------------------------------------------------------

function M.kindOf(name) return extra[name:lower()] or KINDS[name:lower()] end  -- "helicopter", "plane" or nil
local function kindOf(car)
  local good, name = pcall(vh.model_name, vh.model_key(car))
  name = good and type(name) == "string" and name:lower() or nil
  return name and M.kindOf(name), name
end

-- Does the player look round? The right stick or R3, or the mouse. What the game says of the mouse is only believed
-- while it isn't always "yes": twenty seconds on end is a game that means something else by it.
local function looking(now, pad)
  if pad and (math.abs(pad.rx or 0) > 0.2 or math.abs(pad.ry or 0) > 0.2 or pad.rs) then
    S.mouseSince = nil
    return true
  end
  if S.mouseOff then return false end
  local x, y = try("PAD::GET_CONTROL_NORMAL", 0, LOOK_LR), try("PAD::GET_CONTROL_NORMAL", 0, LOOK_UD)
  -- (with a pad there the game's number is its stick's too: one that doesn't rest quite in the middle is no look)
  local least = pad and 0.25 or 0.03
  local moves = math.abs(type(x) == "number" and x or 0) > least or math.abs(type(y) == "number" and y or 0) > least
  if not moves then
    if S.mouseSince and now - (S.mouseSeen or 0) > 150 then S.mouseSince = nil end
    return S.mouseSince ~= nil
  end
  S.mouseSince, S.mouseSeen = S.mouseSince or now, now
  if now - S.mouseSince > 20000 then
    S.mouseOff = true
    vh.log(TAG .. ": the game says the player looks round without a stop: only the right stick is gone by")
    return false
  end
  return true
end

local function askPlugin(now)
  if S.plugin or S.asked >= 10 or now - S.askedAt < 1000 then return end
  S.askedAt, S.asked = now, S.asked + 1
  emit("hello", {})
  if S.asked == 10 then
    S.plugin = false
    vh.log(TAG .. ": " .. host.plugin .. " doesn't answer: it isn't in the mods folder beside ViceHook.dll, or was " ..
      "put there after the game started. Without it the camera is the game's own.")
    host.note(TAG .. ": " .. host.plugin .. " isn't loaded, so the camera is the game's own")
  end
end

local function startFlight(now)
  S.flying, S.look, S.status = true, false, nil
  S.mouseSince, S.page = nil, S.kind  -- (an open menu goes over to what he flies now)
  local says = try("VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED", S.car)
  says = type(says) == "number" and says > 15 and says < 400 and says or nil
  S.top = TOP[S.name] or says
  sendPicture(S.kind)
  vh.log(string.format("%s: flying a %s (%s; the game gives it %s m/s at most)", TAG, S.name or "?", S.kind,
    says and string.format("%.0f", says) or "no speed"))
  S.saidAt = now - 1000
end

local function endFlight()
  if not S.flying then return end
  S.flying, S.status = false, nil
  if host.gun then host.aim(nil) end
  S.gun, S.fires, S.gunAt = nil, nil, nil
  emit("state", {kind = 0, on = 0, look = 0, high = -1, say = 0})
end

-- Which vehicle, and is he at its controls? Four times a second, ten in flight.
local function findCraft(now)
  local me, car, drives
  if host.seat then
    me, car, drives = host.seat()
  else
    me = vh.native("PLAYER::PLAYER_PED_ID")
    car = me and vh.native("PED::GET_VEHICLE_PED_IS_USING", me, false) or nil
  end
  if car ~= S.car then
    endFlight()
    S.car, S.kind, S.name = car, nil, nil
    if car then S.kind, S.name = kindOf(car) end
  end
  local flies = S.kind ~= nil and drives
  if S.kind and drives == nil then flies = try("VEHICLE::GET_PED_IN_VEHICLE_SEAT", car, -1) == me end
  if flies and not S.flying then startFlight(now) elseif not flies then endFlight() end
end

-- A weapon out behind an aircraft (claus, Jan 1: "make this change to all the other cameras for every other vehicle so
-- the gun is available to use"). The air camera is worked out on the finished picture, which isn't what the game aims
-- from: it lets go, and the game's own camera under it is turned with the right stick, as the drift camera is. L1 and
-- R1 are the game's here (the rudder), so firing is what the game says it is. Asked of the game five times a second.
local function gunFrame(now, pad)
  if not host.gun then return end
  if now - (S.gunAt or -1e9) >= 200 then
    S.gunAt = now
    local was = S.gun
    S.gun, S.fires = nil, nil
    if pad and cfg.camera and not cfg.first and not S.aside and not S.stunt then S.gun, S.fires = host.gun() end
    if S.gun ~= was then
      S.saidAt = 0  -- (the air camera is told at once)
      if S.gun then S.gunTop = host.topOf(S.car) end
      if (S.gunSaid or 0) < 20 then
        S.gunSaid = (S.gunSaid or 0) + 1
        vh.log(TAG .. (S.gun and ": a weapon is out: the right stick aims"
          or ": the weapon is away: the air camera again"))
      end
    end
  end
  if S.gun then host.aim(S.fires and 3 or 2, pad and pad.rx or 0, pad and pad.ry or 0, S.gunTop, true, S.high)
  else host.aim(nil) end
end

local function flightFrame(now, pad)
  gunFrame(now, pad)
  local look = looking(now, pad)
  local aside = host.aside ~= nil and host.aside() == true
  local stunt = host.stunting ~= nil and host.stunting() == true
  local load = host.load and host.load() or 0
  if look ~= S.look or aside ~= S.aside or stunt ~= S.stunt or now - S.saidAt >= 100 then
    findCraft(now)
    if not S.flying then return end
    S.look, S.aside, S.stunt = look, aside, stunt
    local h = try("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", S.car, false)
    S.load, S.loadAt = load, now
    S.high = type(h) == "number" and h == h and h >= 0 and h < 5000 and h or nil
    sendState(now, S.high)
    askPlugin(now)
  elseif math.abs(load - (S.load or 0)) > 0.04 and now - S.loadAt >= 30 then
    -- (a pull comes on quicker than ten times a second; nothing else is asked of the game for it)
    local said = S.saidAt
    S.load, S.loadAt = load, now
    sendState(now, S.high)
    S.saidAt = said
  end
end

-- ---- the menu's pages ----------------------------------------------------------------------------------------------

-- What the menu changed, kept over the config file (saved as the menu closes, and a second after the last change)
local function keepMenu()
  if not S.saveMenuAt then return end
  S.saveMenuAt = nil
  local kept = {camera = chosen}
  for kind in pairs(KIND_NUMBER) do
    kept[kind] = {}
    for _, p in ipairs(PICTURE) do kept[kind][p[1]] = cfg[kind][p[1]] ~= base[kind][p[1]] and cfg[kind][p[1]] or nil end
  end
  host.keep(kept)
end

-- What a page of the host's reads and changes, for KIND ("helicopter" or "plane"). A change is in force at once, and
-- kept a second later.
function M.get(kind, name) return cfg[kind][name] end
function M.set(kind, name, v)
  local p = ROW[name]
  v = clamp(v, p[4], p[5])
  if math.abs(v - cfg[kind][name]) <= 1e-6 then return end
  cfg[kind][name] = tonumber(string.format("%.3f", v))
  S.saveMenuAt = vh.ticks() + 1000
  sendPicture(kind)
end
-- The ready-made picture a kind's settings are now (nil: none, they are the player's own); TO: that one from now on
function M.preset(kind, to)
  for _, p in ipairs(PRESETS) do
    if to == p[1] then
      for _, k in ipairs(PRESET_KEYS) do M.set(kind, k, presetValue(p, kind, k)) end
      return to
    end
  end
  for _, p in ipairs(PRESETS) do
    local same = true
    for _, k in ipairs(PRESET_KEYS) do same = same and math.abs(cfg[kind][k] - presetValue(p, kind, k)) <= 1e-6 end
    if same then return p[1] end
  end
  return nil
end
M.PRESETS = {}
for i, p in ipairs(PRESETS) do M.PRESETS[i] = p[1] end
function M.range(name) local p = ROW[name] return p[4], p[5], p[6] end  -- least, most, step
-- NAME "camera"; TO: nil only asks
function M.switch(name, to)
  if to == nil or to == cfg[name] then return cfg[name] end
  cfg[name] = to
  if name == "camera" then cfg.first, chosen = false, to end
  S.saveMenuAt = vh.ticks() + 1000
  return to
end
-- The view: 1 the air camera, 2 the game's own, 3 first person. TO: nil only asks. next: the one after, and its name.
M.VIEWS = {"Air camera", "Normal camera", "First person"}
function M.view(to)
  local now = cfg.first and 3 or cfg.camera and 1 or 2
  if not to or to == now then return now end
  cfg.first, cfg.camera = to == 3, to ~= 2  -- (out of first person by the game's own button it is the air camera again)
  S.saidAt = 0
  return to
end
function M.nextView()
  local to = M.view(M.view() % 3 + 1)
  return to, M.VIEWS[to]
end
function M.reset()
  host.keep(nil)
  S.saveMenuAt = nil
  loadSettings()
  sendPicture("helicopter")
  sendPicture("plane")
end

-- On every frame one of its pages is on the screen: whose settings it is on, "helicopter" or "plane", first those of
-- what he flies. TO: those from now on.
function M.shown(now, to)
  if now - S.pageAt > 300 then S.page = S.kind or S.page end
  S.pageAt = now
  S.page = to or S.page or "helicopter"
  if S.saveMenuAt and now >= S.saveMenuAt then keepMenu() end
  return S.page
end

-- How it goes in a line, and "good", "bad" or nil (neither)
function M.status(now)
  if S.plugin == false then return host.plugin .. " isn't loaded: the game's own camera", "bad" end
  if not S.flying then return "Get into a helicopter or a plane" end
  if not cfg.camera then return "Off: the game's own camera" end
  if cfg.first then return "First person" end
  if S.why then return "Can't run: " .. S.why, "bad" end
  if S.aside then return "Your phone is out: the game's own camera" end
  if not S.status or now - S.statusAt > 1500 then return "Waiting for " .. host.plugin end
  local st = S.status
  if st.why ~= "placed" then return "Waiting: " .. tostring(st.why) end
  return string.format("%s, %d km/h", S.name or S.kind, math.floor((tonumber(st.speed) or 0) * 3.6 + 0.5)), "good"
end

-- ---- events, the frame ---------------------------------------------------------------------------------------------

local function listen()
  on("plugin", function(_, v)
    local info = type(v) == "table" and v or {}
    if not S.plugin then vh.log(TAG .. ": " .. host.plugin .. " " .. tostring(info.build) .. " is there") end
    if S.plugin ~= true and tonumber(info.version) ~= PLUGIN_PROTOCOL then
      vh.log(TAG .. ": " .. host.plugin .. " isn't the one this mod came with: install the whole of it again")
    end
    S.plugin = true
    if S.flying then sendPicture(S.kind) end  -- (reloaded in flight: it has forgotten)
  end)

  on("flying", function(_, v)
    if type(v) ~= "table" then return end
    S.status, S.statusAt = v, vh.ticks()
    local why = v.ok == false and tostring(v.why) or nil
    if why and why ~= S.why then
      vh.log(TAG .. ": the air camera can't run: " .. why)
      host.note(TAG .. ": the camera is the game's own: " .. why)
    end
    S.why = why
  end)

  on("left", function() if cfg.first then M.view(1) end end)
end

function M.frame(now, pad)
  if S.saveMenuAt and now >= S.saveMenuAt then keepMenu() end
  if S.flying then return flightFrame(now, pad) end
  if now < S.lookAt then return end
  S.lookAt = now + 250
  findCraft(now)
  if S.kind then askPlugin(now) end
end

function M.rest()
  endFlight()
  S.car, S.kind, S.name, S.lookAt = nil, nil, nil, 0
end

function M.flying() return S.flying and S.kind or nil end
M.save = keepMenu

function M.stop()
  pcall(emit, "state", {kind = 0})
  pcall(keepMenu)
end

function M.start(by)
  host, TAG = by, by.tag
  host.plugin, host.events = host.plugin or "ViceFlight.asi", host.events or "viceflight:"
  loadSettings()
  listen()
  emit("hello", {})
  return M
end

M.KINDS = KINDS  -- (which vehicles are its own: for a host whose other parts must leave them alone)
function M.inside() return S, cfg end  -- (for the tests)
return M
