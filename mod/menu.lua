-- The one menu of the whole mod. A short first page (Cars, Bikes, Aircraft, Boats, Rally, Camera, Screen,
-- Options), and a page for each thing the player could be after. What belongs to a car is only on the Cars page and
-- what belongs to a bike only on the Bikes page, so no switch is ever a question of which it means.
--
-- Worked with the arrows, the D-pad or the mouse. Escape or Circle goes back a page, the cursor on the row that led
-- there. The line at the foot says what the row under the cursor does. What is set once and left (positions, the finer
-- numbers) is in config.lua only. panel.lua draws it and has the cursor.
--
-- With a rally stage or a recording on (C.locked) there is one short page and no more: what can be done with the stage.
-- No setting can be changed and no other page be reached until it is over.
local C = require("core")
local SET = require("settings")
local keys = require("keys")
local buttons = require("buttons")
local panel = require("panel")
local cfg, HAS = SET.cfg, C.HAS
local TAG = C.TAG
local G, W  -- the cars' side and gears (gears.lua), the bikes' side (wheelie.lua): given by main.lua, nil if one failed

local M = {extras = {}}  -- extras: the rally side and the air camera with their pages (M.add), in their order

local DIM, GOOD, WARN, BAD, SUN = 0xE8BFD4FF, 0x7DF5B0FF, 0xFFB000FF, 0xFF6B5BFF, 0xFFD45AFF
local STYLES = {"Sunset", "Analog", "Rev arc", "Minimal", "Retro LCD", "Rally bar"}
local CAMERAS = {[0] = "Game's own", "Drift", "In-car"}
local SHIFTS = {"Manual", "Automatic"}

local PAGES = {}        -- every page by its name (below)
local page = nil        -- the page shown (nil: the first one)
local closing = false   -- a row asked for the menu to close
local from = {}         -- the row each page was opened from

-- ---- the rows ------------------------------------------------------------------------------------------------------

local STEP = {gears = 1, bike_gears = 1, spacing = 0.05, top_speed_scale = 0.05, low_gear_torque = 0.1,
  shift_time = 0.02, engine_braking = 0.25, clutch_kick = 0.1, brake_strength = 0.1, cam_swing = 0.05, cam_lag = 0.5,
  cam_look_speed = 0.1, cam_aim_speed = 0.1,
  cam_distance = 0.25, cam_height = 0.1, cam_fov = 1, cam_smooth = 0.05, neck_track_distance = 5,
  neck_seat_height = 0.01,
  neck_seat_forward = 0.01, neck_hood_height = 0.05, neck_hood_forward = 0.05, neck_bumper_height = 0.05,
  bike_cam_distance = 0.2, bike_cam_height = 0.1, boat_cam_distance = 0.5, boat_cam_height = 0.1,
  boat_cam_steady = 10, boat_bow_height = 0.1, boat_bow_forward = 0.25,
  neck_bumper_forward = 0.05, wheelie_difficulty = 1, hop_height = 0.1, hop_height_bicycle = 0.1,
  hop_height_quad = 0.1, stunt_height = 10, stunt_momentum = 10,
  balance_point = 1, balance_point_bicycle = 1, balance_point_quad = 1,
  drag_bumper_height = 0.01,
  drag_angle = 1, drag_difficulty = 1, drag_cam_angle = 5, drag_cam_distance = 0.25, drag_cam_height = 0.1,
  airboat_push = 0.5, airboat_land = 5, airboat_steering = 5, airboat_grip = 0.25, airboat_spin_speed = 5,
  airboat_spin_cost = 5, boat_power = 10, boat_steering = 10}
local UNIT = {shift_time = " s", cam_distance = " m", cam_height = " m", cam_fov = "\u{B0}", cam_smooth = " s",
  neck_track_distance = " m",
  neck_seat_height = " m", neck_seat_forward = " m", neck_hood_height = " m", neck_hood_forward = " m",
  bike_cam_distance = " m", bike_cam_height = " m", boat_cam_distance = " m", boat_cam_height = " m",
  boat_cam_steady = " %", boat_bow_height = " m", boat_bow_forward = " m",
  neck_bumper_height = " m", neck_bumper_forward = " m", hop_height = " m", hop_height_bicycle = " m",
  hop_height_quad = " m", stunt_height = " m",
  stunt_momentum = " %", balance_point = "\u{B0}", balance_point_bicycle = "\u{B0}",
  balance_point_quad = "\u{B0}", drag_angle = "\u{B0}", drag_cam_angle = "\u{B0}", drag_cam_distance = " m",
  drag_cam_height = " m", drag_bumper_height = " m", airboat_land = " %", airboat_spin_cost = " %",
  boat_power = " %", boat_steering = " %"}

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function number(v)
  if math.type(v) == "integer" then return tostring(v) end
  local t = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
  return t == "-0" and "0" or t
end

-- Each row says what it does in a few words (TIP), for the line at the menu's foot.
local row = {}
M.row = row  -- (what the pages of the other parts are drawn with)

-- Words that no cursor stands on; VALUE at their right
function row.label(text, color, value) panel.row({kind = "label", text = text, color = color, value = value}) end
function row.line() panel.row({kind = "line"}) end
-- Something that is done at once
function row.button(text, tip, value) return (panel.row({kind = "action", text = text, tip = tip, value = value})) end
-- The same, but it asks once more first: WARN is what is lost
function row.sure(id, text, tip, warn, value)
  local r = {kind = "action", text = text, tip = tip, value = value}
  local done = panel.sure(id, (panel.row(r)))
  if panel.asks(id) and r.i == panel.hot then r.text, r.tip, r.value = "Sure? Press again", warn, nil end
  return done
