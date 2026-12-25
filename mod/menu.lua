-- The one menu of the whole mod. A short first page that says what the player is on, and a page for each thing he
-- could be after: Cars, Bikes, Camera, Screen (and Rally, when that part is in). What belongs to a car is only on the
-- Cars page and what belongs to a bike only on the Bikes page, so no switch is ever a question of which it means.
--
-- Worked with the arrows, the D-pad or the mouse. Escape or Circle goes back a page, the cursor on the row that led
-- there. The line at the foot says what the row under the cursor does. What is set once and left (positions, the finer
-- numbers) is in config.lua only.
--
-- With a rally stage or a recording on (C.locked) there is one short page and no more: what can be done with the stage.
-- No setting can be changed and no other page be reached until it is over.
local C = require("core")
local SET = require("settings")
local keys = require("keys")
local buttons = require("buttons")
local cfg, HAS = SET.cfg, C.HAS
local TAG = C.TAG
local G, W  -- the cars' side and gears (gears.lua), the bikes' side (wheelie.lua): given by main.lua, nil if one failed

local M = {extra = nil}  -- extra: the rally side with its pages (M.add)

local TITLE = TAG .. " " .. C.VERSION  -- the window's name to ViceHook; drawn as ViceUnleashed
local DIM, GOOD, WARN, BAD = 0xE8BFD4FF, 0x7DF5B0FF, 0xFFB000FF, 0xFF6B5BFF
local SUN, WHITE, BLUSH = 0xFFD45AFF, 0xFFF4F8FF, 0xFFB3D4FF
local COLORS = {bg = 0x1C0B26EC, bar = 0x4A1640FF, accent = 0xD81B78FF, hot = 0xFF4FA338, box = 0x5A2A55FF,
  dim = 0xE8BFD4FF}
local HOT = 0x3E9AFF55  -- the window's own colour for the row the cursor is on, where the mod's can't be set
local STYLES = {"Sunset", "Analog", "Rev arc", "Minimal", "Retro LCD", "Rally bar"}
local CAMERAS = {[0] = "Game's own", "Drift camera", "In-car view"}

local page = nil        -- the page shown (nil: the first one)
local closing = false   -- a row asked for the menu to close
local first = nil       -- the row the cursor is to be on in the first frame of a page (see place)
local rows = {n = 0, from = {}}  -- counted as they are drawn; the row each page was opened from

-- ---- the rows ------------------------------------------------------------------------------------------------------

local STEP = {gears = 1, bike_gears = 1, spacing = 0.05, top_speed_scale = 0.05, low_gear_torque = 0.1,
  shift_time = 0.02, engine_braking = 0.25, clutch_kick = 0.1, brake_strength = 0.1, cam_swing = 0.05, cam_lag = 0.5,
  cam_distance = 0.25, cam_height = 0.1, cam_fov = 1, neck_track_distance = 5, neck_seat_height = 0.01,
  neck_seat_forward = 0.01, neck_hood_height = 0.05, neck_hood_forward = 0.05, neck_bumper_height = 0.05,
  neck_bumper_forward = 0.05, wheelie_difficulty = 1, hop_height = 0.1, hop_height_bicycle = 0.1,
  hop_height_quad = 0.1}

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end

-- Each row says what it does in a few words (TIP), for the line at the menu's foot. The window draws the highlight of
-- the row the cursor is on, a box in the "hot" colour, and then that row's words: so the first words after such a box
-- are that row's (window, below), and TIPS has the line that goes with them.
local tips, hotRow = {}, nil
local row = {}
M.row = row  -- (what the pages of the other parts are drawn with)

function row.label(text, color)
  rows.n = rows.n + 1
  vh.ui.label(text, color or DIM)
end
function row.line()
  rows.n = rows.n + 1
  vh.ui.separator()
end
function row.button(text, tip)
  rows.n = rows.n + 1
  tips[text] = tip
  return vh.ui.button(text)
end
-- A switch: a setting's, kept as it changes. FLIP: the setting is the other way round. True if it was changed.
function row.switch(key, text, tip, flip)
  rows.n = rows.n + 1
  tips[text] = tip
  local is = cfg[key]
  if flip then is = not is end
  local now = vh.ui.checkbox(text, is)
  if now == is then return false end
  if flip then now = not now end
  return SET.keep(key, now)
