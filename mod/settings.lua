-- Every setting of the mod in one place: the values it starts with, what each may be, and which ones the menu keeps.
-- One table (settings.cfg) is shared by the whole mod: the cars' side, the bikes' side and the menu all read it, so
-- nothing is set in two places. It is filled from three layers: the defaults here, then config.lua, then what the
-- player changed in the menu (store.json, "menu").
local M = {}

local TAG = "ViceUnleashed"
M.VERSION = "1.7.0"
-- What the config.lua the mod comes with is told by, kept beside the menu's values: the version, and with it a count
-- that goes up when a test build of that version changes a line the menu may hold a value of. (2: the in-car view's
-- lines became the preset Inertia's, Dec 31. His store was kept by 1.7.0's builds from before, and those five lines
-- would have been taken for his own edits: his Rally lost its track and steering following in the test.)
M.SHIPPED = M.VERSION .. "/2"

M.DEFAULTS = {
  -- the whole mod
  mod_on = true, key_menu = "F12", pad_menu = "rb+up", units = "kmh",
  skip_models = {}, bike_models = {}, quad_models = {}, car_models = {}, unknown_models = true,
  -- starting the engine
  ignition = true, key_ignition = "", starter_sound = true, ignition_off = true, kickstart = true,
  -- gears
  manual_cars = true, manual_bikes = true, gears = 6, bike_gears = 5, car_gears = false, gears_by_model = {},
  spacing = 0.75, top_speed_scale = 1.0, shift_time = 0.12, lug = true, stall = true, protect_downshift = true,
  rev_match = true, downshift_braking = 7.0, engine_braking = 1.5, low_gear_torque = 1.4, race = false, power = 1.0,
  native_gears = false, hard_limiter = false, clutch = false, clutch_kick = 1.5,
  launch_control = true, launch_boost = 1.6, neutral = false,
  -- drifting and brakes (cars)
  drag = false, drag_angle = 14, drag_difficulty = 4, drag_steering = 1.0, drag_flip = false,
  drag_cam = true, drag_cam_angle = 30, drag_cam_distance = 5.5, drag_cam_height = 0.5,
  handbrake_assist = true, left_foot_brake = 3.5, brake_strength = 1.0, drift_score = true,
  spawn_point = true, spawn_fix = true,
  -- buttons and keys
  pad_up = "b", pad_down = "x", pad_clutch = "lb", key_clutch = "", key_up = "PAGEUP", key_down = "PAGEDOWN",
  pad_view = "rb+rs", key_view = "", pad_toggle = "rb+lb", key_toggle = "", block_buttons = true,
  limiter_buzz = true, buzz_strength = 3.0, buzz_peak = 180,
  -- the drift camera and the in-car view (cars)
  drift_cam = false, cam_swing = 0.9, cam_lag = 5.0, cam_distance = 5.5, cam_follow_road = true, cam_height = 1.6,
  cam_fit = true, cam_fov = 62.0, cam_reverse = true, put_gun_away = true,
  cam_smooth = 0.45,  -- (every vehicle's cameras: seconds a change of view takes)
  cam_look_speed = 1.0, cam_aim_speed = 1.0,  -- (the right stick with the drift camera: looking round, a weapon out)
  cam_look_invert = false, cam_orbit_tune = {},  -- (config.lua only)
  cam_walls = true,   -- (the drift, bike, boat and wheelie cameras, and the air camera, keep out of the world)
  cam_walls_tune = {},  -- (numbers for that, said to the plugin: for tuning while the game runs. config.lua only)
  cam_arrive_tune = {},  -- (and for the drift camera as it comes in: how long its swing round the car takes)
  -- (the in-car view's are its preset "Inertia": gears.lua, HAND.PRESETS)
  cam_inside = false, neck_slide = true, neck_slide_amount = 0.6, neck_track = false, neck_track_amount = 0.7,
  neck_track_distance = 20, neck_steering = 0, neck_lean = 1, neck_tilt = 1, neck_push = 1, neck_bumps = 1,
  neck_seat_height = 0, neck_seat_forward = 0, neck_slide_speed = 1.5, neck_slide_from = 0.75, neck_track_speed = 1,
  neck_steer_speed = 1, neck_view = 1, neck_hood_height = 0, neck_hood_forward = 0, neck_bumper_height = 0,
  neck_bumper_forward = 0, neck_inertia = 1, neck_smooth = 1,
  neck_tune = {},  -- (numbers for the head by inertia, said to the plugin: for tuning it while the game runs)
  -- the cameras on bikes and in boats
  bike_view = 1, bike_cam_distance = 4.2, bike_cam_height = 1.3,
  bike_neck_tune = {},  -- (numbers for first person on a bike, said to the plugin: gears.lua, HAND.BIKE_NECK)
  boat_view = 1, boat_cam_distance = 5.0, boat_cam_height = 1.2, boat_cam_steady = 70,
  boat_bow_height = 0, boat_bow_forward = 0,
  -- wheelies, stoppies and the bunny hop (bikes)
  wheelies = true, wheelie_steering = 1.0,
  wheelie_auto = false, wheelie_assist = true, stoppie_assist = true, wheelie_difficulty = 5,
  balance_difficulty = 1.0, balance_assist = 30, balance_point = 32, balance_point_bicycle = 32,
  balance_point_quad = 30, loop_out = true, soft_set_down = true, invert_stick = false,
  hop = true, hop_flick = true, pad_hop = "", pad_hop_bicycle = "", key_hop = "B",
  key_lean_back = "Z", key_lean_forward = "T",
  hop_height = 1.1, hop_height_bicycle = 1.0, hop_height_quad = 0.7,
  -- what is shown
  gear_panel = true, panel_style = 1, panel_x = 0.80, panel_y = 0.80, panel_scale = 1.0,
  balance_dial = true, wheelie_length = true, dial_x = 0.61, dial_y = 0.58, dial_scale = 1.0, dial_back = false,
  -- the rally side
  rally_pad_reset = "rb+ls", rally_hold_ms = 500,
  rally_hud = 1, rally_hud_scale = 1.0, rally_look = 2, rally_hud_outline = true,
  rally_clock_x = 0.02, rally_clock_y = 0.03, rally_notes_x = 0.5, rally_notes_y = 0.04,
  rally_notes = true, rally_call_lead = 3, rally_call_order = "number", rally_voice = true, rally_voice_volume = 0.9,
  rally_voice_headset = false,
  rally_map_dots = true, rally_drive_rally = true, rally_drive_attack = false, rally_countdown = 5,
  rally_repair_service = true, rally_repair_start = true, rally_restarts = false, rally_auto_menu = true,
  rally_place_lift = 0.35, rally_rival_pace = 1, rally_level = 2, rally_weather_attack = "keep",
  rally_weather_rally = "forecast",
  rally_time_attack = "keep", rally_time_rally = "keep", rally_road_attack = "keep", rally_road_rally = "keep",
  -- the air camera (helicopters and planes): what is set here goes over flight.lua's own values, and what the menu
  -- changes over both, under a key of its own in store.json
  air = {},
  -- stunts in helicopters and planes: STUNT_TURN goes over stuntfly.lua's own values
  stunts = true, stunt_limit = false, stunt_height = 60, stunt_turn = {}, key_stunt = "X",
  stunt_momentum = 50, stunt_gforce = 70,
  -- the airboat
  airboat = true, airboat_speed = 130, airboat_push = 7.0, airboat_land = 85, airboat_steering = 60,
  airboat_grip = 2.0, airboat_spins = true, airboat_spin_speed = 110, airboat_spin_cost = 50,
  airboat_models = {"airgator"},
  -- motorboats: planing, weight
  boat = false, boat_power = 100, boat_steering = 100,
  -- the steering wheel. STEERING_TUNE: the plugin's numbers (steering.lua has their names)
  steering = true, steering_lock = 900, steering_hands = true, steering_show_hands = true,
  steering_tune = {},
  -- for reports
  record = false, debug = false, perf_log = false,
}

-- What each number may be. The menu's sliders use the same, so opening the menu never changes a value by itself.
M.RANGES = {
  gears = {2, 10}, bike_gears = {2, 10}, spacing = {0.4, 1.2}, top_speed_scale = {0.5, 1.5},
  shift_time = {0, 0.5}, power = {1, 5}, engine_braking = {0, 6}, downshift_braking = {1, 30},
  low_gear_torque = {1, 2.5}, cam_swing = {0, 1}, cam_lag = {1, 12}, cam_distance = {2.5, 12},
  cam_height = {0.5, 4}, cam_fov = {40, 100}, cam_smooth = {0, 1.5},
  cam_look_speed = {0.3, 2.5}, cam_aim_speed = {0.3, 2.5}, clutch_kick = {0, 3}, launch_boost = {1, 3},
  left_foot_brake = {0, 8}, brake_strength = {0.5, 2},
  neck_slide_amount = {0.1, 1}, neck_track_amount = {0.3, 1}, neck_track_distance = {10, 40}, neck_steering = {0, 2},
  neck_lean = {0, 2}, neck_tilt = {0, 2}, neck_push = {0, 2}, neck_bumps = {0, 2}, neck_inertia = {0, 2},
  neck_smooth = {0, 2},
  neck_seat_height = {-0.15, 0.15}, neck_seat_forward = {-0.2, 0.3},
  neck_slide_speed = {0.25, 4}, neck_slide_from = {0, 2}, neck_track_speed = {0.25, 4}, neck_steer_speed = {0.25, 4},
  neck_view = {1, 3}, neck_hood_height = {-0.5, 0.5}, neck_hood_forward = {-1, 1},
  neck_bumper_height = {-0.5, 0.5}, neck_bumper_forward = {-1, 1},
  bike_view = {1, 3}, bike_cam_distance = {2, 10}, bike_cam_height = {0.3, 3},
  boat_view = {1, 4}, boat_cam_distance = {2, 15}, boat_cam_height = {0, 5}, boat_cam_steady = {0, 100},
  boat_bow_height = {-1.5, 1.5}, boat_bow_forward = {-5, 2},
  buzz_strength = {0.25, 3}, buzz_peak = {1, 255},
  panel_x = {0, 0.95}, panel_y = {0, 0.95}, panel_scale = {0.5, 2}, panel_style = {1, 6},
  balance_point = {20, 60}, balance_point_bicycle = {20, 60}, balance_point_quad = {20, 55},
  drag_angle = {8, 45}, drag_difficulty = {1, 10}, drag_steering = {0, 2}, drag_cam_angle = {-90, 90},
  drag_cam_distance = {3, 12}, drag_cam_height = {0, 3},
  wheelie_difficulty = {1, 10}, balance_difficulty = {0.3, 2.5}, balance_assist = {0, 100},
  wheelie_steering = {0, 2},
  hop_height = {0.2, 2.5}, hop_height_bicycle = {0.2, 2.5}, hop_height_quad = {0.2, 2.5},
  rally_hold_ms = {200, 3000}, rally_hud = {1, 3}, rally_hud_scale = {0.6, 1.6}, rally_look = {1, 3},
  rally_clock_x = {0, 0.9}, rally_clock_y = {0, 0.9}, rally_notes_x = {0.1, 0.9}, rally_notes_y = {0, 0.9},
  rally_call_lead = {1, 5}, rally_voice_volume = {0, 1}, rally_countdown = {3, 10}, rally_place_lift = {0, 2},
  rally_rival_pace = {1, 2}, rally_level = {1, 3},
  stunt_height = {10, 500}, stunt_momentum = {0, 100}, stunt_gforce = {0, 100},
  airboat_speed = {60, 220}, airboat_push = {2, 15}, airboat_land = {30, 100}, airboat_steering = {20, 120},
  airboat_grip = {0, 5}, airboat_spin_speed = {60, 170}, airboat_spin_cost = {20, 80},
  boat_power = {0, 200}, boat_steering = {0, 200}, steering_lock = {180, 1440},
  dial_scale = {0.5, 2}, dial_x = {0.05, 0.95}, dial_y = {0.05, 0.95},
}
local WEATHER = {keep = true, sunny = true, clear = true, highpressure = true, mixed = true, fog = true,
  heavyfog = true, rain = true, thunder = true, lightning = true, tropical = true, hurricane = true}
local TIME = {keep = true, dawn = true, morning = true, noon = true, afternoon = true, sunset = true, dusk = true,
  night = true}
local ROAD = {keep = true, dry = true, damp = true, wet = true, soaked = true}
local CHOICES = {units = {kmh = true, mph = true}, rally_call_order = {number = true, direction = true},
  rally_weather_attack = setmetatable({random = true}, {__index = WEATHER}),
  rally_weather_rally = setmetatable({forecast = true}, {__index = WEATHER}),
  rally_time_attack = setmetatable({random = true}, {__index = TIME}),
  rally_time_rally = setmetatable({day = true}, {__index = TIME}),
  rally_road_attack = setmetatable({random = true}, {__index = ROAD}),
  rally_road_rally = setmetatable({random = true}, {__index = ROAD})}
local WHOLE = {"gears", "bike_gears", "panel_style", "neck_view", "wheelie_difficulty", "rally_hud", "rally_look",
  "rally_call_lead", "rally_countdown", "rally_rival_pace", "rally_level", "stunt_height",
  "stunt_momentum", "stunt_gforce",
  "drag_difficulty",
  "airboat_speed", "airboat_land", "airboat_steering", "airboat_spin_speed", "airboat_spin_cost",
  "steering_lock", "boat_power", "boat_steering", "bike_view", "boat_view", "boat_cam_steady"}

-- What the menu changes and store.json keeps. Anything else in the store's "menu" is passed over.
M.MENU_KEYS = {}
for k in ([[mod_on units ignition starter_sound ignition_off
  kickstart manual_cars manual_bikes gears bike_gears
  car_gears spacing top_speed_scale shift_time lug stall rev_match engine_braking low_gear_torque race clutch
  clutch_kick neutral
  handbrake_assist brake_strength drift_score spawn_fix limiter_buzz buzz_strength
  drift_cam cam_swing cam_lag cam_distance cam_height cam_fit cam_fov cam_reverse cam_inside cam_smooth cam_walls
  cam_look_speed cam_aim_speed
  neck_slide neck_slide_amount neck_track neck_track_amount neck_track_distance neck_steering neck_lean neck_tilt
  neck_push neck_bumps neck_seat_height neck_seat_forward neck_slide_speed neck_slide_from neck_track_speed
  neck_steer_speed neck_view neck_hood_height neck_hood_forward neck_bumper_height neck_bumper_forward
  neck_inertia neck_smooth
  bike_view bike_cam_distance bike_cam_height
  boat_view boat_cam_distance boat_cam_height boat_cam_steady boat_bow_height boat_bow_forward
  wheelies wheelie_auto wheelie_assist stoppie_assist wheelie_difficulty loop_out wheelie_steering hop hop_height
  hop_height_bicycle hop_height_quad balance_point balance_point_bicycle balance_point_quad
  drag drag_angle drag_difficulty drag_steering drag_flip drag_cam drag_cam_angle drag_cam_distance drag_cam_height
  gear_panel panel_style balance_dial wheelie_length
  pad_up pad_down pad_clutch pad_menu pad_view pad_toggle key_up key_down key_clutch key_menu key_view key_toggle
  key_ignition key_lean_back key_lean_forward key_hop key_stunt
  stunts stunt_limit stunt_height stunt_momentum
  airboat airboat_speed airboat_push airboat_land airboat_steering airboat_grip airboat_spins airboat_spin_speed
  airboat_spin_cost
  boat boat_power boat_steering
  steering steering_lock steering_hands steering_show_hands
  rally_hud rally_hud_scale rally_notes rally_call_lead rally_call_order rally_voice rally_voice_headset
  rally_map_dots rally_drive_rally
  rally_drive_attack rally_countdown rally_repair_service rally_repair_start rally_restarts rally_auto_menu
  rally_rival_pace rally_level rally_weather_attack rally_weather_rally
  rally_time_attack rally_time_rally rally_road_attack rally_road_rally]]):gmatch("%S+") do
  M.MENU_KEYS[k] = true
end

-- The one rumble slider (claus, Jan 1: "just make the rumble slider act as the rumble for all the mods from now on"):
-- 0 to 1. Every rumble of the mod's, new ones too, is asked for through this, and none when it is 0.
function M.rumble() return M.cfg.limiter_buzz and math.min(M.cfg.buzz_strength / 3, 1) or 0 end

-- the buttons vh.pad() reads (Options and Share aren't among them), and the numbers the plugin knows them by
M.PAD_READ = {a = true, b = true, x = true, y = true, lb = true, rb = true, ls = true, rs = true, up = true,
  down = true, left = true, right = true}
M.SDL_BUTTON = {a = 0, b = 1, x = 2, y = 3, back = 4, start = 6, ls = 7, rs = 8, lb = 9, rb = 10, up = 11,
  down = 12, left = 13, right = 14}
M.PAD_NAME = {a = "Cross", b = "Circle", x = "Square", y = "Triangle", lb = "L1", rb = "R1", up = "D-pad up",
  down = "D-pad down", left = "D-pad left", right = "D-pad right", start = "Options", back = "Share", ls = "L3",
  rs = "R3"}
-- (an Xbox pad's own words for them; which pad it is the plugin says: C.padKind)
M.XBOX_NAME = {a = "A", b = "B", x = "X", y = "Y", lb = "LB", rb = "RB", ls = "LS", rs = "RS"}

-- The one difficulty the menu has for a wheelie, 1 (holds itself on the throttle) to 10 (all the rider's), and the
-- two things under it: how much of the balancing the mod does (%) and how lively the needle is. config.lua can set
-- the two by themselves (balance_assist, balance_difficulty); the menu then shows the difficulty nearest to them.
local LEVELS = {{100, 0.3}, {70, 0.3}, {45, 0.3}, {35, 0.6}, {30, 1.0}, {20, 1.2}, {10, 1.5}, {5, 1.8}, {0, 2.1},
  {0, 2.5}}
M.LEVELS = LEVELS
M.LEVEL_NAME = {"holds itself on the throttle", "very easy", "easy", "fairly easy", "normal", "tricky", "hard",
  "very hard", "expert", "all yours, and lively"}

M.cfg = {}
local cfg = M.cfg
M.trouble = nil  -- (config.lua has a mistake: said on the screen once the mod can)

local function nearestLevel(assist, difficulty)
  local best, bestD = 5, math.huge
  for i, l in ipairs(LEVELS) do
    local d = ((assist - l[1]) / 100) ^ 2 + ((difficulty - l[2]) / 2.2) ^ 2
    if d < bestD - 1e-9 then best, bestD = i, d end
  end
  return best
end
function M.applyLevel()
  local l = LEVELS[cfg.wheelie_difficulty]
  cfg.balance_assist, cfg.balance_difficulty = l[1], l[2]
end

local function accept(k, v, from)
  local d = M.DEFAULTS[k]
  if d == nil then
    vh.log(TAG .. ": " .. from .. ": unknown setting " .. tostring(k) .. " (ignored)")
  elseif type(v) ~= type(d) then
    vh.log(TAG .. ": " .. from .. ": " .. k .. " should be a " .. type(d) .. " (ignored)")
  elseif v ~= v then
    vh.log(TAG .. ": " .. from .. ": " .. k .. " is not a number (ignored)")
  elseif CHOICES[k] and not CHOICES[k][v] then
    vh.log(TAG .. ": " .. from .. ": " .. k .. " can't be \"" .. v .. "\" (ignored)")
  else
    local r = M.RANGES[k]
    if r then v = math.max(r[1], math.min(r[2], v)) end
    cfg[k] = v
    return true
  end
  return false
end

local function menuStore()
  local t = vh.store.get("menu", {})
  return type(t) == "table" and t or {}
end

-- Are all the buttons of one of two pairs among the other's? Then the other can't be held without it.
local function pairInPair(a, b)
  if #a > #b then a, b = b, a end
  for _, x in ipairs(a) do
    local has = false
    for _, y in ipairs(b) do has = has or x == y end
    if not has then return false end
  end
  return true
end
M.pairInPair = pairInPair

-- The quick buttons, the cameras' and automatic / manual's: the first buttons held, then the last one pressed
-- (gears.lua, HAND.quick). OTHER: the one before. The clutch's button may be the last one: with the others held, a
-- press of it is the quick button's and not the clutch's.
local function quick(key, what, other)
  local function split(text)
    local t, twice, fine = {}, {}, true
    for b in text:gmatch("[^+%s]+") do
      fine = fine and M.PAD_READ[b] == true and not twice[b]
      t[#t + 1], twice[b] = b, true
    end
    return t, fine and #t >= 2
  end
  if cfg[key] == "" then return nil end
  local t, fine = split(cfg[key])
  if not fine then
    vh.log(TAG .. ": " .. key .. " \"" .. cfg[key] .. "\" isn't two or more different pad buttons with + between " ..
      "them (rb+rs, rb+up, ...): back to " .. M.DEFAULTS[key]:gsub("%a+", M.PAD_NAME):gsub("+", " + "))
    cfg[key] = M.DEFAULTS[key]
    t = split(cfg[key])
  end
  -- the button pressed can't be one the mod has other work for: a press of it would do both (the menu's own pair
  -- is held, so a button of it may be this one's too; not its arrow, which core.lua keeps from the game)
  local last, why = t[#t], nil
  if cfg.menu_combo and pairInPair(t, cfg.menu_combo) then why = "its buttons are the menu's (pad_menu)" end
  for _, b in ipairs(cfg.menu_combo or {}) do
    if b == last and (b == "up" or b == "down" or b == "left" or b == "right") then
      why = "its last button is one of the menu's (pad_menu)"
    end
  end
  local reset = split(cfg.rally_pad_reset)
  if #reset >= 2 and pairInPair(t, reset) then why = "its buttons are a rally stage's (rally_pad_reset)" end
  if last == cfg.pad_up or last == cfg.pad_down then why = "its last button is a shift button" end
  if other and pairInPair(t, other) then why = "its buttons are the cameras' (pad_view)" end
  if other and last == other.last then why = "its last button is the cameras' (pad_view)" end
  if cfg.spawn_point and (last == "up" or last == "down") then
    for i = 1, #t - 1 do
      if t[i] == "lb" then why = "L1 with that arrow is the spawn point's" end
    end
  end
  if why then
    vh.log(TAG .. ": " .. key .. " \"" .. cfg[key] .. "\": " .. why .. ": no quick button for " .. what)
    return nil
  end
  t.last, t.bit = last, 1 << M.SDL_BUTTON[last]
  return t
end

-- The buttons: a name that isn't one, or one button with two jobs, goes back to what the mod comes with. What the
-- rest of the mod reads is made here: menu_combo, view_combo and toggle_combo (nil: none), and keys, the bike's keys
-- on the keyboard as lists of names. Run as the settings are loaded, and again when the menu has changed a button.
local function checkButtons()
  for _, k in ipairs({"pad_up", "pad_down", "pad_clutch", "pad_hop", "pad_hop_bicycle"}) do
    if cfg[k] ~= "" and not M.PAD_READ[cfg[k]] then
      vh.log(TAG .. ": " .. k .. " \"" .. cfg[k] .. "\" isn't a pad button name (b, x, y, a, lb, rb, up, ...)")
      cfg[k] = M.DEFAULTS[k]
    end
  end
  if cfg.pad_up ~= "" and cfg.pad_up == cfg.pad_down then
    vh.log(TAG .. ": pad_up and pad_down are the same button: back to Circle and Square")
    cfg.pad_up, cfg.pad_down = M.DEFAULTS.pad_up, M.DEFAULTS.pad_down
  end
  if cfg.pad_clutch ~= "" and (cfg.pad_clutch == cfg.pad_up or cfg.pad_clutch == cfg.pad_down) then
    vh.log(TAG .. ": pad_clutch is a shift button too: no clutch button")
    cfg.pad_clutch = ""
  end
  -- a hop on a button the gears use would shift and hop at once
  for _, k in ipairs({"pad_hop", "pad_hop_bicycle"}) do
    local b = cfg[k]
    if b ~= "" and k == "pad_hop" and cfg.manual_bikes and (b == cfg.pad_up or b == cfg.pad_down or
       (cfg.clutch and b == cfg.pad_clutch)) then
      vh.log(TAG .. ": pad_hop is a gear button too: no hop button (the stick's flick still hops)")
      cfg[k] = ""
    end
  end
  -- the menu's buttons on the pad: two or more, held together
  local combo, good = {}, true
  for b in cfg.pad_menu:gmatch("[^+%s]+") do
    combo[#combo + 1] = b
    good = good and M.PAD_READ[b] == true
  end
  if cfg.pad_menu ~= "" and not (good and #combo >= 2) then
    vh.log(TAG .. ": pad_menu \"" .. cfg.pad_menu .. "\" isn't two or more pad buttons with + between them " ..
      "(rb+up, ls+rs, ...): back to R1 + D-pad up")
    cfg.pad_menu, combo = M.DEFAULTS.pad_menu, {"rb", "up"}
  end
  cfg.menu_combo = cfg.pad_menu ~= "" and combo or nil
  cfg.view_combo = quick("pad_view", "the cameras")
  cfg.toggle_combo = quick("pad_toggle", "automatic / manual", cfg.view_combo)
  -- R3 shifts or is the clutch: then it is no look behind (gears.lua, HAND.lookTick)
  cfg.rs_shifts = cfg.pad_up == "rs" or cfg.pad_down == "rs" or cfg.pad_clutch == "rs"
  -- the bike's keys: a name, or several with commas between; one ViceHook doesn't know is left out
  cfg.keys = {}
  for _, k in ipairs({"key_lean_back", "key_lean_forward", "key_hop"}) do
    local names = {}
    for name in cfg[k]:gmatch("[^,%s]+") do
      if vh.key_down and pcall(vh.key_down, name) then names[#names + 1] = name:upper()
      else vh.log(TAG .. ": " .. k .. ": can't use key " .. name .. " (ignored)") end
    end
    cfg.keys[k] = names
  end
end
M.check = checkButtons

-- What config.lua says of each setting, as a text ("-" below: no line for it), and beside a value the menu keeps (T:
-- the store's "menu") what it said then: so a line edited later is told, and wins.
local lines = {}
local function lineText(v)
  local ty = type(v)
  if ty == "number" then return "n:" .. string.format("%.14g", v) end
  if ty == "boolean" or ty == "string" then return ty:sub(1, 1) .. ":" .. tostring(v) end
  return "?:" .. ty
end
local function noteLine(t, key)
  if type(t._file) ~= "table" then t._file = {} end
  t._file[key], t._version = lines[key] or "-", M.SHIPPED
end

-- The menu's values, over the file's. Of a setting whose line in config.lua was edited since the menu kept a value,
-- the menu's is let go, and the log and a note say so. Nothing is taken for an edit on the first run of a version: an
-- update's zip brings its own config.lua. (Nor on the first run of a test build that changed such lines: SHIPPED.)
-- Returns what the menu kept.
local function menuOver()
  local menu = menuStore()
  -- ("With a dial", up to 1.5.0 and in 1.6.0's test builds: who had it picked has the wheelies that balance themselves)
  local moved = menu.wheelie_guide ~= nil
  if moved then
    if menu.wheelie_auto == nil then menu.wheelie_auto = menu.wheelie_guide end
    menu.wheelie_guide = nil
    if type(menu._file) == "table" then menu._file.wheelie_guide = nil end
  end
  local fresh = type(menu._file) ~= "table" or menu._version ~= M.SHIPPED
  local was, wrote, won = fresh and {} or menu._file, moved, {}
  for k in pairs(M.MENU_KEYS) do
    local v = menu[k]
    if v ~= nil then
      local line = lines[k] or "-"
      if was[k] == nil then
        was[k], wrote = line, true
      elseif was[k] ~= line then
        local function says(l) return l:sub(3) == "" and "nothing" or l:sub(3) end
        vh.log(string.format("%s: config.lua's %s was changed since the menu set it (it says %s now, %s then): the " ..
          "file's value is used, and the menu's (%s) is let go", TAG, k, says(line), says(was[k]), tostring(v)))
        menu[k], was[k], wrote, v = nil, nil, true, nil
        won[#won + 1] = k
      end
      if v ~= nil then accept(k, v, "menu") end
    end
  end
  if wrote then
    menu._file, menu._version = was, M.SHIPPED
    vh.store.set("menu", menu)
  end
  if #won > 0 then
    table.sort(won)
    M.trouble = M.trouble or TAG .. ": config.lua's new " .. table.concat(won, ", ", 1, math.min(#won, 3)) ..
      (#won > 3 and " and " .. (#won - 3) .. " more" or "") .. (#won > 1 and " are used" or " is used")
  end
  return menu
end

function M.load()
  for k in pairs(cfg) do cfg[k] = nil end
  for k, v in pairs(M.DEFAULTS) do cfg[k] = v end
  local given = {}
  lines = {}
  local text = vh.read_file("config.lua")
  if text then
    local chunk, err = load(text, "=config.lua", "t", {math = math})
    local ok, t = false, err
    if chunk then ok, t = pcall(chunk) end
    if ok and type(t) == "table" then
      if t.wheelie_guide ~= nil then  -- (its old name: menuOver)
        if t.wheelie_auto == nil then t.wheelie_auto = t.wheelie_guide end
        t.wheelie_guide = nil
      end
      -- (the drift camera on bikes had a switch, before they had a row of views of their own)
      if t.drift_cam_bikes == true and t.bike_view == nil then t.bike_view = 2 end
      t.drift_cam_bikes = nil
      t.wheelie_hold_speed, t.wheelie_speed = nil, nil  -- ("Hold a medium speed", in 1.5.0 and 1.6.0: it is gone)
      for k, v in pairs(t) do
        given[k] = accept(k, v, "config.lua")
        lines[k] = lineText(v)
      end
    else
      M.trouble = TAG .. ": config.lua has a mistake, using the defaults"
      vh.log(TAG .. ": config.lua: " .. tostring(t))
    end
  end
  local menu = menuOver()
  for _, k in ipairs(WHOLE) do cfg[k] = math.floor(cfg[k] + 0.5) end
  if menu.wheelie_difficulty ~= nil or not (given.balance_assist or given.balance_difficulty) then
    M.applyLevel()
  else
    -- config.lua sets the two itself: they ride as written until the menu's slider is moved, the missing one from
    -- the difficulty, and the menu shows the difficulty nearest to them
    local l = LEVELS[cfg.wheelie_difficulty]
    if not given.balance_assist then cfg.balance_assist = l[1] end
    if not given.balance_difficulty then cfg.balance_difficulty = l[2] end
    cfg.wheelie_difficulty = nearestLevel(cfg.balance_assist, cfg.balance_difficulty)
  end
  checkButtons()
end

-- A setting changed in the menu: in force at once, and kept. Says whether it changed anything.
M.watchers = {}  -- functions told of every change: (key, value)
function M.keep(key, value)
  if cfg[key] == value then return false end
  cfg[key] = value
  local t = menuStore()
  t[key] = value
  noteLine(t, key)
  vh.store.set("menu", t)
  for _, f in ipairs(M.watchers) do f(key, value) end
  return true
end
-- Several at once (a preset), nobody told
function M.keepAll(values)
  local t = menuStore()
  for k, v in pairs(values) do
    cfg[k], t[k] = v, v
    noteLine(t, k)
  end
  vh.store.set("menu", t)
end

-- The settings as they are, to be put back (closing the menu with the pad's buttons moves the row under the cursor)
function M.snapshot()
  local c = {}
  for k, v in pairs(cfg) do if type(v) ~= "table" then c[k] = v end end
  local menu = {}
  for k, v in pairs(menuStore()) do menu[k] = v end
  if type(menu._file) == "table" then
    local file = {}
    for k, v in pairs(menu._file) do file[k] = v end
    menu._file = file
  end
  return {cfg = c, menu = menu, presets = vh.store.get("presets", nil)}
end
function M.restore(was)
  local moved = false
  for k, v in pairs(was.cfg) do
    if cfg[k] ~= v then cfg[k], moved = v, true end
  end
  if not moved then return false end
  vh.store.set("menu", was.menu)
  if was.presets == nil then vh.store.delete("presets") else vh.store.set("presets", was.presets) end
  return true
end
-- These settings back to config.lua's: the menu's values for them are let go
function M.forget(keys)
  local t = menuStore()
  for _, k in ipairs(keys) do
    t[k] = nil
    if type(t._file) == "table" then t._file[k] = nil end
  end
  vh.store.set("menu", t)
  M.load()
end
function M.reset()
  vh.store.delete("menu")
  vh.store.delete("presets")
  M.load()
end

M.load()
return M