end
-- A switch over any value: what it is now
function row.check(text, on, tip)
  local r = {kind = "switch", text = text, tip = tip, on = on == true}
  if panel.row(r) then r.on = not r.on end
  return r.on
end
-- A setting's switch, kept as it changes. FLIP: the setting is the other way round. True if it was changed.
function row.switch(key, text, tip, flip)
  local on = row.check(text, cfg[key] ~= (flip == true), tip)
  return SET.keep(key, on ~= (flip == true))
end
-- A slider over any value, from LOW to HIGH in steps; it stops at both ends
function row.slide(text, v, low, high, step, tip, unit)
  local r = {kind = "slider", text = text, tip = tip}
  local _, way = panel.row(r)
  if way ~= 0 then
    v = clamp(low + math.floor((v - low) / step + 0.5 + way) * step, low, high)
    if math.type(step) == "integer" then v = math.floor(v + 0.5)
    else v = tonumber(string.format("%.4f", v)) + 0.0 end
  end
  r.value, r.part = number(v) .. (unit or ""), (v - low) / (high - low)
  return v, way ~= 0
end
-- A slider whose left end is something else than a number (WORD: "Off"): a switch and its slider on one row. V: nil or
-- false for that end, else from LOW to HIGH in steps. The new one (nil: that end), and whether it was moved.
function row.zero(text, v, low, high, step, tip, unit, word)
  local r = {kind = "slider", text = text, tip = tip}
  local _, way = panel.row(r)
  local last = math.floor((high - low) / step + 0.5) + 1
  local at = v and clamp(math.floor((v - low) / step + 0.5) + 1, 1, last) or 0
  local to = clamp(at + way, 0, last)
  if to ~= at then
    v = to > 0 and low + (to - 1) * step or nil
    if v and math.type(step) ~= "integer" then v = tonumber(string.format("%.4f", v)) + 0.0 end
  end
  r.value, r.part = v and number(v) .. (unit or "") or word or "Off", to / last
  return v or nil, to ~= at
end
-- A setting's, over its whole range. A value is only kept when the player moved it, never because the menu was opened.
function row.slider(key, text, tip)
  local r = SET.RANGES[key]
  local got, moved = row.slide(text, cfg[key], r[1], r[2], STEP[key], tip, UNIT[key])
  if not moved then return false end
  if math.type(cfg[key]) == "float" then got = got + 0.0 end
  return SET.keep(key, got)
end
-- The same for a share, in percent
function row.percent(key, text, tip)
  local r = SET.RANGES[key]
  local low, high = math.floor(r[1] * 100 + 0.5), math.floor(r[2] * 100 + 0.5)
  local got, moved = row.slide(text, math.floor(cfg[key] * 100 + 0.5), low, high, 5, tip, " %")
  if moved then SET.keep(key, got / 100) end