end
-- A slider over the setting's whole range. vh.ui.slider snaps the value to its steps every frame, so a value is only
-- kept when the player moved it, never because the menu was opened.
function row.slider(key, text, tip)
  rows.n = rows.n + 1
  tips[text] = tip
  local r, step, v = SET.RANGES[key], STEP[key], cfg[key]
  local whole = math.type(step) == "integer"
  local shown = clamp(r[1] + math.floor((v - r[1]) / step + 0.5) * step, r[1], r[2])
  if whole then shown = math.floor(shown) else shown = shown + 0.0 end
  local got = vh.ui.slider(text, shown, r[1], r[2], step)
  if math.abs(got - shown) < step * 0.01 then return false end
  if whole then got = math.floor(got + 0.5) else got = tonumber(string.format("%.4f", got)) + 0.0 end
  return SET.keep(key, got)
end
-- The same for a share, in percent
function row.percent(key, text, tip)
  rows.n = rows.n + 1
  tips[text] = tip
  local r = SET.RANGES[key]
  local low, high = math.floor(r[1] * 100 + 0.5), math.floor(r[2] * 100 + 0.5)
  local shown = clamp(math.floor(cfg[key] * 20 + 0.5) * 5, low, high)
  local got = vh.ui.slider(text, shown, low, high, 5)
  if math.abs(got - shown) >= 1 then SET.keep(key, math.floor(got + 0.5) / 100) end