end
-- One of a few, by name (from 1, or from 0): left, right and Cross go through them and round. The new one, or nil.
function row.pick(text, names, was, tip)
  local r = {kind = "pick", text = text, tip = tip}
  local _, way = panel.row(r)
  local low = names[0] and 0 or 1
  local now = (was + way - low) % (#names - low + 1) + low
  r.value = tostring(names[now])
  return now ~= was and now or nil
end
-- Into a page, the cursor on its top row. VALUE: how that part stands
function row.page(name, text, tip, value, icon)
  if not panel.row({kind = "page", text = text, tip = tip, value = value, icon = icon}) then return false end
  M.go(name)
  return true
end
-- ---- what the player is on -----------------------------------------------------------------------------------------

local NAMES = {car = "Car", motorbike = "Motorbike", quad = "Quad", bicycle = "Bicycle"}
-- One line at the top: what is wrong if anything is, else what the mod takes the vehicle for. That is what decides
-- between the key and the kick, so it is said outright.
local function status()
  if C.rival then return "Off: take " .. C.rival .. " out, it is built in", BAD end
  if C.plugin == nil then return "Waiting for ViceUnleashed.asi...", DIM end
  if C.plugin == false then return "ViceUnleashed.asi missing: no limiter, no cameras", BAD end
  if (tonumber(C.pluginInfo.version) or 1) < C.PROTOCOL then return "ViceUnleashed.asi is old: update it", WARN end
  if not G then return "The car side stopped: ViceHook.log says why", BAD end
  if not W then return "The bike side stopped: ViceHook.log says why", BAD end
  local S = G.S
  local v = S.car and C.nowOn(S.car)
  if not v then return "On foot: get in a car or on a bike", DIM end
  local what = (NAMES[v.kind] or "Not a car or a bike") .. (v.name and ": " .. v.name or "")
  if v.skip then return what .. ", left alone (config.lua)", DIM end
  for _, e in ipairs(M.extras) do
    if e.status then
      local says, color = e.status(v)
      if says then return says, color end
    end
  end
  if v.kind == "other" then return what .. ", left alone", DIM end
  if not v.sure then return (v.name or "This") .. ": car or bike? Engine left to the game", WARN end
  if S.capRefused then return what .. ", its limiter can't be set", WARN end
  if C.kickWaiting(S.car) then return what .. ", engine off: kick it over", SUN end
  if S.engineCut then return what .. ", engine off: turn the key", SUN end
  if cfg.block_buttons and S.on and S.buttonsReach == false then
    return what .. ", PlayStation pad needs SDL3", WARN
  end
  if C.leftover then return "Take the old ViceShift / ViceThrottle.asi out", WARN end
  if cfg.block_buttons and S.on and not C.hooked then
    return what .. ", this pad's buttons can't be hidden", WARN
  end
  return what, GOOD
end

-- The gears as they are now, so the sliders show what they do
local function gearLine(bikes)
  if not G then return end
  local S = G.S
  if not (S.car and S.ready) or S.skip or S.bike ~= bikes then return end
  if G.HAND.NATIVE.live then return row.label(string.format("The game's own %d gears", S.n)) end
  local tops, n = {}, math.min(S.n, #S.tops)
  for i = 1, n do tops[i] = tostring(math.floor(G.toUnits(S.tops[i]) + 0.5)) end
  if n > 7 then tops = {n .. " gears, " .. tops[1], "...", tops[n]} end
  row.label(S.name or "Now", nil, table.concat(tops, ", ") .. " " .. G.unitName())
end
local function regear() if G then G.S.ready = false end end  -- the gears are spread again on the next frame

-- ---- the pages -----------------------------------------------------------------------------------------------------

-- [name] = {title, up: the page Back goes to (or what says which; nil: the first one), status: the line under the
-- title, or what gives it and its colour, draw: its rows, foot: what gives a line in the tip's place}

-- A row's tip that says its quick button too (COMBO: nil for none), where the line fits the foot
local function quick(combo, says, plain)
  if not combo then return plain end
  says = says .. C.buttons(table.concat(combo, "+"))
  return #says <= 50 and says or plain
end
-- Who shifts, for the cars or for the bikes
local function shifts(key, tip)
  local new = row.pick("Gears", SHIFTS, cfg[key] and 1 or 2, tip)
  if new then SET.keep(key, new == 1) end
end

-- (every vehicle's page goes the same way down: its tricks, how it drives, and last what is set once. Every setting
-- is in one place only (claus, Dec 31): all that is a camera's is under Camera, and nowhere else. Each page fits the
-- menu without scrolling: a row below the last one shown is a row nobody finds.)
PAGES.cars = {title = "Cars", draw = function()
  row.page("drag", "Drag racing", "Launch the car into a wheelie and hold it", cfg.drag and "On" or "Off")
  shifts("manual_cars", quick(cfg.toggle_combo, "Who shifts. Quick: ", "Who shifts: you, or the game"))
  if cfg.manual_cars then
    row.page("gearing", "Gear settings", "How many gears, how long, the clutch, stalling")
    row.switch("race", "Race mode", "Grip driving: no drift torque, no drift help")
    row.page("drift", "Brakes and drift", "Brakes, engine braking, drifting")
  end
  row.page("key", "Starting the car", "Turn the key, its sound, the engine off by hand",
    cfg.ignition and "Key" or "Instant")
end}

-- (its first rows in the order of the bikes' Wheelie settings)
PAGES.drag = {title = "Drag racing", up = "cars", draw = function()
  if row.switch("drag", "Drag wheelies", "Stand still: brake + throttle, let the brake go") then keys.bind() end
  if not cfg.drag then return end
  row.slider("drag_difficulty", "Difficulty", "Now: " .. SET.LEVEL_NAME[cfg.drag_difficulty])
  row.slider("drag_angle", "Wheelie angle", "How high the nose rides, as far as the bumper lets it")
  row.percent("drag_steering", "Wheelie steering", "How well you turn with the front up. 0: as in the game")
  row.switch("drag_flip", "Flip over when too far back", "Off: the front only drops, the car never flips")
  row.page("bumper", "Back bumper", "It touches the road, and what that costs", cfg.drag_bumper and "On" or "Off")
end}

PAGES.bumper = {title = "Back bumper", up = "drag", draw = function()
  row.switch("drag_bumper", "Bumper hits the road", "The nose stops where the bumper touches")
  if not cfg.drag_bumper then return end
  row.switch("drag_damage", "Bumper damage", "A hard hit or a long scrape hurts the car's body")
  row.slider("drag_bumper_height", "Bumper height", "Still in the road: up. Stops too early: down")
end}

PAGES.dragcam = {title = "Wheelie camera", up = "camera", draw = function()
  row.switch("drag_cam", "Wheelie camera", "Low and from the side while the front is up")
  if not cfg.drag_cam then return end
  row.slider("drag_cam_distance", "Distance", "How far from the car the camera sits")
  row.slider("drag_cam_height", "Height", "How high above the car the camera sits")
  row.slider("drag_cam_angle", "Angle", "0: straight behind. Minus: the car's left side")
end}

PAGES.key = {title = "Starting the car", up = "cars", draw = function()
  if row.switch("ignition", "Turn the key to start", "Left stick round in a half circle starts the car") then
    keys.bind()
  end
  if not cfg.ignition then return end
  row.switch("starter_sound", "Starter sound", "The key cranks the game's starter. Off: instant")
  row.switch("ignition_off", "Engine off by hand", "Standing still, pedals out: stick a full circle")
end}

PAGES.gearing = {title = "Gears", up = "cars", draw = function()
  if cfg.native_gears and not (G and G.HAND.NATIVE.live) then
    row.label("The game's own gearbox is on: its gears")
  else
    gearLine(false)
  end
  local count, moved = row.zero("Number of gears", not cfg.car_gears and cfg.gears, 2, 10, 1,
    "All the way left: as many as each car has", nil, "Each car's own")
  if moved then
    SET.keep("car_gears", count == nil)
    if count then SET.keep("gears", count) end
    regear()
  end
  if row.slider("top_speed_scale", "Gear length", "Higher: every gear runs to a higher speed") then regear() end
  if row.slider("spacing", "Gear spread", "Lower: shorter, punchier low gears") then regear() end
  row.slider("shift_time", "Shift time", "How long a shift cuts the drive")
  row.switch("neutral", "Neutral under 1st", "Stopped in 1st, shift down: N. Shift up: 1st")
  row.page("clutch", "Clutch and stalling", "The clutch, rev-matching, too high a gear")
end}

PAGES.clutch = {title = "Clutch and stalling", up = "gearing", draw = function()
  local where = cfg.pad_clutch ~= "" and C.button(cfg.pad_clutch) or (cfg.key_clutch ~= "" and cfg.key_clutch)
  if row.switch("clutch", "Clutch" .. (where and " on " .. where or ": no button set"),
     "Hold to free the engine, let go for a kick") then
    SET.check()  -- (its button may be one of a pair's)
    keys.bind()
  end
  if cfg.clutch then row.slider("clutch_kick", "Clutch kick", "How hard the car kicks as the clutch comes up") end
  row.switch("rev_match", "Rev-match downshifts", "Downshifts blip the throttle: no jolt")
  local heavy = not cfg.lug and 1 or cfg.stall and 3 or 2
  local new = row.pick("Too high a gear", {"No effect", "Bogs", "Bogs and stalls"}, heavy,
    "Pulls weakly, and at a crawl the engine can stall")
  if new then
    SET.keep("lug", new > 1)
    if new > 1 then SET.keep("stall", new == 3) end
  end
end}

PAGES.drift = {title = "Brakes and drift", up = "cars", draw = function()
  row.slider("brake_strength", "Brake strength", "How hard the brakes bite. 1 is the game's own")
  row.slider("engine_braking", "Engine braking", "How much the car slows when you lift off")
  if not cfg.race then
    row.slider("low_gear_torque", "Drift torque", "Extra pull in the low gears, for drifting")
    row.switch("handbrake_assist", "Handbrake drift assist", "The handbrake keeps the tail out and the speed up")
  end
  if cfg.spawn_point then
    row.switch("spawn_fix", "Fix car on respawn (L1 + up)", "Going back to your spawn point repairs the car")
  end
end}

-- The wheelie's two switches as one choice
local WHEELIES = {"Game's own", "Automatic", "You balance"}
local WHEELIE_TIPS = {"The game's own, with no dial", "Hold the stick back: it balances itself",
  "You hold the balance yourself, on the dial"}
PAGES.bikes = {title = "Bikes", status = function()
  if W and W.S.keys and not W.S.guide then return W.keysSay() end  -- (ridden on the keyboard: what its keys do)
end, draw = function()
  local how = not cfg.wheelies and 1 or cfg.wheelie_auto and 2 or 3
  local new = row.pick("Wheelies", WHEELIES, how, how == 2 and W and W.S.keys and
    "Hold the lean back key: it balances itself" or WHEELIE_TIPS[how])
  if new then
    SET.keep("wheelies", new > 1)
    if new > 1 then SET.keep("wheelie_auto", new == 2) end
  end
  if cfg.wheelies then
    row.page("wheelie", "Wheelie settings", cfg.wheelie_auto and "The angle it holds, steering" or
      "Difficulty, angle, steering")
  end
  local kind = W and W.S.kind and W.S.kind.name
  local key = kind == "bicycle" and "hop_height_bicycle" or kind == "quad" and "hop_height_quad" or "hop_height"
  local range = SET.RANGES[key]
  local high, moved = row.zero("Bunny hop", cfg.hop and cfg[key], range[1], range[2], STEP[key], W and W.S.keys and
    "How high. Hold its key longer, let go to jump" or "How high. Flick the left stick from bottom to top", " m")
  if moved then
    SET.keep("hop", high ~= nil)
    if high then SET.keep(key, high) end
  end
  shifts("manual_bikes", "Who shifts: you, or the game")
  gearLine(true)
  if cfg.manual_bikes then
    if row.slider("bike_gears", "Number of gears", "How many gears every bike gets") then regear() end
  end
  row.switch("kickstart", "Kick to start", W and W.S.keys and
    "Hold the throttle: lean key forward, then back" or "Hold the throttle: left stick up, then down")
end}

PAGES.wheelie = {title = "Wheelies", up = "bikes", draw = function()
  local auto = cfg.wheelie_auto  -- (nothing to balance: no difficulty, no flip, and the stick alone lifts the front)
  if not auto and
     row.slider("wheelie_difficulty", "Difficulty", "Now: " .. SET.LEVEL_NAME[cfg.wheelie_difficulty]) then
    SET.applyLevel()
  end
  row.slider(W and W.angleKey() or "balance_point", "Wheelie angle",
    (auto and "The angle it holds" or "How high the front rides") .. ". Over 35\u{B0} you lose speed")
  row.percent("wheelie_steering", "Wheelie steering", "How well you turn with the front up. 0: as in the game")
  if not auto then
    row.switch("loop_out", "Flip over when too far back", "Off: the front only drops, the bike never flips")
  end
  if not auto then
    row.switch("wheelie_assist", "Wheelie start assist", W and W.S.keys and
      "Always on when you ride on the keyboard" or "Full throttle + stick back lifts the front wheel")
  end
  row.switch("stoppie_assist", "Stoppie start assist", W and W.S.keys and
    "Always on when you ride on the keyboard" or "Hard brake + stick forward lifts the back wheel")
end}

local function camera() return cfg.cam_inside and 2 or cfg.drift_cam and 1 or 0 end
local function camWhy()
  local was = camera()
  return G and was == 1 and G.HAND.oneWhy() or (G and was == 2 and G.HAND.IN.told and "ViceHook.log says why")
end
local function camStatus()
  local why = camWhy()
  if why then return "Not working: " .. why, WARN end
  if cfg.cam_smooth > 0 and C.plugin and not (C.pluginInfo and C.pluginInfo.smooth == true) then
    return "Restart the game for smooth switching", WARN
  end
end
-- Every camera there is, each vehicle's with its settings on a page of its own, and under them what they share. The
-- page is full: what is wrong stands under its title.
PAGES.camera = {title = "Camera", status = camStatus, draw = function()
  row.page("carcam", "Car camera", "The drift camera and the in-car view", CAMERAS[camera()])
  row.page("bikecam", "Bike camera", "Drift camera and first person on bikes", M.camName("bike"))
  row.page("boatcam", "Boat camera", "Behind the boat, first person or the bow", M.camName("boat"))
  for _, e in ipairs(M.extras) do
    local c = e.camera
    if c then row.page(c.page, c.label, c.tip, c.sum and c.sum()) end
  end
  if cfg.drag then
    row.page("dragcam", "Drag wheelie camera", "While a drag car's front is up", cfg.drag_cam and "On" or "Off")
  end
  row.page("swing", "Swing and field of view", "Shared by the drift, bike and boat cameras")
  -- (every vehicle's: from one view to the next the picture glides. The plugin's to do, on every frame drawn; an
  -- older one in the game's memory can't)
  row.slider("cam_smooth", "Smooth switching", "Views glide into each other. 0: they cut")
  -- (the camera keeps out of the world (claus, Dec 30: "implement something so the camera doesn't clip with the
  -- objects around the world"): one switch for every camera the mod places. The plugin's to do, with ViceHook's ray:
  -- where it can't, the row's own tip says why)
  local info = C.plugin and C.pluginInfo
  local tip = "Every camera of the mod's stays out of walls, roofs and the ground"
  if cfg.cam_walls and info and info.walls == nil then
    tip = "Restart the game once: the plugin in its memory is an older one"
  elseif cfg.cam_walls and info and info.walls == false then
    tip = "Needs ViceHook 0.32 or newer"
  end
  row.switch("cam_walls", "Avoid walls", tip)
end}

PAGES.swing = {title = "Swing and view", up = "camera", draw = function()
  row.label("For the drift, bike and boat cameras")
  row.slider("cam_fov", "Field of view", "Wider shows more and feels faster")
  row.slider("cam_swing", "Swing", "How far the camera swings out in a slide")
  row.slider("cam_lag", "Swing speed", "How quickly the camera follows a slide")
  if C.plugin and C.pluginInfo and C.pluginInfo.orbit ~= true then
    row.label("Restart the game once to turn the camera with the right stick", WARN)
  end
  row.slider("cam_look_speed", "Look speed", "How fast the right stick turns the camera")
  row.slider("cam_aim_speed", "Aim speed", "The same with a weapon out. L1 takes it out with Clutch off")
end}

-- The cameras of CLASS ("bike", "boat") as the menu writes them, and the one picked
local function camNames(class)
  local names = {}
  for i, n in ipairs(G and G.HAND.cams(class) or {}) do names[i] = n:sub(1, 1):upper() .. n:sub(2) end
  return names
end
function M.camName(class) return camNames(class)[cfg[class .. "_view"]] end
-- The row that picks it. In that very vehicle it is what the quick button does.
local function camPick(class, tip)
  local new = row.pick("Camera", camNames(class), cfg[class .. "_view"], quick(cfg.view_combo, "Next camera: ", tip))
  if not (new and G) then return end
  if G.S.class == class then G.HAND.viewTo(new) else SET.keep(class .. "_view", new) end
end
PAGES.bikecam = {title = "Bike camera", up = "camera", draw = function()
  camPick("bike", "The view while you ride")
  if cfg.bike_view ~= 2 then return end
  row.slider("bike_cam_distance", "Distance", "How far behind the bike the camera sits")
  row.slider("bike_cam_height", "Height", "How high above the bike the camera sits")
end}
PAGES.boatcam = {title = "Boat camera", up = "camera", draw = function()
  camPick("boat", "The view while you drive a boat")
  if cfg.boat_view == 2 then
    row.slider("boat_cam_distance", "Distance", "Metres behind the stern, on small and big boats")
    row.slider("boat_cam_height", "Height", "Metres over the highest part of the boat")
    row.slider("boat_cam_steady", "Wave smoothing", "How little the waves move the camera. 0: it rides along")
  elseif cfg.boat_view == 4 then
    if G and G.S.class == "boat" and not G.HAND.bowCan() then row.label("Restart the game for the bow view", WARN) end
    row.slider("boat_bow_height", "Bow height", "Higher or lower")
    row.slider("boat_bow_forward", "Bow forward", "Forward, or back over the deck")
  end
end}

-- All the cameras on one row, for the short page of a stage: those that the quick button goes through.
function M.cameraRow()
  if not G or not G.S.class or not G.S.car then return end
  local H = G.HAND
  local names = {}
  for i, n in ipairs(H.cams()) do names[i] = n:sub(1, 1):upper() .. n:sub(2) end
  local new = row.pick("Camera", names, H.viewNow(), quick(cfg.view_combo, "Also while you drive: ",
    "The view for the rest of the stage, and after"))
  if new then H.viewTo(new) end
end

local function driftRows()
  row.slider("cam_distance", "Distance", "How far behind the car the camera sits")
  row.slider("cam_height", "Height", "How high above the car the camera sits")
  row.switch("cam_fit", "Fit to vehicle", "Further back and higher on a truck. The sliders are for a normal car")
  row.switch("cam_reverse", "Reverse view", "The view turns round while you back up")
end

local function insideRows()
  if not G then return end
  local H = G.HAND
  local views = {}
  for i, v in ipairs(H.VIEWS) do views[i] = v[1] end
  local view = row.pick("View", views, H.VIEWS[cfg.neck_view] and cfg.neck_view or 1,
    "Where the camera sits: seat, hood or bumper")
  if view then SET.keep("neck_view", view) end
  -- (the hood and the bumper are fixed to the car: where they sit is all there is to set)
  if cfg.neck_view == 2 then
    row.slider("neck_hood_height", "Height", "Higher or lower")
    row.slider("neck_hood_forward", "Forward", "Forward or back")
    return
  elseif cfg.neck_view == 3 then
    row.slider("neck_bumper_height", "Height", "Higher or lower")
    row.slider("neck_bumper_forward", "Forward", "Forward or back")
    return
  end
  -- ready-made settings, the calmest first; each keeps what the player changed in it ("yours")
  local names, tip = {}, ""
  for i, p in ipairs(H.PRESETS) do names[i] = p[1] .. (H.PRE.own[p[1]] and " (yours)" or "") end
  local label = "Preset: " .. names[H.PRE.sel]
  for _, t in ipairs(H.PRESET_TIPS) do if label:sub(1, #t[1]) == t[1] then tip = t[2] break end end
  local preset = row.pick("Preset", names, H.PRE.sel, tip)
  if preset then H.presetSet(preset) end
  -- (the plugin in the game's memory may be one from before the smoothing and the inertia: the row's own tip says so)
  local info = C.plugin and C.pluginInfo
  row.percent("neck_smooth", "Smoothing", info and info.inertia == nil and
    "Restart the game once: the plugin in its memory is an older one" or
    "How softly the head moves. 0: as it was")
  row.page("following", "Following", "How the view turns with the slide and the road")
  row.page("head", "Head and position", "The head's movement, and where the camera sits")
  if row.sure("presets", "Reset presets", "Every preset back to its built-in values",
     "Your own preset values will be lost") then
    H.presetReset()
    C.note(TAG .. ": in-car presets back to default")
  end
end

-- One row picks the car's camera, so two of them can never be on at once; under it that camera's settings
PAGES.carcam = {title = "Car camera", up = "camera", status = camStatus, draw = function()
  local was = camera()
  local new = row.pick("Camera", CAMERAS, was, quick(cfg.view_combo, "Next camera: ", "The view while you drive a car"))
  if new then
    if G then G.S.camWait = nil end
    SET.keep("drift_cam", new == 1)
    SET.keep("cam_inside", new == 2)
    if G and new ~= 1 then G.camOff() end
    was = new
  end
  if was == 1 then driftRows() elseif was == 2 then insideRows() end
end}

PAGES.following = {title = "Following", up = "carcam", draw = function()
  row.switch("neck_slide", "Slide following", "The head turns to where the car slides")
  if cfg.neck_slide then
    row.percent("neck_slide_amount", "Slide amount", "How far the head turns in a slide")
    row.percent("neck_slide_speed", "Slide speed", "How fast the view follows a slide. 100: NeckFX")
    row.percent("neck_slide_from", "Slide starts at", "How much slide before the view turns. 0: at once")
  end
  row.switch("neck_track", "Track following", "The head turns into the bend you are on")
  if cfg.neck_track then
    row.percent("neck_track_amount", "Track amount", "How far the head turns into a bend")
    row.percent("neck_track_speed", "Track speed", "How fast the view turns into a bend")
    row.slider("neck_track_distance", "Track distance", "How many metres ahead it looks")
  else
    row.percent("neck_steering", "Steering following", "How far the head turns with the front wheels")
    row.percent("neck_steer_speed", "Steering speed", "How fast the view follows the front wheels")
  end
end}

PAGES.head = {title = "Head and position", up = "carcam", draw = function()
  row.percent("neck_inertia", "Inertia", "How far the car's swing throws the head. 0: NeckFX's own")
  row.percent("neck_lean", "Lean in corners", "How far the head is pushed sideways in a corner")
  row.percent("neck_tilt", "Head tilt", "How much the view tilts with that lean")
  row.percent("neck_push", "Braking and power", "How far the head goes forward and back")
  row.percent("neck_bumps", "Bumps", "How much the head moves over bumps")
  row.slider("neck_seat_height", "Seat height", "The head higher or lower")
  row.slider("neck_seat_forward", "Seat forward", "The head forward or back")
end}

-- Two rows (claus, Jan 1: "I want the dial, and then I want score, and then that score turns to score for all the
-- different game modes"): each stands for what is shown of its kind, whatever he drives.
PAGES.screen = {title = "Screen", draw = function()
  -- (the gear panel's look, and with it the balance dial: off is neither)
  local styles = {[0] = "Off", table.unpack(STYLES)}
  local style = row.pick("Dial", styles, cfg.gear_panel and cfg.panel_style or 0,
    "The gear panel's look. Off: no wheelie dial either")
  if style then
    SET.keep("gear_panel", style > 0)
    SET.keep("balance_dial", style > 0)
    if style > 0 then SET.keep("panel_style", style) end
  end
  local was = cfg.drift_score and cfg.wheelie_length  -- (one of them off in config.lua: a press is both on)
  local on = row.check("Score", was, "Drift points, wheelie metres, stunts in the air")
  if on ~= was then
    SET.keep("drift_score", on)
    SET.keep("wheelie_length", on)
  end
end}

local OFF = "Everything is off: the game as it comes"
PAGES.options = {title = "Options", status = function() if not cfg.mod_on then return OFF, SUN end end,
  draw = function()
  if row.switch("mod_on", TAG, "The whole mod, on or off") then
    C.note(cfg.mod_on and TAG .. " ON" or TAG .. " OFF: the game as it comes")
  end
  if not cfg.mod_on then return end
  local units = row.pick("Speed in", {"km/h", "mph"}, cfg.units == "mph" and 2 or 1,
    "Everywhere the mod shows a speed")
  if units then SET.keep("units", units == 2 and "mph" or "kmh") end
  -- every rumble of the mod's on one row: how strong (settings.lua, rumble)
  local buzz, moved = row.zero("Rumble", cfg.limiter_buzz and cfg.buzz_strength, 0.25, 3.0, 0.25,
    "How hard the pad shakes: shifts, stalls, stunts")
  if moved then
    SET.keep("limiter_buzz", buzz ~= nil)
    if buzz then SET.keep("buzz_strength", buzz) end
  end
  row.page("buttons", "Buttons", "Change the pad's buttons and the keyboard's keys")
  if row.sure("all", "Reset all settings", "Every setting back to the config file's value",
     "What you set in this menu will be lost") then
    SET.reset()
    if G then G.reset() end
    if W then W.reset() end
    for _, e in ipairs(M.extras) do if e.reset then e.reset() end end
    keys.bind()
    C.note(TAG .. ": every setting is back at its default")
  end
end}

for k, p in pairs(buttons.pages(M, function()
  SET.check()
  keys.bind()
  if G then G.rebound() end
  M.held()
end)) do PAGES[k] = p end

-- The first page, with how each part stands beside its name
local FIRST = {title = TAG, status = function()
  if not cfg.mod_on then return OFF, SUN end
  return status()
end, draw = function()
  if not cfg.mod_on then return row.page("options", "Options", "Turn the mod back on here", "Mod is off", "options") end
  row.page("cars", "Cars", "Drag racing, gears, brakes, drifting, the key", SHIFTS[cfg.manual_cars and 1 or 2], "cars")
  row.page("bikes", "Bikes", "Wheelies, the bunny hop, gears, the kick",
    SHIFTS[cfg.manual_bikes and 1 or 2], "bikes")
  row.page("camera", "Camera", "Every camera, for cars, bikes, boats, aircraft", CAMERAS[camera()], "camera")
  for _, e in ipairs(M.extras) do row.page(e.name, e.label, e.tip, e.sum and e.sum(), e.name) end
  row.page("screen", "Screen", "The dial and the score",
    cfg.gear_panel and STYLES[cfg.panel_style] or "No dial", "screen")
  row.page("options", "Options", "Mod on or off, km/h or mph, rumble, buttons, reset", nil, "options")
end}

-- ---- the window ----------------------------------------------------------------------------------------------------

M.LOCKED = "rally"  -- the page there is while a stage is on

-- To another page, the cursor on its top row
function M.go(name)
  if not PAGES[name] or name == page then return end
  from[name] = panel.hot
  page = name
  panel.to(1)
end
local function back()
  if C.locked then closing = true return end  -- (a stage's page is the only one)
  local was = page
  if not was then closing = true return end
  local up = PAGES[was].up
  if type(up) == "function" then up = up() end
  page = up and PAGES[up] and up or nil
  panel.to(from[was] or 1)
end

-- Are the menu's own buttons being pressed (all but its arrow down)? Then the arrow moves nothing in it.
local ARROW = {up = true, down = true, left = true, right = true}
local function combing()
  local pad, combo = C.pad(), cfg.menu_combo
  if not (pad and combo) then return false end
  local arrow = false
  for _, b in ipairs(combo) do
    if ARROW[b] then arrow = true elseif pad[b] ~= true then return false end
  end
  return arrow
end

function M.draw()
  if C.old then M.shut() end
  if not C.menuOpen then return end
  if C.locked then
    if page ~= M.LOCKED then page = M.LOCKED panel.to(1) end
  elseif page and page ~= "options" and not cfg.mod_on then page = nil panel.to(1) end
  local still = buttons.waits(C.now)
  local function how()
    local p = page and PAGES[page] or FIRST
    local says, color = p.status, nil
    if type(says) == "function" then says, color = says() end
    local title = p.title
    if type(title) == "function" then title = title() end
    return {title = title, status = says, status_color = color, home = page == nil, stage = C.locked == true,
      still = still, mute = combing()}
  end
  panel.begin(how())
  if still then
    -- (Circle is a button like the others for the row that waits; Escape and Backspace end the wait)
    if buttons.on and not buttons.keys and panel.wantsOut() then buttons.stop(C.now) end
  elseif panel.wantsBack() then
    back()
    if closing then return M.shut() end
    panel.again(how())
  end
  for _ = 1, 6 do  -- (a row that leads to another page: that one is drawn in the same frame)
    local was = page
    local p = was and PAGES[was] or FIRST
    if p.part then
      -- (a page of a part that can fail by itself: that part is stopped, never the menu)
      local good, err = pcall(p.draw)
      if not good then
        page = nil
        panel.to(1)
        M.failed(p.part, err)
      end
    else
      p.draw()
    end
    if closing then return M.shut() end
    if page == was then break end
    panel.again(how())
  end
  local said, color
  local p = page and PAGES[page]
  if p and p.foot then said, color = p.foot() end
  C.drew = true
  local left, top, right = panel.finish(said, color)
  for _, e in ipairs(M.extras) do if e.beside then e.beside(left, top, right) end end
end

-- ---- opening and closing -------------------------------------------------------------------------------------------

local CAN = HAS.draw and vh.has("draw.text") and vh.has("draw.poly") and vh.has("key_pressed")

function M.shut()
  if not C.menuOpen then return end
  buttons.stop(C.now)
  C.menuOpen, closing, page = false, false, nil
  for _, e in ipairs(M.extras) do if e.shut then e.shut() end end
end
local function show(name)
  C.menuOpen, closing, page, from = true, false, name, {}
  panel.open()
  -- (the first page opens with the cursor on what he is in: Bikes, Aircraft, Boats)
  local S = G and G.S
  local v = not name and S and S.car and C.nowOn(S.car)
  local at = v and (C.isBike(v.kind) or v.kind == "bicycle") and 2 or 1
  for i, e in ipairs(M.extras) do if e.here and e.here() then at = 3 + i end end
  panel.to(cfg.mod_on and at or 1)
end

function M.toggle()
  if not CAN then return vh.notify(TAG .. ": this ViceHook can't draw its menu (needs 0.24 or newer)") end
  if C.old then return C.oldSaid() end  -- (the old version opens its own menu on the same key, in the same place)
  if C.menuOpen then return M.shut() end
  if C.paused or C.shy then return end  -- (not over the pause menu, the map or one of the game's hold menus)
  -- (with a stage on it opens on the rally side's page: that is what he is after; back from there is the first page)
  local at
  for _, e in ipairs(M.extras) do at = at or cfg.mod_on and e.first and e.first() end
  show(at and PAGES[at] and at or nil)
end

-- From the pad: pad_menu's buttons held together for half a second open it, and close it again, once for each hold.
-- Closing it so, the combo's arrow works the open menu as well and moves the row under the cursor. So the settings
-- are noted as the first of the combo's buttons that work the menu goes down, before the menu sees it, and put back
-- when the combo closes the menu.
local HOLD_MS = 500
local WORKS = {up = true, down = true, left = true, right = true, a = true, b = true}
local since, done, kept
-- What is held in this moment was pressed for a row that waited: it is no combo until it is let go
function M.held() since, done, kept = nil, true, nil end
function M.combo(now)
  if buttons.waits(now) then return M.held() end
  local combo = cfg.menu_combo
  local pad = combo and not C.paused and C.pad() or nil
  local all, works = pad ~= nil, false
  if pad then
    for _, b in ipairs(combo) do
      all = all and pad[b] == true
      works = works or (pad[b] == true and WORKS[b] == true)
    end
  end
  if not (works or all) then kept = nil
  elseif C.menuOpen and not kept and not done then kept = SET.snapshot() end
  if not all then
    since, done = nil, false
    return
  end
  -- (with the phone out D-pad up is the phone's, whatever is held with it)
  if not C.menuOpen and pad.up and C.phoneOpen() then since, done = nil, true return end
  since = since or now
  if done or now - since < HOLD_MS then return end
  done = true
  local was = C.menuOpen and kept
  M.toggle()
  if was and SET.restore(was) and G then
    G.HAND.presetLoad()
    G.S.ready = false
  end
  if was then SET.check() end
  kept = nil
end

function M.use(gears, wheelies) G, W = gears, wheelies end
-- Another part's pages: PAGES by name, NAME the first of them (and its icon), its row under the camera,
-- in the order they are added.
-- MORE, each may be missing: first says on which page the menu opens (nil: its own), sum what stands beside its name,
-- here whether the player is in what it is for, status the line at the top for a vehicle of its own, camera the page
-- (page, label, tip, sum) that the Camera page leads to, and beside is told
-- on every frame where the open menu is; reset and shut are told of just that.
function M.add(part, name, label, tip, pages, more)
  M.extras[#M.extras + 1] = {part = part, name = name, label = label, tip = tip, first = more.first, sum = more.sum,
    beside = more.beside, camera = more.camera, here = more.here, status = more.status, reset = more.reset,
    shut = more.shut}
  for k, p in pairs(pages or {}) do p.part = part PAGES[k] = p end
end
-- Pages of a part that a row of another page leads to (the motorboats' is on Boats), with no row on the first page
function M.put(part, pages) for k, p in pairs(pages) do p.part = part PAGES[k] = p end end
function M.drop(part)
  for i = #M.extras, 1, -1 do if M.extras[i].part == part then table.remove(M.extras, i) end end
  for k, p in pairs(PAGES) do if p.part == part then PAGES[k] = nil end end
  if page and not PAGES[page] then page = nil panel.to(1) end
end
function M.failed() end  -- (part, error) a part's page failed: main.lua stops the part
function M.close() closing = true end
-- The menu opened on a page, by the mod itself. False if it can't be now.
function M.open(name)
  if not CAN or C.menuOpen or C.paused or C.shy or not PAGES[name] then return false end
  if C.locked and name ~= M.LOCKED then return false end
  show(name)
  return true
end

keys.on("key_menu", "menu", M.toggle)
keys.pad("pad_menu", "menu")
function M.unload() M.shut() end

return M