end
-- One of a few, by name, on one row: left and right go through them. Returns the new one, or nil.
function row.pick(text, names, was, tip)
  rows.n = rows.n + 1
  local label = text .. ": " .. tostring(names[was])
  tips[label] = tip
  local low = names[0] and 0 or 1
  local got = math.floor(vh.ui.slider(label, was, low, #names, 1) + 0.5)
  return got ~= was and names[got] and got or nil
end
-- A switch and a slider over a value that is no setting of this file's (the rally side's pages): what it is now
function row.check(text, on, tip)
  rows.n = rows.n + 1
  tips[text] = tip
  return vh.ui.checkbox(text, on)
end
function row.slide(text, v, low, high, step, tip)
  rows.n = rows.n + 1
  tips[text] = tip
  return vh.ui.slider(text, v, low, high, step)
end
-- Into a page, the cursor on its top row
function row.page(name, text, tip)
  if row.button(text .. " >", tip) then
    rows.from[name] = rows.n
    page, first = name, 1
  end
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
  row.label(string.format("%s: %s %s", S.name or "Now", table.concat(tops, ", "), G.unitName()))
end
local function regear() if G then G.S.ready = false end end  -- the gears are spread again on the next frame

-- ---- the pages -----------------------------------------------------------------------------------------------------

-- [name] = {title, the page Back goes to (or what says which), rows about, what draws it}
local PAGES = {}

-- A row's tip that says its quick button too (COMBO: nil for none), where the line fits the window
local function quick(combo, says, plain)
  if not combo then return plain end
  says = says .. C.buttons(table.concat(combo, "+"))
  return #says <= 50 and says or plain
end

PAGES.cars = {title = "CARS", size = 10, draw = function()
  if row.switch("ignition", "Turn the key to start", "Left stick round in a half circle starts the car") then
    keys.bind()
  end
  if cfg.ignition then row.page("key", "Key settings", "The starter's sound, the engine off by hand") end
  row.switch("manual_cars", "Manual gears",
    quick(cfg.toggle_combo, "You shift. Off: the game does. Quick: ", "You shift. Off: the game shifts for you"))
  gearLine(false)
  if cfg.manual_cars then
    if row.switch("car_gears", "Each car's own gear count", "As many gears as the car has in the game") then
      regear()
    end
    row.switch("race", "Race mode", "Grip driving: no drift torque, no drift help")
    row.page("gearing", "Gear settings", "How many gears, how long, stalling, the clutch")
    row.page("drift", "Brakes and drifting", "Brakes, engine braking, the handbrake")
  end
end}

PAGES.key = {title = "THE KEY", up = "cars", size = 4, draw = function()
  row.switch("starter_sound", "Starter sound", "The key cranks the game's starter. Off: instant")
  row.switch("ignition_off", "Engine off by hand", "Standing still, pedals out: stick a full circle")
end}

PAGES.gearing = {title = "GEAR SETTINGS", up = "cars", size = 14, draw = function()
  if cfg.native_gears then row.label("The game's own gearbox is on: its gears") end
  if not cfg.car_gears then
    if row.slider("gears", "Gears", "How many gears every car gets") then regear() end
  end
  if row.slider("spacing", "Gear spread", "Lower: shorter, punchier low gears") then regear() end
  if row.slider("top_speed_scale", "Gear length", "Higher: every gear runs to a higher speed") then regear() end
  if not cfg.race then row.slider("low_gear_torque", "Drift torque", "Extra pull in the low gears, for drifting") end
  row.slider("shift_time", "Shift time", "How long a shift cuts the drive")
  row.switch("lug", "Bog in too high a gear", "Too high a gear pulls weakly, like a real car")
  if cfg.lug then
    row.switch("stall", "Stall in too high a gear", "Far too high a gear at a crawl kills the engine")
  end
  row.switch("rev_match", "Rev-match downshifts", "Downshifts blip the throttle: no jolt")
  row.switch("neutral", "Neutral under 1st", "Stopped in 1st, shift down: N. Shift up: 1st")
  local where = cfg.pad_clutch ~= "" and C.button(cfg.pad_clutch) or (cfg.key_clutch ~= "" and cfg.key_clutch)
  if row.switch("clutch", "Clutch" .. (where and " on " .. where or ": no button set"),
     "Hold to free the engine, let go for a kick") then
    SET.check()  -- (its button may be one of a pair's)
    keys.bind()
  end
  if cfg.clutch then row.slider("clutch_kick", "Clutch kick", "How hard the car kicks as the clutch comes up") end
end}

PAGES.drift = {title = "BRAKES AND DRIFTING", up = "cars", size = 5, draw = function()
  row.slider("brake_strength", "Brake strength", "How hard the brakes bite. 1 is the game's own")
  row.slider("engine_braking", "Engine braking", "How much the car slows when you lift off")
  if not cfg.race then
    row.switch("handbrake_assist", "Handbrake drift assist", "The handbrake keeps the tail out and the speed up")
  end
  if cfg.spawn_point then
    row.switch("spawn_fix", "Fix car on respawn (L1 + up)", "Going back to your spawn point repairs the car")
  end
end}

PAGES.bikes = {title = "BIKES", size = 10, draw = function()
  row.switch("kickstart", "Kick to start", W and W.S.keys and
    "Hold the throttle: lean key forward, then back" or "Hold the throttle: left stick up, then down")
  if W and W.S.keys and not W.S.guide then row.label(W.keysSay()) end
  row.switch("manual_bikes", "Manual gears", "You shift. Off: the game shifts for you")
  gearLine(true)
  if cfg.manual_bikes then
    if row.slider("bike_gears", "Gears", "How many gears every bike gets") then regear() end
  end
  row.switch("wheelies", "Wheelies and stoppies", "Off: the game's own, with no dial")
  if cfg.wheelies then
    row.switch("wheelie_guide", "You hold the balance", "Off: the game's own wheelie, the dial as a guide", true)
    if not cfg.wheelie_guide then
      if row.slider("wheelie_difficulty", "Difficulty", SET.LEVEL_NAME[cfg.wheelie_difficulty]) then
        SET.applyLevel()
      end
      row.page("wheelie", "Wheelie help", "Getting the front up, and flipping over")
    end
  end
  row.switch("hop", "Bunny hop", W and W.S.keys and "Hold its key for a higher hop, let go to jump" or
    "Flick the left stick from bottom to top")
  if cfg.hop then
    local kind = W and W.S.kind and W.S.kind.name
    row.slider(kind == "bicycle" and "hop_height_bicycle" or kind == "quad" and "hop_height_quad" or "hop_height",
      "Hop height", "How high a full hop goes, in metres")
  end
end}

PAGES.wheelie = {title = "WHEELIE HELP", up = "bikes", size = 4, draw = function()
  row.switch("wheelie_assist", "Wheelie start assist", W and W.S.keys and
    "Always on when you ride on the keyboard" or "Full throttle + stick back lifts the front wheel")
  row.switch("stoppie_assist", "Stoppie start assist", W and W.S.keys and
    "Always on when you ride on the keyboard" or "Hard brake + stick forward lifts the back wheel")
  row.switch("loop_out", "Flip over when too far back", "Off: the front only drops, the bike never flips")
end}

-- One row picks the camera, so two of them can never be on at once.
PAGES.camera = {title = "CAMERA (CARS)", size = 5, draw = function()
  local was = cfg.cam_inside and 2 or cfg.drift_cam and 1 or 0
  local new = row.pick("Camera", CAMERAS, was, quick(cfg.view_combo,
    "In and out of the in-car view: ", "Left and right: the game's, drift or in-car"))
  if new then
    if G then G.S.camWait = nil end
    SET.keep("drift_cam", new == 1)
    SET.keep("cam_inside", new == 2)
    if G and new ~= 1 then G.camOff() end
    was = new
  end
  local why = G and was == 1 and G.HAND.oneWhy() or (G and was == 2 and G.HAND.IN.told and "ViceHook.log says why")
  if why then row.label("Not working: " .. why, WARN) end
  if was == 1 then row.page("driftcam", "Drift camera settings", "How the drift camera sits and swings") end
  if was == 2 then row.page("inside", "In-car view settings", "The view, presets, following, head and position") end
  row.label("On a bike the game's own camera stays")
end}

PAGES.driftcam = {title = "DRIFT CAMERA", up = "camera", size = 7, draw = function()
  row.slider("cam_swing", "Swing", "How far the camera swings out in a slide")
  row.slider("cam_lag", "Swing speed", "How quickly the camera follows a slide")
  row.slider("cam_distance", "Distance", "How far behind the car the camera sits")
  row.slider("cam_height", "Height", "How high above the car the camera sits")
  row.slider("cam_fov", "Field of view", "Wider shows more and feels faster")
  row.switch("cam_reverse", "Reverse view", "The view turns round while you back up")
end}

PAGES.inside = {title = "IN-CAR VIEW", up = "camera", size = 6, draw = function()
  if not G then return end
  local H = G.HAND
  local views = {}
  for i, v in ipairs(H.VIEWS) do views[i] = v[1] end
  local view = row.pick("View", views, H.VIEWS[cfg.neck_view] and cfg.neck_view or 1,
    "Where the camera sits: seat, hood or bumper")
  if view then SET.keep("neck_view", view) end
  -- ready-made settings, the calmest first; each keeps what the player changed in it ("yours")
  local names, tip = {}, ""
  for i, p in ipairs(H.PRESETS) do names[i] = p[1] .. (H.PRE.own[p[1]] and " (yours)" or "") end
  local label = "Preset: " .. names[H.PRE.sel]
  for _, t in ipairs(H.PRESET_TIPS) do if label:sub(1, #t[1]) == t[1] then tip = t[2] break end end
  local preset = row.pick("Preset", names, H.PRE.sel, tip)
  if preset then H.presetSet(preset) end
  row.page("following", "Following", "How the view turns with the slide and the road")
  row.page("head", "Head and position", "The head's movement, and where the camera sits")
  -- two presses, so a slip of the thumb loses nothing
  local now = vh.ticks()
  local sure = H.PRE.sure and now - H.PRE.sure < H.PRE.SURE
  if row.button(sure and "Sure? Press again" or "Reset presets",
     sure and "Your own preset values will be lost" or "Every preset back to its built-in values") then
    if sure then
      H.presetReset()
      C.note(TAG .. ": in-car presets back to default")
    else
      H.PRE.sure = now
    end
  end
end}

PAGES.following = {title = "IN-CAR VIEW: FOLLOWING", up = "inside", size = 9, draw = function()
  row.switch("neck_slide", "Slide following", "The head turns to where the car slides")
  if cfg.neck_slide then
    row.percent("neck_slide_amount", "Slide amount %", "How far the head turns in a slide")
    row.percent("neck_slide_speed", "Slide speed %", "How fast the view follows a slide. 100: NeckFX")
    row.percent("neck_slide_from", "Slide starts at %", "How much slide before the view turns. 0: at once")
  end
  row.switch("neck_track", "Track following", "The head turns into the bend you are on")
  if cfg.neck_track then
    row.percent("neck_track_amount", "Track amount %", "How far the head turns into a bend")
    row.percent("neck_track_speed", "Track speed %", "How fast the view turns into a bend")
    row.slider("neck_track_distance", "Track distance", "How many metres ahead it looks")
  else
    row.percent("neck_steering", "Steering following", "How far the head turns with the front wheels")
    row.percent("neck_steer_speed", "Steering speed %", "How fast the view follows the front wheels")
  end
end}

PAGES.head = {title = "IN-CAR VIEW: HEAD AND POSITION", up = "inside", size = 7, draw = function()
  if cfg.neck_view == 2 then
    row.label("The hood view: fixed to the car")
    row.slider("neck_hood_height", "Hood view height", "Higher or lower, in metres")
    row.slider("neck_hood_forward", "Hood view forward", "Forward or back, in metres")
  elseif cfg.neck_view == 3 then
    row.label("The bumper view: fixed to the car")
    row.slider("neck_bumper_height", "Bumper view height", "Higher or lower, in metres")
    row.slider("neck_bumper_forward", "Bumper view forward", "Forward or back, in metres")
  else
    row.percent("neck_lean", "Lean in corners %", "How far the head is pushed sideways in a corner")
    row.percent("neck_tilt", "Head tilt %", "How much the view tilts with that lean")
    row.percent("neck_push", "Braking and power %", "How far the head goes forward and back")
    row.percent("neck_bumps", "Bumps %", "How much the head bobs over bumps")
    row.slider("neck_seat_height", "Seat height", "The head higher or lower, in metres")
    row.slider("neck_seat_forward", "Seat forward", "The head forward or back, in metres")
  end
end}

PAGES.screen = {title = "SCREEN AND RUMBLE", size = 7, draw = function()
  local styles = {[0] = "off", table.unpack(STYLES)}
  local style = row.pick("Gear panel", styles, cfg.gear_panel and cfg.panel_style or 0,
    "The look of the gear display. 0 hides it")
  if style then
    SET.keep("gear_panel", style > 0)
    if style > 0 then SET.keep("panel_style", style) end
  end
  row.switch("drift_score", "Drift score (cars)", "Points for long, fast slides")
  row.switch("balance_dial", "Balance dial (bikes)", "The round dial beside the bike in a wheelie")
  row.switch("wheelie_length", "Wheelie length (bikes)", "Its metres and your best, as a wheelie ends")
  rows.n = rows.n + 1
  tips["Speed in mph"] = "Off: km/h"
  local mph = vh.ui.checkbox("Speed in mph", cfg.units == "mph")
  if mph ~= (cfg.units == "mph") then SET.keep("units", mph and "mph" or "kmh") end
  -- the pad's rumble on one row: how strong, 0 = off
  rows.n = rows.n + 1
  tips["Shift rumble"] = "The pad buzzes when it is time to shift. 0 is off"
  local buzz = cfg.limiter_buzz and clamp(math.floor(cfg.buzz_strength / 0.25 + 0.5) * 0.25, 0.25, 3) or 0
  local got = vh.ui.slider("Shift rumble", buzz, 0, 3, 0.25)
  if math.abs(got - buzz) >= 0.01 then
    got = tonumber(string.format("%.2f", got))
    SET.keep("limiter_buzz", got > 0)
    if got > 0 then SET.keep("buzz_strength", got) end
  end
end}

-- What shuts the menu: Circle with the pad in hand, else its key
function M.wayOut() return C.onPad() and C.button("b") or cfg.key_menu ~= "" and cfg.key_menu or "Esc" end

for k, p in pairs(buttons.pages(M, function()
  SET.check()
  keys.bind()
  if G then G.rebound() end
  M.held()
end)) do PAGES[k] = p end

local ALL = TAG .. " (everything)"
local sureReset
local function mainPage()
  if row.switch("mod_on", ALL, "The whole mod, on or off") then
    C.note(cfg.mod_on and TAG .. " ON" or TAG .. " OFF: the game as it comes")
  end
  if not cfg.mod_on then
    row.label("Everything is off: the game as it comes")
  else
    row.label(status())
    row.page("cars", "Cars", "The key, manual gears, brakes, drifting")
    row.page("bikes", "Bikes", "The kickstart, gears, wheelies, the bunny hop")
    if M.extra then row.page(M.extra.name, M.extra.label, M.extra.tip) end
    row.page("camera", "Camera", "The game's own, the drift camera or in-car")
    row.page("screen", "Screen and rumble", "Gear panel, dials, km/h or mph, rumble")
    row.page("buttons", "Buttons", "Change the pad's buttons and the keyboard's keys")
    row.line()
    local now = vh.ticks()
    local sure = sureReset and now - sureReset < 3000
    if row.button(sure and "Sure? Press again" or "Reset all settings",
       sure and "What you set in this menu will be lost" or "Every setting back to the config file's value") then
      if sure then
        sureReset = nil
        SET.reset()
        if G then G.reset() end
        if W then W.reset() end
        keys.bind()
        C.note(TAG .. ": every setting is back at its default")
      else
        sureReset = now
      end
    end
  end
  if row.button("Close (" .. M.wayOut() .. ")", "Closes the menu") then
    closing = true
  end
end

-- ---- the window ----------------------------------------------------------------------------------------------------

-- ViceHook's window draws its rows with the mod's own vh.draw.text and vh.draw.rect, so those two are stood in for
-- while it draws and put back straight after: the rows in Impact, the title outlined, and the row under the cursor
-- noted for the line at the foot.
local title
local X, Y, WIDE = 0.04, 0.02, 0.27
local function window(fn)
  local plain, box = vh.draw.text, vh.draw.rect
  local hotNext = false
  hotRow = nil
  local function text(t, x, y, size, color, align)
    if hotNext then hotNext, hotRow = false, t end
    if t == TITLE and HAS.styled then
      if title == nil then
        title = vh.text_style({size = size * 1.15, font = 1, color = SUN, gradient = WHITE, outline = 0.0018,
          outline_color = 0x12061AFF}) or false
      end
      if title then return vh.draw.text_styled("ViceUnleashed", x, y - size * 0.15, 0, 0, title) end
    end
    plain(t, x, y - size * 0.02, size, color, align or 0, 1)
  end
  local function rect(x, y, w, h, c, ...)
    if c == COLORS.hot or c == HOT then hotNext = true end
    return box(x, y, w, h, c, ...)
  end
  vh.draw.text, vh.draw.rect = text, rect  -- luacheck: ignore 122
  local ok, open = pcall(vh.ui.window, TITLE, X, Y, WIDE, fn)
  vh.draw.text, vh.draw.rect = plain, box  -- luacheck: ignore 122
  return ok, open
end

-- ViceHook keeps a window's cursor where it was left and has no call to move it. But a cursor on a row that can't be
-- stood on moves to the next that can: so the first frame of a page has one row that can be, where the cursor is to
-- be, and empty ones round it. AT: 1, or coming back from a page the row that led there.
local MAIN_ROWS = 13
local function place(at)
  local size = page and PAGES[page].size or MAIN_ROWS
  for i = 1, math.max(size, at) + 2 do
    if i == at then vh.ui.button(" ") else vh.ui.label("") end
  end
end
-- (a page's title is its first row, so the cursor starts on the second)
local function back()
  local from = page
  if C.locked then closing = true return end  -- (a stage's page is the only one)
  local up = from and PAGES[from].up
  if type(up) == "function" then up = up() end
  page = up and PAGES[up] and up or nil
  first = from and rows.from[from] or 1
end

function M.draw()
  if C.old then M.shut() end
  if not C.menuOpen then return end
  C.drew = true
  local tinted = 0
  if HAS.tint then
    for name, c in pairs(COLORS) do
      vh.ui.push_color(name, c)
      tinted = tinted + 1
    end
  end
  if page and not cfg.mod_on then page = nil end
  if C.locked and page ~= M.LOCKED then page, first = M.LOCKED, 1 end
  local waits = buttons.waits(C.now)
  local failed
  local ok, open = window(function()
    if first then
      local at = first
      first = nil
      return place(at == 1 and page and 2 or at)
    end
    rows.n = 0
    local was = page
    if page then
      row.label(PAGES[page].title, SUN)
      if PAGES[page].part then
        -- (a page of a part that can fail by itself: that part is stopped, never the menu)
        local good, err = pcall(PAGES[page].draw)
        if not good then failed = {PAGES[page].part, err} end
      else
        PAGES[page].draw()
      end
      if page ~= was then return end  -- (its foot is the next page's)
      if buttons.on then row.label("Back")
      elseif C.locked then
        if row.button("Close (" .. M.wayOut() .. ")", "Back to the stage") then closing = true end
      elseif row.button("Back", "Back to the page before") then back() end
    else
      mainPage()
    end
    local said, color
    if page and PAGES[page].foot then said, color = PAGES[page].foot() end
    vh.ui.label(said or hotRow and tips[hotRow] or "", color or BLUSH)
  end)
  if tinted > 0 then vh.ui.pop_color(tinted) end
  if not ok then error(open, 0) end
  if failed then
    page, first = nil, 1
    return M.failed(failed[1], failed[2])
  end
  if M.extra and M.extra.beside then M.extra.beside(X, Y, X + WIDE) end
  if not open and waits then
    -- (a row waits for a button, or got it in this frame: Circle is that button, Escape and Backspace end the wait)
    local pad = C.pad()
    if buttons.on and (buttons.keys or not (pad and pad.b)) then buttons.stop(C.now) end
    vh.ui.focus(TITLE)
  elseif not open and page and not closing and not C.locked then
    -- backed out of a page (Escape, Backspace, Circle): the page before it, the menu still open
    back()
    vh.ui.focus(TITLE)
  elseif not open or closing then
    M.shut()
  end
end

-- ---- opening and closing -------------------------------------------------------------------------------------------

M.LOCKED = "rally"  -- the page there is while a stage is on
function M.shut()
  if not C.menuOpen then return end
  buttons.stop(C.now)
  C.menuOpen, closing, page, first = false, false, nil, nil
  pcall(vh.ui.focus, nil)
end

function M.toggle()
  if not HAS.ui then return vh.notify(TAG .. ": this ViceHook has no in-game windows (needs 0.24 or newer)") end
  if C.old then return C.oldSaid() end  -- (the old version opens its own menu on the same key, in the same place)
  if C.menuOpen then return M.shut() end
  if C.paused or C.shy then return end  -- (not over the pause menu, the map or one of the game's hold menus)
  C.menuOpen, closing, page, first = true, false, nil, 1
  rows.from = {}
  -- (with a stage on it opens on the rally side's page: that is what he is after; back from there is the first page)
  local at = cfg.mod_on and M.extra and M.extra.first and M.extra.first()
  if at and PAGES[at] then page = at end
  vh.ui.focus(TITLE)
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
-- The rally side's pages: PAGES by name, NAME the first of them, its row between the bikes and the camera. FIRST says
-- on which page the menu opens (nil: its own), BESIDE is told on every frame where the open menu is.
function M.add(part, name, label, tip, pages, first_, beside)
  M.extra = {part = part, name = name, label = label, tip = tip, first = first_, beside = beside}
  for k, p in pairs(pages or {}) do p.part = part PAGES[k] = p end
end
function M.drop(part)
  if not (M.extra and M.extra.part == part) then return end
  M.extra = nil
  for k, p in pairs(PAGES) do if p.part == part then PAGES[k] = nil end end
  if page and not PAGES[page] then page, first = nil, 1 end
end
function M.failed() end  -- (part, error) a part's page failed: main.lua stops the part
-- From a part's own page: on to another, or the menu closed
function M.go(name)
  if not PAGES[name] or name == page then return end
  rows.from[name] = rows.n
  page, first = name, 1
end
function M.close() closing = true end
-- The menu opened on a page, by the mod itself. False if it can't be now.
function M.open(name)
  if not HAS.ui or C.menuOpen or C.paused or C.shy or not PAGES[name] then return false end
  if C.locked and name ~= M.LOCKED then return false end
  C.menuOpen, closing, page, first = true, false, name, 1
  rows.from = {}
  vh.ui.focus(TITLE)
  return true
end

keys.on("key_menu", "menu", M.toggle)
keys.pad("pad_menu", "menu")
function M.unload() M.shut() end

return M
