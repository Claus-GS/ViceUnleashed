-- The gears, the key, drifting and the cameras: Vice Shift, on this mod's base (core.lua).
-- https://github.com/Claus-GS/ViceShift (MIT licence)
--
-- Cars get all of it. Motorbikes and quads get the gears (manual_bikes) and nothing that is a car's: no key to turn,
-- no left-foot braking, no handbrake help, no drift score, no in-car view, and the drift camera only if config.lua
-- asks for it. A bike's engine is the kick's (wheelie.lua). Bicycles, boats and aircraft are left alone.
--
-- How it drives. GTA VI has no known native for its gearbox, so this gearbox is simulated on top of the game's own
-- automatic one. GTA VI's driving ignores a script's control blocks and any engine power below normal, so the limits
-- go through the car's own physics speed cap instead, which the plugin sets (ViceHook's VH_HANDLING_SPEED_CAP):
--   * each gear has a top speed, its rev limiter: there the car gains no more speed, its physics otherwise untouched.
--   * a downshift that would over-rev is refused; with that off the cap comes down gently, like engine braking.
--   * a gear too high for the speed bogs: the cap only lets the car speed up slowly.
--   * each shift holds the speed for shift_time, the gap in drive of a real shift.
--   * a short gear pulls harder than the game's automatic would (low_gear_torque, through the game's power multiplier,
--     which does work above 1), so you can hold 2nd or 3rd and keep the rear wheels spinning through a drift.
--   * race mode is for grip driving: no extra pull, and wheelspin that reaches the limiter gains no more speed.
-- The drift camera is the game's own, placed by the plugin on every frame it draws (HAND.one).

local C = require("core")
local SET = require("settings")
local keys = require("keys")
local cfg, HAS, try, call, broken = SET.cfg, C.HAS, C.try, C.call, C.broken
local TAG = C.TAG
local RANGES, SDL_BUTTON = SET.RANGES, SET.SDL_BUTTON
local ELECTRIC = {raiden = true, schutzen = true}  -- one gear, like Forza's EVs: left automatic

local M = {}  -- what main.lua and the menu use

local INPUT_ACCELERATE = vh.joaat("INPUT_VEH_ACCELERATE")
local INPUT_BRAKE = vh.joaat("INPUT_VEH_BRAKE")
local INPUT_HANDBRAKE = vh.joaat("INPUT_VEH_HANDBRAKE")

-- ---- state ---------------------------------------------------------------------------------------------------------

local S = {
  on = true,
  car = nil, ready = false, skip = false, camOk = false, name = nil, bike = false, kind = nil,
  gear = 1, n = 6, tops = {}, vmax = 0,
  powered = false,                 -- this mod set the car's power above 1
  cutUntil = 0, shiftSpeed = 0, limiting = false, limCap = nil, accRef = 4.0, accS = 0, prevSpeed = nil,
  speed = 0, rpm = 0.13, reversing = false, slipCos = 1, onWheels = true, vx = 0, vy = 0, tvx = 0, tvy = 0,
  -- the stall, launch control, a downshift's blip or jolt, the handbrake, and the pushes (engine braking)
  stalled = false, stallSince = nil, crankUntil = nil, launchSince = nil, launchArmed = false, blipUntil = 0,
  launching = false, shock = nil, hbSince = nil, hbHeld = false, kickMs = 400,
  kicking = false,                 -- a bike whose engine waits for its kick (wheelie.lua has it)
  noPush = false, noTwist = false, pushed = nil, twisted = false, heading = nil, turnAvg = 0, turnJump = 0,
  ebAsked = 0, ebGot = 0, ebMs = 0, ebSaid = 0, ebFrom = nil, ebDv = 0, ebDt = 0,
  lfb = false, lfAsked = 0, lfGot = 0, lfMs = 0, lfSaid = 0, lfFrom = nil, lfDv = 0, lfDt = 0,  -- left-foot braking
  flungAt = nil, spunAt = nil,
  prevPos = nil, lastNow = nil, frames = 0, faded = false,
  clock = nil, frameMs = 1000 / 60, clockBy = 1, clockSaid = 0,  -- the frame clock (frameClock)
  clockSums = {n = 0, ticks = 0, ft = 0, ftN = 0, gm = 0, gmN = 0},
  padUp = false, padDown = false, wantUp = false, wantDown = false, wantBest = false,
  flash = nil, flashUntil = 0,
  capRefused = false, backstopSaid = false, driveMs = 0, perfAt = 0,
  -- the drift camera
  camYaw = nil, camWait = nil, gameplayKnown = nil, gameplayBefore = false,
  buttonsReach = nil,  -- the plugin saw the game read the shift buttons where it can hide them (true), or not (false)
  -- the clutch, the limiter's buzz, the phone
  clutchIn = false, kickUntil = 0, kickPower = 1, throttle = 0, badClutchKey = false, neutral = false,
  buzzAt = 0, phoneAside = false, phoneSaid = false,
  aside = nil, stoodSince = nil, fadedAt = nil, inside = false, insideAt = nil,  -- standAside
}
local IDLE = 0.13
local SLIP = {0.60, 0.35, 0.20, 0.12}  -- the clutch lets each low gear rev this far off the line

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end
local function toUnits(ms) return ms * (cfg.units == "mph" and 2.23694 or 3.6) end
local function unitName() return cfg.units == "mph" and "mph" or "km/h" end

-- ---- the word to the plugin, and giving the car back ---------------------------------------------------------------

-- The mod's tuning table: numbers and functions. (This file is near Lua's limit of 200 local names in one function,
-- so what is new goes in here.)
local HAND = {}
-- Each car's own gear count, for the mod's own gears (car_gears). The plugin reads a car's gearbox while the state it
-- is sent says "native": 1, and says what it found about ten times a second. With "gear": 0 it holds no gear: the
-- game's gearbox is only looked at. So a car whose count isn't known yet is asked about for a moment as the player
-- sits down in it (ask, from setUp), the answer is kept by the model's name for the run (known: a number, or false
-- for a car with no gearbox to read), and the mod's gears are spread again over that many (HAND.ownGears).
HAND.driveWord = {}
HAND.OWN = {known = {}, WAIT = 3000}  -- ms: an answer is waited for this long (it comes within a few frames)

-- What the plugin is to do in this frame: the speed cap, the gear to hold in the game's own gearbox, the buttons to
-- keep from the game. core.lua sends it, with what the bikes' half wants, once the frame is worked out.
local function sendState(now, cap, hide)
  local A = HAND.OWN.ask
  if A then
    A.till = A.till or now + HAND.OWN.WAIT
    if now > A.till or A.car ~= S.car then A, HAND.OWN.ask = nil, nil end
  end
  local D = HAND.driveWord  -- (one table, filled anew on every frame)
  D.cap, D.gear, D.native = cap or 0, S.holdGear or 0, (cfg.native_gears or A) and 1 or 0
  C.drive = D
  C.hide.gears = hide
end

local function hideMask()
  return C.bit(cfg.pad_up) | C.bit(cfg.pad_down) | (cfg.clutch and C.bit(cfg.pad_clutch) or 0)
end

-- Ends the held shift rumble (see limiterBuzz).
local function buzzStop()
  if S.buzzing then try("PAD::STOP_CONTROL_SHAKE", 0) end
  S.buzzing, S.buzzOff = false, nil
end

-- Gives the car back to the game. PAUSE: an engine the key has off stays off, and so does its state.
local function release(car, pause)
  local off = pause and S.engineCut
  if car and S.engineCut and not off then
    -- the engine is the game's again: running while the player still sits at the wheel (the mod switched off, a
    -- shop, a reload), off and free to start by itself once he is out
    local okMe, me = call("PLAYER::PLAYER_PED_ID")
    local okSeat, driver = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", car, -1)
    C.engine("key", car, okMe and okSeat and me ~= nil and driver == me, true)
  end
  if not off then S.engineCut, S.stalled, S.keyOff, S.crankUntil, S.armKey = false, false, false, nil, false end
  if not pause then S.neutral, S.stood = false, nil end
  if car and S.powered then
    local ok, exists = call("ENTITY::DOES_ENTITY_EXIST", car)
    if ok and exists then call("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", car, 1.0) end
  end
  S.powered, S.limiting, S.limCap, S.clutchIn, S.kickUntil = false, false, nil, false, 0
  S.stallSince, S.launchArmed, S.launchSince, S.launching, S.holdGear = nil, false, nil, false, 0
  S.shock, S.hbHeld, S.hbSince, S.pushed, S.twisted, S.ebFrom = nil, false, nil, nil, false, nil
  S.lfb, S.lfFrom, S.kicking = false, nil, false
  buzzStop()
  C.drive, C.hide.gears = nil, nil
end

-- ---- the drift camera ----------------------------------------------------------------------------------------------
--
-- The drift camera is the game's own follow camera, placed on every frame the game draws by ViceUnleashed.asi
-- (HAND.one below; the rule itself is plugin/chasefx.h). No camera is made here, nothing is blended and nothing
-- switches: a look behind or to a side is the same camera swung round the car. When another camera of the game's
-- takes over (a cutscene, the phone's), nothing is placed, and the view is back with the game's own camera.

-- Ends the drift camera: the plugin eases the view back to the game's own. This side's swing starts anew with the
-- next camera (and so does the nose's turning speed: where it pointed when last looked at gave one tick's false
-- speed as the camera came back after the phone or the weapon wheel).
local function camOff()
  S.swing, S.easedAim, S.prevNose, S.snap, S.lookS = nil, nil, nil, nil, nil
  S.dragK, S.dragLook = nil, nil
  if S.one then
    S.one = nil
    pcall(vh.emit, C.EV .. "chase", {on = 0})
  end
end

-- The same camera on every car: its height is kept above the road, not above the car's middle, which sits higher or
-- lower from car to car (0.29 m above the road on the Cypher, 0.46 m on the Futo). The car's ride height is measured
-- on its wheels at under 8 m/s, as the median of sixty ticks to the nearest 5 cm, and then held, so the camera
-- never follows the body's bounce. It is remembered for each model (vh.store, "ride"), so a car known already has
-- its camera in place from the first frame, and the same place every time: a new measurement only replaces the
-- remembered one when it is 10 cm or more away (a lowered car), not for the odd 5 cm.
local RIDE = 0.45  -- the usual height of a car's middle above the road, that cam_height is from
local RIDE_MOST = 2.5  -- (the biggest trucks' middles: 1.5 was the most, and left those out)
local RIDES = nil
local function rideKnown(name)
  if not RIDES then
    local t = vh.store.get("ride", {})
    RIDES = type(t) == "table" and t or {}
  end
  local h = name and RIDES[name]
  return type(h) == "number" and h == h and h >= 0.1 and h <= RIDE_MOST and h or nil
end
local function rideTick()
  if S.rideDone or not S.car or not S.onWheels or S.speed > 8 then return end
  local h = try("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", S.car, true)
  if type(h) ~= "number" or h ~= h or h < 0.1 or h > RIDE_MOST then return end
  S.rideAt = S.rideAt or {}
  S.rideAt[#S.rideAt + 1] = h
  if #S.rideAt >= 60 then
    table.sort(S.rideAt)
    local ride, known = math.floor(S.rideAt[30] * 20 + 0.5) / 20, rideKnown(S.name)
    S.rideDone, S.rideAt = true, nil
    if known and math.abs(ride - known) < 0.075 then return end  -- as remembered, or as good as
    S.ride, S.fit = ride, nil
    if S.name then
      RIDES[S.name] = ride
      vh.store.set("ride", RIDES)
    end
    vh.log(string.format("%s: %s sits %.2f m up: the camera is %.2f m %s for the same view", TAG, S.name or "this car",
      S.ride, math.abs(RIDE - S.ride), S.ride < RIDE and "higher on it" or "lower on it"))
  end
end

-- The same view of every vehicle (cam_fit). claus, Dec 30: "automatically adjust to the height and distance of the car
-- that I'm using, so I don't have to manually change if I'm in a truck or a car". The distance and the height set are
-- for a usual car, and any car within FIT's usual sizes has exactly those. Past them the camera goes with the size:
--   back   how much further the back bumper is from the middle, which the distance is from (so a long truck doesn't
--          swallow the camera), and the room left behind it as many times bigger as the vehicle looks (its width and
--          height taken together)
--   up     the height over the road, and the point looked at, as many times bigger as the roof is higher
-- The game says a vehicle's box (its lowest and highest corner from its middle). It is asked as the player sits down,
-- and once more as he drives off: an open door is in the box (claus's caracara4x4, Dec 30: 3.4 m wide as he got in,
-- 2.5 with the doors shut), so the smaller of the two is held, and the camera glides to it.
-- No answer, or an odd one: the camera as set.
HAND.FIT = {TAIL = 2.3, TAIL_MIN = 2.0, TAIL_MAX = 2.5,  -- metres from a usual car's middle to its back bumper
  ROOF_MIN = 1.15, ROOF_MAX = 1.5,                       -- metres from the road to its roof
  LOOK_MIN = 1.5, LOOK_MAX = 1.75,                       -- the root of its width times its height
  MOVING = 3,                                            -- m/s: the doors are shut by then
  LEAST = 0.85, MOST = 3}                                -- how many times nearer or further at most
-- (an aircraft's top over its middle, metres, for flight.lua; nil: the game doesn't say)
function C.topOf(car)
  HAND.FIT.boxes = HAND.FIT.boxes or {vh.buffer(16), vh.buffer(16)}
  local a, b = HAND.FIT.boxes[1], HAND.FIT.boxes[2]
  local top = call("ENTITY::VI_GET_ENTITY_BOUNDING_BOX", car, a, b) and b:f32(8)
  return top and top > 0 and top < 25 and top or nil
end
function HAND.fitMeasure(car)
  S.box, S.fit = nil, nil
  if not car or not (S.class == "car" or S.class == "boat") then return end
  HAND.FIT.boxes = HAND.FIT.boxes or {vh.buffer(16), vh.buffer(16)}
  local a, b = HAND.FIT.boxes[1], HAND.FIT.boxes[2]
  if not call("ENTITY::VI_GET_ENTITY_BOUNDING_BOX", car, a, b) then return end
  local wide, long, tail = b:f32(0) - a:f32(0), b:f32(4) - a:f32(4), -a:f32(4)
  local low, top = a:f32(8), b:f32(8)
  -- (a box round the vehicle's own middle, and of a vehicle's size: every comparison is false for a NaN)
  if not (wide > 0.8 and wide < 12 and long > 1.5 and long < 60 and tail > long * 0.2 and tail < long * 0.8 and
          low < 0.5 and low > -5 and top > 0 and top - low > 0.5 and top < 25) then
    vh.log(string.format("%s: %s's size makes no sense (%.1f x %.1f m, %.1f to %.1f up): the camera is as set", TAG,
      S.name or "this car", wide, long, low, top))
    return
  end
  S.box = {wide = wide, long = long, tail = tail, low = low, top = top}
end
-- The second look, on the first frame over FIT.MOVING
function HAND.fitAgain(now)
  if S.boxSure or not S.box or not S.speed or S.speed < HAND.FIT.MOVING then return end
  S.boxSure = true
  local box, fit = S.box, S.fit
  HAND.fitMeasure(S.car)
  local new = S.box
  if new and (new.wide < box.wide - 0.05 or new.top < box.top - 0.05 or new.long < box.long - 0.05) then
    S.glideUntil = math.max(S.glideUntil or 0, now + 2 * HAND.DRAG_S * 1000)
  else
    S.box, S.fit = box, fit
  end
end
-- How the camera goes with the vehicle driven: {back, look, roof}, or nil for a usual car and with cam_fit off
function HAND.fit()
  local box = cfg.cam_fit and S.class == "car" and S.box
  if not box then return nil end
  if S.fit == nil then
    local F = HAND.FIT
    local function past(x, least, most) return x < least and x / least or x > most and x / most or 1 end
    local roof = math.max(box.top + (S.ride or -box.low), 0.5)
    local tail = box.tail
    local f = {back = tail > F.TAIL_MAX and tail - F.TAIL_MAX or tail < F.TAIL_MIN and tail - F.TAIL_MIN or 0,
      look = clamp(past(math.sqrt(box.wide * roof), F.LOOK_MIN, F.LOOK_MAX), F.LEAST, F.MOST),
      roof = clamp(past(roof, F.ROOF_MIN, F.ROOF_MAX), F.LEAST, F.MOST)}
    S.fit = (f.back ~= 0 or f.look ~= 1 or f.roof ~= 1) and f or false
    vh.log(string.format("%s: %s is %.1f m long, %.1f wide and %.1f high: the camera is %s", TAG, S.name or "this car",
      box.long, box.wide, roof, not S.fit and "as set" or string.format("%.1f m back for %.1f set, and %.1f m over " ..
      "the road for %.1f", HAND.fitBack(cfg.cam_distance), cfg.cam_distance, HAND.fitUp(cfg.cam_height + RIDE),
      cfg.cam_height + RIDE)))
  end
  return S.fit or nil
end
-- A distance from the car's middle, and a height over the road, as set, for the vehicle driven
function HAND.fitBack(d)
  local f = HAND.fit()
  return f and math.max(HAND.FIT.TAIL + f.back + (d - HAND.FIT.TAIL) * f.look, 1.5) or d
end
function HAND.fitUp(h)
  local f = HAND.fit()
  return f and h * f.roof or h
end

-- (the drag wheelie's camera is the drift camera with a place of its own: S.dragK says how far the view has gone
-- over to it, 0 to 1)
function HAND.dragMix(drift, own)
  local k = S.dragK or 0
  return drift + (own - drift) * k * k * (3 - 2 * k)
end
-- The wheelie camera wanted now: "run", "after" (the view on its way back), or nil. wheelie.lua says when (C.drag).
function HAND.dragCam() return cfg.drag_cam and C.drag or nil end
-- Bikes and boats have a distance and a height of their own (claus, Dec 30: "I also want to rework the boat camera ...
-- And I also want a the drift cam on bikes"). A bike's are metres from its middle, as a car's. A boat's are metres
-- behind its stern and over its highest point, so the same numbers are the same view of a dinghy and of a blade500,
-- 17 m long. (A mast is no roof to look over: TALL is the most of a boat's length that its height counts for.)
HAND.BOAT = {TAIL = 3, TOP = 1.2, TALL = 0.3, FAR = 28, HIGH = 14, LAG = 0.7, BOW = 0.6, BOWLESS = 2.5, HEAVE = 4,
  AIM = 0.6}
function HAND.boatTop()
  local b = S.box
  return b and clamp(b.top, 0.4, math.max(0.4, b.long * HAND.BOAT.TALL)) or HAND.BOAT.TOP
end
function HAND.camBack()
  if S.class == "boat" then
    return math.min((S.box and S.box.tail or HAND.BOAT.TAIL) + cfg.boat_cam_distance, HAND.BOAT.FAR)
  elseif S.class == "bike" then return cfg.bike_cam_distance end
  return HAND.fitBack(HAND.dragMix(cfg.cam_distance, cfg.drag_cam_distance))
end
local function camH()
  if S.class == "boat" then return math.min(HAND.boatTop() + cfg.boat_cam_height, HAND.BOAT.HIGH) end
  if S.class == "bike" then return cfg.bike_cam_height + RIDE - (S.ride or RIDE) end
  return HAND.fitUp(HAND.dragMix(cfg.cam_height, cfg.drag_cam_height) + RIDE) - (S.ride or RIDE)
end
-- How high the vehicle's top is over its middle, for the camera that keeps out of the world: with a wall behind the
-- car the camera slides in over the roof, not into it. A car's is its box's, a boat's without its mast, a bike's is
-- its rider's head. 0: not known, and the plugin takes a guess of its own.
HAND.BIKE_TOP = 1.05
function HAND.camTop()
  if S.class == "bike" then return HAND.BIKE_TOP end
  if S.class == "boat" then return S.box and HAND.boatTop() or 0 end
  return S.box and clamp(S.box.top, 0.3, 12) or 0
end
-- How far its roof goes ahead of its middle and behind it, metres: a car's is its cabin's, a truck's nearly all of it
function HAND.roofHalf()
  if S.class == "bike" then return 0.4 end
  local b = S.box
  return b and b.long * (b.top + (S.ride or RIDE) > 2 and 0.45 or 0.25) or 1.1
end
local function aimAt()
  if S.class == "boat" then return {x = 0, y = 0, z = HAND.BOAT.AIM} end
  return {x = 0, y = 0, z = HAND.fitUp(0.7 + RIDE) - (S.ride or RIDE)}
end

-- ---- this side's own swing ----
-- The rule for where the drift camera looks from (swingTarget, HAND.dead, the eased aim, the spring) is worked out
-- by the plugin on every frame drawn, from the car's place on that frame (plugin/chasefx.h has it number for
-- number). It is worked out here as well, on the frames this script is run on: the plugin's begins where this one
-- is (the camera's first frame, after another camera showed, after a respawn).
-- The swing follows its aim from behind: by twice the aim's turning speed over the camera's lag setting, which is
-- 80 degrees in a donut of 200 degrees a second and half a turn at 450 (lag 5). Past half a turn the short way to
-- the aim is the other way round, and the view would flip to the car's other side and back. So the swing is never
-- further behind its aim than this, and is carried along from there.
HAND.FAR = math.rad(120)
HAND.DRAG_S = 1.3  -- seconds the wheelie camera takes to get to its place, and back

-- A critically damped spring on an angle: at Y with speed V, pulled towards TARGET for DT seconds at stiffness K.
-- Solved exactly, so a long frame can't make it overshoot.
local function spring(y, v, target, k, dt)
  local x = wrap(y - target)
  local e = math.exp(-k * dt)
  local c = v + k * x
  return wrap(target + (x + c * dt) * e), (v - k * c * dt) * e
end

-- At drift speeds the aim is eased into the spring: a first-order lag of an eighth of a second (1 / EASE_AIM), so a
-- swing into, out of or across a slide starts and ends softly.
HAND.EASE_AIM = 8

-- The road's slope. The camera's place is worked out level in the world, which on a hill puts it too high over the
-- road behind a car that climbs (looking down on its roof) and too low behind one that descends, for as long as the
-- hill lasts; and a car turning slowly on a slope leans a different way every moment, which a camera carried with
-- it had to chase. So the camera's height goes with the road: the road's rise for each metre east and north
-- (S.grade), learnt from where the car itself goes (how much it climbs for each step it drives: the body's lean,
-- different on every car, has no part in it). Each step corrects the slope along the way driven, over about
-- GRADE_LEN metres (and no quicker than GRADE_RATE), so a bump doesn't reach the view; across the way driven, what
-- was learnt fades over GRADE_FADE metres; nothing is learnt with a wheel off the ground. Kept in the world's
-- axes, so a car turning on a steady slope changes nothing. The plugin raises or lowers the camera by the road's
-- rise from the car to where the camera sits.
-- (At speed GRADE_RATE is a third of a second, and dips of 2 to 3 % half a second long moved the camera 13 to 20 cm
-- against the car at 33 to 41 m/s, in his recording of Dec 21, 1:12 AM: "going very high speed, it might be like
-- moving the camera up or down". So above 20 m/s the rate comes down, to HAND.GRADE_FAST by 30: replayed on that
-- drive, 1 halves the biggest move in half a second, 0.10 m for 0.22, for up to 0.26 m off the road's height for a
-- moment on a hill taken that fast, from 0.17. Slower than that, turning and drifting on a slope, it is as it was.)
local GRADE_LEN, GRADE_RATE, GRADE_FADE = 4, 3, 30  -- metres, a second, metres
HAND.GRADE_FAST = 1
local GRADE_MAX = 0.6                                -- (31 degrees)

HAND.REAR = 1.3  -- metres from a car's middle to its back axle, about
HAND.REAR_BIKE = 0.7  -- (and a bike's)
-- A drag launch teaches no slope until it is under way: the car sinks on its back springs as it pulls off, 8 cm in
-- its first metre or so, and that was taken for a road going down. A slope is learnt a tenth of a metre at a time,
-- which below 6 m/s is every second or third frame, so the camera nodded in steps for the first 0.7 s, just as it
-- went over to the wheelie's (his clip of Dec 28, 6:36 PM, at 3.0 to 3.6 s). So none of it is learnt up to the first
-- of these speeds (m/s), and all of it from the second on.
HAND.GRADE_OFF, HAND.GRADE_ON = 6, 12
local function gradeTick(pos, dt, fv)
  -- (a boat climbs waves, not hills)
  if not cfg.cam_follow_road or S.class == "boat" or not pos or type(pos.z) ~= "number" then S.grade = nil return end
  local G = S.grade
  -- in a drag wheelie the car's middle rises with its nose, and that is no hill: the slope is learnt from its back
  -- axle, which stays on the road
  -- (and a bike's wheelie is no hill either)
  local rear = (C.drag == "run" or S.class == "bike" and C.wheelie == true) and fv ~= nil
  if rear then
    local back = S.class == "bike" and HAND.REAR_BIKE or HAND.REAR
    pos = {x = pos.x - back * fv.x, y = pos.y - back * fv.y, z = pos.z - back * (fv.z or 0)}
  end
  if G and G.rear ~= rear then
    G.rear, G.at, G.t = rear, {x = pos.x, y = pos.y, z = pos.z}, 0
    return
  end
  if not G then
    S.grade = {rear = rear, x = 0, y = 0, at = {x = pos.x, y = pos.y, z = pos.z}, t = 0}
    return
  end
  G.t = G.t + dt
  local dx, dy, dz = pos.x - G.at.x, pos.y - G.at.y, pos.z - G.at.z
  local d2 = dx * dx + dy * dy
  -- (put somewhere else: further than its speed explains. Five metres was the mark at any speed, and at 60 m/s a
  -- frame of a tenth of a second, a hitch as traffic loads, is six: the slope was forgotten and the camera dropped
  -- or rose by all the road's rise at once, 0.9 m in half a second in his recording of Dec 21, 1:26 AM)
  local far = 5 + (S.speed or 0) * 1.0
  if not (S.onWheels or (rear and C.wheelie)) or d2 > far * far then
    -- (in the air, or put somewhere else: nothing to learn from that step)
    G.at, G.t = {x = pos.x, y = pos.y, z = pos.z}, 0
    if d2 > far * far then G.x, G.y = 0, 0 end
    return
  end
  local learn = 1
  if C.dragSet then learn = 0  -- (on both pedals before a launch: it sinks as well, and creeps)
  elseif C.drag then learn = clamp(((S.speed or 0) - HAND.GRADE_OFF) / (HAND.GRADE_ON - HAND.GRADE_OFF), 0, 1) end
  if learn == 0 then G.at, G.t = {x = pos.x, y = pos.y, z = pos.z}, 0 return end
  if d2 < 0.01 then return end  -- a tenth of a metre at a time
  local d = math.sqrt(d2)
  local rate = GRADE_RATE + (HAND.GRADE_FAST - GRADE_RATE) * clamp(((S.speed or 0) - 20) / 10, 0, 1)
  local a = learn * (1 - math.exp(-math.min(d / GRADE_LEN, G.t * rate)))
  local e = clamp(dz, -d, d) - (G.x * dx + G.y * dy)
  local gx, gy = G.x + a * e * dx / d2, G.y + a * e * dy / d2
  local ux, uy = dx / d, dy / d
  local along = gx * ux + gy * uy
  local k = math.exp(-d / GRADE_FADE)
  G.x = clamp(along * ux + (gx - along * ux) * k, -GRADE_MAX, GRADE_MAX)
  G.y = clamp(along * uy + (gy - along * uy) * k, -GRADE_MAX, GRADE_MAX)
  G.at, G.t = {x = pos.x, y = pos.y, z = pos.z}, 0
end



-- Where the drift camera looks along, from the car's nose and its travel (VX, VY): behind where the car is going in
-- a slide. The swing fades in with speed, so at a crawl the camera stays behind the nose (the travel is no guide
-- there), and fades out over a wide band as the car turns past sideways (a spin, or backing up), so the aim never
-- jumps. The same for every car. Also returns the slide angle (radians, 0 at a crawl), and how much of the nose's
-- turning the aim turns with (1 at a crawl: the aim is the nose; a tenth in a drift: the aim is the travel).
-- (For an hour on Dec 20 there was no swing under 6 degrees of slide, coming in by 18: his idea, to have no sway
-- until the slide had a side to it. Then the camera was made to hold still up to a dead point, HAND.dead, which
-- does that at a slide's start, and the band was left as a zone the swing went dead in at the middle of every
-- change from a slide one way to a slide the other: "I still kind of feel that dead zone in the center". Taken out.)
local function swingTarget(nose, vx, vy)
  local v = math.sqrt(vx * vx + vy * vy)
  if v < 0.5 then return nose, 0, 1 end
  local slide = wrap(math.atan(vy, vx) - nose)
  local ws = clamp((v - 4) / 8, 0, 1)
  ws = ws * ws * (3 - 2 * ws)
  local wd = clamp((2.62 - math.abs(slide)) / 1.22, 0, 1)  -- all of it to 80 degrees, none past 150
  local share = cfg.cam_swing * ws * wd
  return wrap(nose + clamp(slide, -1.4, 1.4) * share), slide, math.abs(slide) < 1.4 and 1 - share or 1
end

-- The camera holds still while the car swivels, up to a dead point (his word, Dec 20, 9:34 PM: "the camera is fixed
-- and the car just swivels until a certain dead point and then it goes to whatever the current one is"). While the
-- aim (swingTarget's) stays within HAND.DEAD of where the camera was last at rest, the camera is aimed there still:
-- a wobble, a lane change, the first degrees of a turn or a slide swivel the car in the picture and move no camera.
-- Past it the camera goes with the aim from that moment on, and makes up the angle it is behind by over
-- HAND.DEAD_IN seconds, softly at both ends. The camera is at rest again, where it is, only once the car has
-- SETTLED (no slide to speak of, the nose hardly turning: the caller says) and the aim has stayed within
-- HAND.DEAD_QUIET of one direction, for HAND.DEAD_STILL seconds on end: never in the middle of a slide or a turn
-- (his word, 10:26 PM: "once you're transitioning, it goes back to that less than 8 degrees. So then there is that
-- dead point. So that is a little weird"; it came to rest wherever the aim paused for 0.4 s). Returns the aim to
-- use and how fast that turns on.
HAND.DEAD, HAND.DEAD_IN, HAND.DEAD_STILL, HAND.DEAD_QUIET = math.rad(8), 0.8, 0.7, math.rad(2.5)
HAND.DEAD_TURN = math.rad(8)  -- a second: the nose turning faster than this, the car hasn't settled
HAND.DEAD_SLIDE = math.rad(6)  -- nor has it while it slides by more than this
HAND.SIDE, HAND.SIDE_IN, HAND.SIDE_OUT = math.rad(90), 0.6, 0.35  -- the side look: its angle, and the stick past
-- The looks: R3 behind, the right stick to a side, and the view behind when backing up on purpose (cam_reverse,
-- "Reverse view" on the drift camera's page). Each
-- is the same camera swung round the car by the plugin on every frame drawn, there and back: nothing is cut and no
-- camera changes. His words (Dec 23, 3:35 AM): "make sure there is no more camera switches ... it seems to me like
-- the reverse camera is still a switch ... make sure they aren't switches, and it is using the new frame by frame
-- method"; 2:47 AM: "included with the drift camera and make sure that it has that one function where it's only
-- used where it's needed". (Till then a look was a cut: his word of Dec 21, when a gradual look on the blended
-- script cameras was "too slow and too choppy". And the view behind when reversing was off in the build: backing
-- out after a crash, the cut and the rocking body twitched the view. Now it only comes when the car is backed up
-- on purpose, and it swings.)
-- LOOK_S: about how many seconds a look to a side takes to swing round (0: a cut, as before).
HAND.LOOK_S = 0.3
-- The view behind has one pace, held with R3 or come by itself when backing up. It was half a second. claus, Jan 1,
-- 2:41 PM: "the reverse camera is too aggressive of a switch. It needs to be smoother. And then once you're done
-- holding R3, it should instantly come back and recenter smoothly." So it takes as long as Smooth switching says,
-- times TIMES (0.79 s at its usual 0.45 s; 0.96 s at claus's 0.55 s; with that at 0, half a second as before), and
-- the way back sets off in the frame R3 is let go of and is a little quicker. The plugin lets it take hold bit by bit
-- ("soft": chasefx.h). In the views from inside and behind an aircraft, where the game itself looks behind, the
-- glide goes round at the same pace (HAND.smoothTick).
HAND.BEHIND = {TIMES = 1.75, LEAST = 0.5, MOST = 1.6, BACK = 0.85}
function HAND.behindS(back)
  local B = HAND.BEHIND
  local s = clamp((tonumber(cfg.cam_smooth) or 0) * B.TIMES, B.LEAST, B.MOST)
  return back and math.max(s * B.BACK, B.LEAST) or s
end
-- Going straight again with the camera resting a little off behind the car (the aim steady within HAND.DEAD_STRAIGHT
-- for HAND.DEAD_STILL seconds, the car settled), the camera goes back behind it the same soft way. His words (Dec
-- 21): 1:13 AM, "when you're driving straight and you're not drifting, it feels a little weird ... maybe not
-- centering at low speeds or like the direction": after a bend of under 8 degrees the camera stayed that far off
-- for good. For twenty minutes the hold was for slides only instead, and the camera went with every small turn of
-- the wheel again: 1:33 AM, "significantly" twitchier "since the last changes".
HAND.DEAD_STRAIGHT, HAND.DEAD_OFF = math.rad(1), math.rad(1)
function HAND.dead(aim, rate, dt, settled)
  if not S.one or not S.holdAt then
    S.holdAt, S.holdT, S.holdRef, S.holdStill = aim, nil, aim, 0
  end
  if not S.holdT then
    local off = wrap(aim - S.holdAt)
    if math.abs(off) <= HAND.DEAD then
      if not settled or math.abs(off) <= HAND.DEAD_OFF or math.abs(wrap(aim - S.holdRef)) > HAND.DEAD_STRAIGHT then
        S.holdRef, S.holdStill = aim, 0
        return S.holdAt, 0
      end
      S.holdStill = S.holdStill + dt
      if S.holdStill < HAND.DEAD_STILL then return S.holdAt, 0 end
    end
    S.holdT, S.holdOff, S.holdRef, S.holdStill = 0, off, aim, 0
  end
  S.holdT = S.holdT + dt
  if not settled or math.abs(wrap(aim - S.holdRef)) > HAND.DEAD_QUIET then
    S.holdRef, S.holdStill = aim, 0
  else
    S.holdStill = S.holdStill + dt
  end
  local u = clamp(S.holdT / HAND.DEAD_IN, 0, 1)
  if u >= 1 and S.holdStill >= HAND.DEAD_STILL then
    S.holdAt, S.holdT = aim, nil
    return aim, 0
  end
  return wrap(aim - S.holdOff * (1 - u * u * (3 - 2 * u))), rate + S.holdOff * 6 * u * (1 - u) / HAND.DEAD_IN
end

-- May the drift camera start now? Not while another camera shows (a cutscene's), when the game says so.
local function camAllowed(now)
  if S.camWait and now < S.camWait then return false end
  if S.gameplayKnown then
    local ok, g = call("CAM::IS_GAMEPLAY_CAM_RENDERING")
    if ok and g == false then S.camWait = now + 100 return false end  -- asked again soon: back as soon as it can
  elseif S.gameplayKnown == nil then
    local ok, g = call("CAM::IS_GAMEPLAY_CAM_RENDERING")
    -- (Not the game's own camera just now: this mod's camera from before a reload, on its way out, or the game still
    -- loading. Asked again for a second and a half, once: after a reload the game used to be taken for one that
    -- can't say when its own camera shows, and the camera didn't stand aside for cutscenes until the next car.)
    if ok and g == false and not S.askedOut then
      S.askSince = S.askSince or now
      if now - S.askSince < 1500 then
        S.camWait = now + 50
        return false
      end
    end
    S.askedOut = S.askSince ~= nil
    S.gameplayBefore = ok and g == true
  end
  S.camWait = nil
  return true
end

-- The in-car view (cam_inside). His ask, Dec 22: Assetto Corsa's NeckFX, "an inside drift camera where it swings left
-- and right", with "similar options as neck FX in its own sub category". All of the movement is the plugin's: it puts
-- the game in first person and moves the game's own camera on every frame drawn, so there is no script camera here and
-- nothing to blend. This side says when it is wanted, whether the head may turn, and the menu's options
-- ("viceunleashed:neck", five times a second: the plugin gives the view back when it hears nothing for a second), and
-- keeps the drift camera out of its way. The plugin answers "viceunleashed:view": can it, is the game in first person.
-- When it can't (another game build, another mod on that camera), or the game stays in third person for WAIT ms, the
-- drift camera is back as if the switch were off, and the player is told why, once.
-- the views: the menu's name, the settings that move each, and the plugin's number for it
HAND.VIEWS = {{"Driver's seat", "neck_seat_height", "neck_seat_forward", 0},
  {"Hood", "neck_hood_height", "neck_hood_forward", 1}, {"Bumper", "neck_bumper_height", "neck_bumper_forward", 2}}
-- Ready-made settings for the in-car view, from the calmest to the keenest (his word, Dec 23: "a slider system that
-- you can change between presets, and it has like a racing mode, a drifting mode, because ... you don't want the full
-- sensitivity of drifting in the in-view camera when you're racing ... as many categories as you think are needed to
-- cover all the ranges"). Each is every setting of the Following page and the head's four shares; the view and its
-- place are left alone. Standard is NeckFX's own values, the mod's defaults. The others are worked out from what
-- each setting does, not measured in the game: the racing ones take the slide look and the body's movement down
-- (sim racers halve the g-force movement so a braking zone doesn't nod the view), the drifting ones follow the slide
-- from its first moment and two to four times as fast as NeckFX, whose half second behind is what he saw as "the
-- camera is not going as fast as the actual drift is happening".
--
-- Inertia is the one that is meant to do for everything (his word, Dec 31: "I don't really want it to turn into the
-- bend. I just want it to be like an inertia based on how hard it's being swing, and not if there's just a road
-- coming up ... If we can dial this in and smoothen it, we'll probably can get rid of all the different options that
-- there were, like standard, rally, drift, and then it could just be just one good one"). It is the mod's default
-- and the first in the list; the head's movement in it is the plugin's own (neckfx.h, Settings::inertia), not
-- NeckFX's, and nothing in it looks at the road. The others stay until he has driven it and says it is the one.
HAND.PRESET_KEYS = {"neck_slide", "neck_slide_amount", "neck_slide_speed", "neck_slide_from", "neck_track",
  "neck_track_amount", "neck_track_speed", "neck_track_distance", "neck_steering", "neck_steer_speed", "neck_lean",
  "neck_tilt", "neck_push", "neck_bumps", "neck_inertia"}
HAND.PRESETS = {
  -- name,          slide: amount, speed, from;  track: amount, speed, metres;  steering, speed;  lean, tilt, push,
  -- bumps;  inertia
  {"Inertia",       true, 0.6, 1.5, 0.75, false, 0.7, 1, 20,     0, 1,      1, 1, 1, 1,           1},
  {"Steady",        false, 0.5, 1, 1,     false, 0.7, 1, 20,     0, 1,      0, 0, 0, 0,           0},
  {"Race",          true, 0.3, 1, 1.5,    true, 0.5, 1, 20,      0.7, 1,    0.5, 0.25, 0.5, 0.5,  0},
  {"Standard",      true, 0.5, 1, 1,      true, 0.7, 1, 20,      0.7, 1,    1, 1, 1, 1,           0},
  {"Rally",         true, 0.6, 1.5, 0.75, true, 0.6, 1.5, 15,    0.7, 1,    0.75, 0.5, 0.75, 1.5, 0},
  {"Drift",         true, 0.8, 2.5, 0.5,  false, 0.7, 1, 20,     1, 1.5,    1, 0.75, 1, 1,        0},
  {"Drift, sharp",  true, 1, 4, 0,        false, 0.7, 1, 20,     1.2, 2,    1, 1, 1, 1,           0},
}
HAND.PRESET_TIPS = {
  {"Preset: Inertia", "The head swings by inertia, and with a slide. It never follows the road"},
  {"Preset: Steady", "A fixed view: nothing turns or moves"},
  {"Preset: Race", "Calm: a little look into the bend, little movement"},
  {"Preset: Standard", "NeckFX's own values"},
  {"Preset: Rally", "Quicker, looks into slides and bends, more bumps"},
  {"Preset: Drift, sharp", "The fastest and furthest look into a slide"},
  {"Preset: Drift", "Follows the slide fast and far, and the wheels"},
  {"Reset presets", "Every preset back to its built-in values"},
  {"Sure? Press again", "Your own preset values will be lost"},
}
-- Each preset keeps what the player changed in it (his word, Dec 23, 1:06 AM: "maybe the user can save their own
-- preferred settings on the category they've selected, and then they can be like a restart all to default. At the
-- bottom just in case they fuck their saves ... I just made the rally a little better, for rallying, but you know
-- you should be able to save it"). One preset is the chosen one (sel); the settings in force are its values. A
-- setting of the Following or Head pages that is moved is kept as that preset's own (own[its name], only what
-- differs from the built-in), in the store under "presets"; going to another preset and back brings it back.
-- Before, a changed setting made the preset "Custom", and the next move of the slider lost it.
HAND.PRE = {own = {}, sel = 1, SURE = 3000}
HAND.PRESET_KEY = {}
for k, key in ipairs(HAND.PRESET_KEYS) do HAND.PRESET_KEY[key] = k end
function HAND.presetSame(a, b)
  if type(b) == "boolean" then return a == b end
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.004
end
-- A preset's value for its k-th setting: the player's own, else the built-in
function HAND.presetValue(i, k)
  local p = HAND.PRESETS[i]
  local own = HAND.PRE.own[p[1]]
  if own and own[HAND.PRESET_KEYS[k]] ~= nil then return own[HAND.PRESET_KEYS[k]] end
  return p[k + 1]
end
function HAND.presetSave()
  local own, any = {}, false
  for name, t in pairs(HAND.PRE.own) do own[name], any = t, true end
  -- (inertia: this store has seen the preset Inertia, see presetLoad)
  vh.store.set("presets", {sel = HAND.PRESETS[HAND.PRE.sel][1], own = any and own or nil, inertia = true})
end
-- The settings in force are the chosen preset's: what differs from its built-in values is the player's own.
-- Says whether that changed anything (then it is kept).
function HAND.presetOwn()
  local P = HAND.PRE
  local p = HAND.PRESETS[P.sel]
  local mine, any, was = {}, false, P.own[p[1]]
  local changed = false
  for k, key in ipairs(HAND.PRESET_KEYS) do
    if not HAND.presetSame(cfg[key], p[k + 1]) then mine[key], any = cfg[key], true end
    if (was and was[key]) ~= mine[key] then changed = true end
  end
  P.own[p[1]] = any and mine or nil
  if changed then HAND.presetSave() end
  return changed
end
-- At the start, and after Reset to config.lua: what is kept, read with care (a store written by hand or by an older
-- version), and the chosen preset. None chosen yet (the first run of this version): the built-in the settings are,
-- else the nearest one, which takes them as its own (his Rally of Dec 23, made while it still said "Custom").
function HAND.presetLoad()
  local P = HAND.PRE
  P.own, P.sel, P.sure = {}, nil, nil
  local t = vh.store.get("presets", nil)
  for i, p in ipairs(HAND.PRESETS) do
    if type(t) == "table" and t.sel == p[1] then P.sel = i end
    local o = type(t) == "table" and type(t.own) == "table" and t.own[p[1]]
    if type(o) == "table" then
      local mine = {}
      for k, key in ipairs(HAND.PRESET_KEYS) do
        local v, r = o[key], RANGES[key]
        if type(v) == "boolean" and type(p[k + 1]) == "boolean" then
          mine[key] = v
        elseif type(v) == "number" and v == v and type(p[k + 1]) == "number" then
          mine[key] = r and clamp(v, r[1], r[2]) or v
        end
      end
      if next(mine) then P.own[p[1]] = mine end
    end
  end
  if not P.sel then
    local least
    for i, p in ipairs(HAND.PRESETS) do
      local n = 0
      for k, key in ipairs(HAND.PRESET_KEYS) do
        if not HAND.presetSame(cfg[key], p[k + 1]) then n = n + 1 end
      end
      if not least or n < least then P.sel, least = i, n end
    end
  end
  -- Settings kept by a version from before there was Inertia (a store of presets without its mark, or older still,
  -- in-car settings in the menu's store and no presets): Inertia is picked, once (he asked for it in place of the
  -- one he had, Dec 31). The one he had and his own values in it are kept, a few moves along the Preset row; what
  -- was kept then knew no inertia, so that preset has none.
  local before = type(t) == "table" and t.inertia ~= true
  if t == nil then
    local menu = vh.store.get("menu", nil)
    before = type(menu) == "table" and menu.neck_inertia == nil and (menu.neck_slide_amount ~= nil or
             menu.neck_track ~= nil or menu.neck_slide ~= nil or menu.neck_lean ~= nil)
  end
  if before and HAND.PRESETS[P.sel][1] ~= "Inertia" then
    local was = HAND.PRESETS[P.sel]
    cfg.neck_inertia = was[HAND.PRESET_KEY.neck_inertia + 1]
    HAND.presetOwn()
    vh.log(TAG .. ": the in-car view's preset is Inertia now (it was " .. was[1] ..
           ", which is still on the Preset row)")
    return HAND.presetSet(1)
  end
  HAND.presetOwn()
end
function HAND.presetSet(i)
  if not HAND.PRESETS[i] then return end
  HAND.PRE.sel = i
  local t = {}
  for k, key in ipairs(HAND.PRESET_KEYS) do t[key] = HAND.presetValue(i, k) end
  SET.keepAll(t)
  HAND.presetSave()
end
-- Every preset back to its built-in values; the chosen one stays the chosen one
function HAND.presetReset()
  HAND.PRE.own, HAND.PRE.sure = {}, nil
  HAND.presetSet(HAND.PRE.sel)
end
HAND.presetLoad()
SET.watchers[#SET.watchers + 1] = function(key)
  if HAND.PRESET_KEY[key] then HAND.presetOwn() end
end
-- leftAt: the view was given back then, and the plugin hasn't said yet that the game is in third person again
HAND.IN = {WAIT = 4000, LEAVE = 1000}
HAND.NECK_TUNE = {"swing", "hold", "rest", "lean", "tilt", "brake", "power", "nod", "bob", "neck", "spring",
  "slow", "full"}
-- The car's own body numbers, said always, so that a ViceUnleashed.asi from before them goes by them too: next to
-- nothing forward, back, up and down (claus, Jan 2: "I don't really want a lot of vertical inertia. More of like
-- horizontal left and right. And not really forward and backwards from braking either"). The same as neckfx.h's.
-- A bike has what it had.
HAND.CAR_BODY = {brake = 0.004, power = 0.002, nod = 0.002, bob = 0.002}
HAND.BIKE_BODY = {brake = 0.025, power = 0.012, nod = 0.017, bob = 0.015}
-- A bike's and a boat's first person: the rider's own eyes, and a boat's bow (the plugin puts that one at "bow" metres
-- ahead of the boat's middle, "bowup" over the driver's eyes).
HAND.SEAT, HAND.BOW = {"First person", "", "", 0}, {"Bow", "", "", 3}
-- First person on a bike is the rider's view, and a calm one. His words, Dec 31, after riding a dirt bike in it: "the
-- in-bike camera needs to be way smoother. It is super aggressive and moves left to right a lot. Make it so it is very
-- smooth for the bike and not twitchy", and then: "take a look into first-person bike racing, into other first-person
-- racing games such as MotoGP, and take inspiration for that, because it needs to be a lot smoother."
-- His ride's log: the view had turned up to 22 degrees with the bike's slides and 8 by inertia, on top of whatever
-- the game's own first person does on a bike, which is the rider's head as his animation has it. A bike's tail steps
-- out and comes back with every flick, its nose is thrown round far faster than a car's and it leans over in no
-- time, so what reads as a head in a car is the whole picture going from side to side on a bike. So on a bike:
--  - the plugin builds the view from the bike itself, the way the racing games do it (rider; plugin/riderfx.h has
--    what they do and the rule): the horizon takes a share of the bike's lean, softly, and the bike leans under it
--    (level, calm); the view looks where the nose points, a nose that only wiggles smoothed over and one that
--    really turns followed closely (soft, firm), and when the tail steps out it is between where the nose points
--    and where the bike is going, so the world swings by half of what the nose does (drift, which isn't the car's
--    look into a slide: that one waits for a slide and then turns to it); a wheelie lifts it by a share, a hill by
--    all of it (pitch); the camera is at the rider's head, smoothed on the bike, and of his head's swing with the
--    steering a share is kept (still, hang), never further from where the game has his head than reach, metres.
--    His own look round and his aim stay his;
--  - the view doesn't look into a slide (slide: the share of the car's slide following that is kept), nor into a bend
--    or after the wheels;
--  - the head goes by inertia whatever the car's preset is, and by little of it: its heading is the rider's view's
--    (swing 0), its body movement is a share of the car's (body) through a neck that gives more slowly (neck,
--    spring).
-- (A ViceUnleashed.asi from before the rider's view doesn't know its words: the rest is there without.)
-- All of these are Claude's first numbers: bike_neck_tune in config.lua sets any of them while the game runs.
HAND.BIKE_NECK = {slide = 0, body = 0.5, swing = 0, hold = 0, rest = 0.6, neck = 0.12, spring = 0.14,
  rider = 1, level = 0.3, pitch = 0.3, calm = 0.2, soft = 0.16, firm = 0.035, drift = 0.5, still = 0.25, hang = 0.3,
  reach = 0.3}
-- (the rider's view's numbers, and the plugin's names for them)
HAND.BIKE_RIDER = {{"rider", "rider"}, {"level", "rlevel"}, {"pitch", "rpitch"}, {"calm", "rcalm"}, {"soft", "rsoft"},
  {"firm", "rfirm"}, {"drift", "rdrift"}, {"still", "rstill"}, {"hang", "rhang"}, {"reach", "rreach"}}
-- WORD: what the plugin is told of the in-car view, changed here to the bike's. TUNE: the car's own numbers
-- (neck_tune). Returns the head's numbers for a bike.
function HAND.bikeNeck(word, tune)
  local own = type(cfg.bike_neck_tune) == "table" and cfg.bike_neck_tune or {}
  local function n(key)
    local v = own[key]
    if type(v) ~= "number" or v ~= v then v = HAND.BIKE_NECK[key] end
    return v
  end
  local body = math.max(n("body"), 0)
  word.slide, word.track, word.steer = word.slide * math.min(math.max(n("slide"), 0), 1), 0, 0
  word.lean, word.tilt, word.push, word.bumps = word.lean * body, word.tilt * body, word.push * body, word.bumps * body
  word.inertia = 1
  for i = 1, #HAND.BIKE_RIDER do
    local key = HAND.BIKE_RIDER[i]
    word[key[2]] = n(key[1])
  end
  local t = {}
  for i = 1, #HAND.NECK_TUNE do
    local key = HAND.NECK_TUNE[i]
    t[key] = n(key) or tune[key] or HAND.BIKE_BODY[key]
  end
  return t
end
-- The view from inside that is wanted in what he is on, or nil: one of VIEWS, SEAT or BOW
function HAND.innerView()
  if S.class == "bike" then return cfg.bike_view == 3 and HAND.SEAT or nil end
  if S.class == "boat" then
    return cfg.boat_view == 3 and HAND.SEAT or cfg.boat_view == 4 and HAND.bowCan() and HAND.BOW or nil
  end
  return cfg.cam_inside and (HAND.VIEWS[cfg.neck_view] or HAND.VIEWS[1]) or nil
end
-- (an older ViceUnleashed.asi in the game's memory has no bow: it would show the bumper view, somewhere in the boat)
function HAND.bowCan() return C.pluginInfo ~= nil and C.pluginInfo.bow == true end
-- Is the drift camera (the boat camera, in a boat) the one picked in what he is on?
function HAND.driftOn()
  if S.class == "bike" then return cfg.bike_view == 2 end
  if S.class == "boat" then return cfg.boat_view == 2 end
  return cfg.drift_cam
end
function HAND.insideTick(now)
  local I = HAND.IN
  if not I.want then
    if I.since then
      I.since = nil
      vh.emit(C.EV .. "neck", {["in"] = 0, look = 0})
    end
    return
  end
  if not I.since then I.since, I.sentAt, I.goodAt, I.ok, I.first, I.why = now, nil, nil, nil, nil, nil end
  -- the head doesn't turn while the player aims (the game may call a weapon merely held at the wheel "aimed": with a
  -- pad, it is aimed only with L1 or R1 held, and L1 may be the clutch)
  local look = 1
  local pad = C.pad()
  if not pad or pad.rb == true or (pad.lb == true and not HAND.ours("lb")) then
    local player = try("PLAYER::GET_PLAYER_INDEX")
    if player and try("PLAYER::IS_PLAYER_FREE_AIMING", player) == true then look = 0 end
  end
  -- (said five times a second, and at once when something changed: the look, or the view picked, so that the next
  -- of the in-car views is there with the press of its button)
  local view = HAND.innerView()
  if not view then return end
  if look ~= I.look or view ~= I.view or not I.sentAt or now - I.sentAt >= 200 then
    I.look, I.view, I.sentAt = look, view, now
    local bow, bowUp = nil, nil
    if view == HAND.BOW then
      bow = (S.box and S.box.long - S.box.tail or HAND.BOAT.BOWLESS) - HAND.BOAT.BOW + cfg.boat_bow_forward
      bowUp = cfg.boat_bow_height
    end
    local word = {["in"] = 1, bow = bow, bowup = bowUp, look = look,
      slide = cfg.neck_slide and cfg.neck_slide_amount or 0,
      track = cfg.neck_track and cfg.neck_track_amount or 0, steer = cfg.neck_track and 0 or cfg.neck_steering,
      far = cfg.neck_track_distance, lean = cfg.neck_lean, tilt = cfg.neck_tilt, push = cfg.neck_push,
      bumps = cfg.neck_bumps, up = cfg[view[2]] or 0, fwd = cfg[view[3]] or 0, view = view[4],
      sspeed = cfg.neck_slide_speed, from = cfg.neck_slide_from, tspeed = cfg.neck_track_speed,
      stspeed = cfg.neck_steer_speed, inertia = cfg.neck_inertia, smooth = cfg.neck_smooth}
    -- (the head by inertia's own numbers, when config.lua has any: neck_tune, for dialling it in while the game runs)
    local tune = type(cfg.neck_tune) == "table" and cfg.neck_tune or {}
    if S.class == "bike" then tune = HAND.bikeNeck(word, tune) end
    for i = 1, #HAND.NECK_TUNE do
      local key = HAND.NECK_TUNE[i]
      local v = tune[key]
      if type(v) ~= "number" or v ~= v then v = S.class ~= "bike" and HAND.CAR_BODY[key] or nil end
      -- (slow and full are km/h in config.lua, m/s to the plugin)
      if v then word["q" .. key] = (key == "slow" or key == "full") and v / 3.6 or v end
    end
    vh.emit(C.EV .. "neck", word)
  end
  if I.ok and I.first then
    I.goodAt, I.told = now, nil
  elseif not I.told and now - (I.goodAt or I.since) >= I.WAIT then
    I.told = I.why or (I.ok and "the game stays in third person") or
      (not C.plugin and "ViceUnleashed.asi is missing") or
      (C.pluginInfo and C.pluginInfo.inside ~= true and "this ViceUnleashed.asi is older than the script: update it") or
      "ViceUnleashed.asi doesn't answer"
    vh.log(TAG .. ": the in-car view isn't there: " .. I.told)
    C.note(TAG .. ": no in-car view: " .. I.told)
  end
end
-- Is the view the in-car one now (or about to be), so that the drift camera keeps out of the way?
function HAND.inside(now)
  local I = HAND.IN
  if I.leftAt then
    if now >= I.leftAt and now - I.leftAt < I.LEAVE then return true end
    I.leftAt = nil
  end
  return I.want and I.since ~= nil and I.ok == true and (I.first or now - (I.goodAt or I.since) < I.WAIT)
end

-- ---- the player's own look, and his aim ----
-- claus (Jan 1, 2:17 AM): "when clutch is disabled, we can use L1 to pick a gun and use the drift camera, but still
-- have controls over our view and slowly aim ... rework the left and right, so it's not just a switch to the left and
-- right. You have to be able to rotate the whole camera around with the drift cam." And: "it just has to be the game's
-- built-in gun stuff. We have to accommodate for it."
-- So the right stick turns the drift camera all the way round, up and down (plugin/orbitfx.h has the rule; it runs on
-- every frame drawn). This side says what the stick does and what it is for:
--   0  not the player's now: R3 looks behind, and the view goes there
--   1  looking round
--   2  a weapon is out: slower, and seen over the roof, so that the middle of the picture isn't on his own car
--   3  he fires or aims it: the view stays put in the world for as long as he does
-- L1 is the game's own unless it is the clutch (or another of the mod's buttons): the weapon comes out, goes away and
-- is picked from the wheel as the game has it, with the drift camera up all the while. While he holds L1 to pick, the
-- stick is the wheel's (unless he fires).
HAND.ORBIT = {WHEEL_MS = 150, LOOK_MS = 200, word = {}, made = {},
  TUNE = {"yaw", "pitch", "curve", "gunyaw", "gunpitch", "guncurve", "boost", "boostin", "dead", "up", "down", "wait",
    "gunwait", "back", "lift", "level", "zoom"},
  BUILT = {yaw = 170, pitch = 95, gunyaw = 75, gunpitch = 45, boost = 65},
  -- (HAND.orbitSay, of the stick's way: at rest, and pushed for a look. On the way back from a look behind, and HOME_MS
  -- more, a look of his own is a push of OVER for PUSH_MS. No frame counts for more than PAUSE_MS of it)
  REST = 0.12, TAKE = 0.25, OVER = 0.5, PUSH_MS = 250, HOME_MS = 250, PAUSE_MS = 100, clicks = 0}
function HAND.orbitOn() return C.pluginInfo ~= nil and C.pluginInfo.orbit == true end
-- Is the weapon the player's to keep out with the drift camera up? (Not with L1 the clutch: he couldn't put it away.
-- Nor without a pad: the mouse doesn't turn this camera.)
function HAND.gunMay() return HAND.orbitOn() and not HAND.ours("lb") and C.pad() ~= nil end
-- The views from inside have it too (claus, Jan 1, 2:53 AM: "make this change to all the other cameras for every other
-- vehicle so the gun is available to use, because it's perfect"), with a plugin that can turn those (its "aim").
function HAND.inAim() return HAND.IN.want == true and C.pluginInfo ~= nil and C.pluginInfo.aim == true end
-- Is a weapon out, and is it being fired or aimed? Asked of the game five times a second.
function HAND.gunTick(me, now, pad)
  local O = HAND.ORBIT
  local inside = HAND.inAim()
  if not ((inside or HAND.driftOn() or HAND.dragCam()) and HAND.gunMay()) or S.phoneAside and not inside then
    if O.out then O.out, S.gunOut = nil, nil end
    O.at, O.lbAt, O.free = nil, nil, nil
    return
  end
  if not (pad and pad.lb == true) then O.lbAt = nil
  elseif not O.lbAt then O.lbAt = now end
  if O.at and now - O.at < O.LOOK_MS and O.car == S.car then return end
  O.at, O.car = now, S.car
  local out = C.weapon(me) ~= nil
  if out then
    local player = try("PLAYER::GET_PLAYER_INDEX")
    O.free = player ~= nil and try("PLAYER::IS_PLAYER_FREE_AIMING", player) == true
    O.fires = try("PED::IS_PED_SHOOTING", me) == true
  else
    O.free, O.fires = nil, nil
  end
  if out ~= (O.out == true) then
    O.out, S.gunOut = out or nil, out or nil
    if (O.said or 0) < 20 then
      O.said = (O.said or 0) + 1
      local what = inside and "the view from inside" or "the drift camera"
      vh.log(TAG .. (out and ": a weapon is out: " .. what .. " stays, and the right stick aims"
        or ": the weapon is away: " .. what .. " is as before"))
    end
  end
  -- (for the log, a few times: what the game itself says of its aim while he fires, and where its camera looks. The
  -- plugin's own word for where the drift camera looks is in O.yaw and O.up)
  if out and (O.fires or pad and pad.rb == true) and (O.told or 0) < 8 and now - (O.toldAt or -5000) >= 3000 then
    O.told, O.toldAt = (O.told or 0) + 1, now
    local rot = try("CAM::GET_GAMEPLAY_CAM_ROT", 2)
    vh.log(string.format("%s: firing with " .. (inside and "the view from inside" or "the drift camera") ..
      " up: shooting %s, free aim %s, drive-by %s, the game's " ..
      "aim camera %s; the game's camera looks %s, the drift camera %.1f up, %.1f round", TAG, tostring(O.fires),
      tostring(O.free), tostring(try("PED::IS_PED_DOING_DRIVEBY", me)), tostring(try("CAM::IS_AIM_CAM_ACTIVE")),
      type(rot) == "table" and string.format("%.1f up, %.1f round", rot.x or 0, rot.z or 0) or tostring(rot),
      math.deg(O.up or 0), wrap((O.yaw or 0) - math.pi / 2) * 180 / math.pi))
  end
end
-- What the plugin is told: the stick (right, up) and what it is for. BEHIND: R3 is held, and looks behind.
-- R3 is clicked with the thumb that has the stick, and the stick isn't still as it is let go of. Any push is a look of
-- his own to the plugin, and that keeps the view where it is, here behind him, for a second or two, and standing still
-- for good (claus, Jan 1, 2:41 PM: "once you're done holding R3, it should instantly come back"; and 3:33 PM, with the
-- stick his again as soon as it was at rest: "it's angled on a side and it's not self-centered, but it seems to happen
-- a lot less". His log: 3 looks behind in 14 stayed where they were. The stick was 0.06 to 0.09 over as R3 was let go
-- of, at rest, and went past 0.12 within the next fifth of a second). So until the view is ahead again the stick does
-- nothing, unless it is pushed well over and held there. The same after an R3 that changed the camera.
-- And at any time a look begins with a push that turns the view: a thumb that only lies on the stick tips it by 0.1 or
-- 0.15, which turns nothing, but it held the view in the world while the car turned away under it.
-- Nor does a shot on the way back hold the view where it has got to: it does once that is ahead again.
function HAND.orbitSay(pad, now, behind)
  local O = HAND.ORBIT
  local sx, sy = pad and tonumber(pad.rx) or 0, pad and tonumber(pad.ry) or 0
  local over = (sx * sx + sy * sy) ^ 0.5
  if behind or O.quickAt then
    O.clicked, O.last, O.tilt, O.most, O.tipped, O.pushed = true, now, over, 0, 0, 0
    O.back, O.quickAt = behind and 0 or now - O.quickAt, nil
    if behind then return 0, 0, 0 end
  end
  if O.clicked then
    -- (the game's pause, with a look behind under it: the view comes back only once that is over)
    local dt = math.min(now - O.last, O.PAUSE_MS)
    O.last, O.back = now, O.back + dt
    if over >= O.REST then O.most, O.tipped = math.max(O.most, over), O.tipped + dt end
    O.pushed = over >= O.OVER and O.pushed + dt or 0
    local pushed = O.pushed >= O.PUSH_MS
    if pushed or O.back >= HAND.behindS(true) * 1000 + O.HOME_MS then
      O.clicked = nil
      if O.most > 0 and O.clicks < 12 then
        O.clicks = O.clicks + 1
        vh.log(string.format("%s: R3 let go of with the stick %.2f over; in the %.2f s since it was tipped for " ..
          "%.2f s, %.2f at the most: %s", TAG, O.tilt, O.back / 1000, O.tipped / 1000, O.most,
          pushed and "pushed on purpose, the view is the player's from here" or "no look of the player's"))
      end
    else
      sx, sy, over = 0, 0, 0
    end
  end
  local mode = 1
  if O.out then mode = (pad and pad.rb == true or O.fires) and not O.clicked and 3 or 2 end
  O.looks = over >= (O.looks and O.REST or O.TAKE)
  if mode == 1 and not O.looks then sx, sy = 0, 0 end
  -- (an arrow held, or L1 held to pick a weapon: the stick is the game's. The view stays as he left it)
  local wheel = O.lbAt and now - O.lbAt >= O.WHEEL_MS and mode ~= 3
  if not pad or C.navLook or wheel then return 0, 0, mode end
  return sx, cfg.cam_look_invert and -sy or sy, mode
end
-- The numbers as the menu (Look speed, Aim speed) and config.lua (cam_orbit_tune) have them, into the word M
function HAND.orbitTune(m)
  local O = HAND.ORBIT.made[m]  -- (by the word they are in)
  if not O then
    O = {}
    HAND.ORBIT.made[m] = O
  end
  local own = type(cfg.cam_orbit_tune) == "table" and cfg.cam_orbit_tune or {}
  if O.look == cfg.cam_look_speed and O.aim == cfg.cam_aim_speed and O.own == cfg.cam_orbit_tune then return end
  O.look, O.aim, O.own = cfg.cam_look_speed, cfg.cam_aim_speed, cfg.cam_orbit_tune
  for i = 1, #HAND.ORBIT.TUNE do
    local k = HAND.ORBIT.TUNE[i]
    local v = own[k]
    if type(v) ~= "number" or v ~= v or math.abs(v) >= 1e6 then v = HAND.ORBIT.BUILT[k] end
    if v and (k == "yaw" or k == "pitch") then v = v * cfg.cam_look_speed
    elseif v and (k == "gunyaw" or k == "gunpitch" or k == "boost") then v = v * cfg.cam_aim_speed end
    m["o" .. k] = v
  end
end
-- The plugin is told of a weapon out in a view from inside, or behind an aircraft (AIR: flight.lua's, through
-- C.aimSay), on every frame while it is, and once as it is away: the view goes back by itself then.
function HAND.aimSay(mode, sx, sy, top, air, high)
  local O = HAND.ORBIT
  if not mode and not O.saying then return end
  O.saying = mode and true or nil
  local m = O.word
  m.orb, m.sx, m.sy, m.air = mode or 0, mode and sx or 0, mode and sy or 0, air and 1 or nil
  if mode then m.top, m.high = top, high end
  HAND.orbitTune(m)
  vh.emit(C.EV .. "aim", m)
end
C.aimSay = HAND.aimSay
function C.aimMay() return C.pluginInfo ~= nil and C.pluginInfo.aim == true end
function HAND.insideAim(me, now, pad)
  HAND.gunTick(me, now, pad)
  local mode, sx, sy
  if HAND.ORBIT.out then sx, sy, mode = HAND.orbitSay(pad, now, false) end
  HAND.aimSay(mode, sx, sy, HAND.camTop())
end

-- ---- the one camera ---------------------------------------------------------------------------------------------
-- The drift camera is one camera: the game's own third-person camera, which ViceUnleashed.asi places on every frame the
-- game draws (its hello says "rule"). His "Build it" (Dec 23, 12:15 AM) on the research's finding: every chase
-- camera looked at moves one camera every drawn frame and none blends, while this mod's two script cameras were
-- blended by the game, and each blend ended a few milliseconds off its frame: the twitch that was left in slow
-- driving.
-- And the plugin works the view out itself, with the rule above, number for number (the swing, the hold, the ease,
-- the spring): his word (Dec 23, 1:51 AM) after the in-car view, which the plugin works out on every drawn frame:
-- "it has to be like the current perfect chase cam by just using the neck effects physics for complete smoothness".
-- This side is run on fewer and less even frames than the game draws, so a view worked out here has to be carried
-- over the frames in between; worked out there, from the car's place on every frame, nothing has to be. This side
-- says on each of its frames ("viceunleashed:chase") the rule's numbers (the menu's, the Developer page's), the
-- distance, the height, the road's slope, the lens, a held look and how long the view takes to swing round to it,
-- and its own swing: the plugin's begins there (the first frame, after a break, after a respawn: "anew" counts
-- those). The plugin answers twice a second ("viceunleashed:chased").
-- It is the only drift camera. His word (Dec 23, 3:36 AM): "we have to make the frame by frame [chase] cam the main
-- chase cam. And then the other one, just honestly, just get rid of it from the mod and store it." Where the plugin
-- can't place it (ViceUnleashed.asi missing or an older one, another game build, another mod on that camera) the game's
-- own camera shows and the log says why. Nothing stands in for it; what may pass (no answer, no frame placed) is
-- tried on.
-- (A time in which this side wasn't run is no silence of the plugin's: the pause menu, the map, the game out of
-- front. It heard nothing then and said nothing. After a gap of HAND.ONE.GAP the answer is waited for anew; 400 ms
-- is where the plugin lets go of the camera for want of a word from here.)
HAND.ONE = {WAIT = 2000, GAP = 400,
  -- what of the word to the plugin stays as it is from frame to frame
  STAY = {"looks", "soft", "glide", "dist", "height", "aim", "fov", "swing", "lag", "ease", "far", "dead", "din",
    "still", "quiet", "turn", "dslide", "straight", "doff", "heave", "walls", "top", "half"}}
for _, k in ipairs(HAND.ORBIT.TUNE) do HAND.ONE.STAY[#HAND.ONE.STAY + 1] = "o" .. k end
function HAND.oneOk() return C.pluginInfo ~= nil and C.pluginInfo.rule == true end
-- Why the drift camera isn't placed: in a few words for the menu, and in full for the log. Nothing when it is
-- placed, or when nothing is known against it yet.
function HAND.oneWhy()
  local O = HAND.ONE
  if C.plugin == nil then return nil end  -- (ViceUnleashed.asi is still being asked for)
  if C.plugin == false then return "needs ViceUnleashed.asi", "ViceUnleashed.asi is missing" end
  if not HAND.oneOk() then
    return "restart the game", "the ViceUnleashed.asi in the game's memory is an older one: start the game again"
  end
  if O.dead then return "not on this game", O.dead end
  if O.cant then return "not placed, see the log", O.cant end
end
-- (a boat comes round slowly, and so does its camera)
function HAND.camLag() return S.class == "boat" and math.max(cfg.cam_lag * HAND.BOAT.LAG, 1) or cfg.cam_lag end
-- On a bike or a boat a weapon being aimed has the game's own camera, which goes with the aim. (In a car the weapon is
-- put away: HAND.gun.) With a pad it is aimed only with L1 or R1 held; asked ten times a second.
-- (Where the weapon is his to keep out with the drift camera up (HAND.gunMay) he aims with that one.)
function HAND.aiming(pad, now)
  if HAND.gunMay() then return false end
  if S.class == "car" or (pad and not (pad.lb or pad.rb)) then S.aimAt, S.aims = nil, nil return false end
  if not S.aimAt or now - S.aimAt >= 100 then
    S.aimAt = now
    local player = try("PLAYER::GET_PLAYER_INDEX")
    S.aims = player ~= nil and try("PLAYER::IS_PLAYER_FREE_AIMING", player) == true and C.weapon(C.me) ~= nil
  end
  return S.aims == true
end
-- SW: this side's swing (its yaw and turning speed); SNAP: a held look's angle, or nil. SX, SY, ORB: HAND.orbitSay.
function HAND.one(now, sw, snap, sx, sy, orb)
  local O = HAND.ONE
  if not HAND.oneOk() or O.dead then
    if S.one then camOff() end
    local _, why = HAND.oneWhy()
    if why and O.told ~= why then
      O.told = why
      vh.log(TAG .. ": no drift camera (" .. why .. "): the game's own camera shows")
    end
    return
  end
  if not S.one then
    S.one, O.since, O.heard, O.idle, O.why, O.cant, O.lost = true, now, nil, 0, nil, nil, nil
    if not O.said then
      O.said = true
      vh.log(TAG .. ": the drift camera is the game's own camera, placed by ViceUnleashed.asi on every frame drawn, " ..
        "its view worked out there on every frame too")
    end
  elseif now - (O.ran or now) > O.GAP then  -- (this side wasn't run: the plugin is waited for anew)
    O.since, O.heard, O.idle = now, nil, 0
  end
  O.ran = now
  local G = cfg.cam_follow_road and S.grade or nil
  if sw ~= O.sw then O.sw, O.anew = sw, (O.anew or 0) % 1000 + 1 end  -- (this side's swing begun anew)
  local m = O.word  -- (one table, filled anew on every frame)
  if not m then
    m, O.moves, O.sent = {on = 1, rule = 1}, {on = 1, part = 1}, {}
    O.word = m
  end
  m.yaw, m.rate, m.look, m.anew = wrap(sw.y + (snap or 0)), sw.v, snap or 0, O.anew
  m.looks = S.lookS or HAND.LOOK_S  -- (seconds the view takes to swing round to a look, or back from it)
  m.soft = S.lookSoft and 1 or 0  -- (the look behind, and back from there: it takes hold bit by bit)
  m.glide = S.glideUntil and now < S.glideUntil and HAND.DRAG_S or 0  -- (and the distance and the height likewise)
  m.dist, m.height = HAND.camBack(), camH()
  -- (a boat rides up and down the waves: the plugin keeps the camera's own height steady against that, over so many
  -- seconds. A plugin that doesn't know the word places the camera all the same, and it rides along)
  m.heave = S.class == "boat" and cfg.boat_cam_steady / 100 * HAND.BOAT.HEAVE or 0
  -- (the camera keeps out of the world, claus, Dec 30: "implement something so the camera doesn't clip with the
  -- objects around the world": the plugin's to do, with the game's own rays. Its arm begins over the vehicle's top)
  m.walls, m.top = cfg.cam_walls and 1 or 0, HAND.camTop()
  m.half = HAND.roofHalf()
  m.aim, m.fov = aimAt().z, cfg.cam_fov
  m.gx, m.gy, m.tvx, m.tvy = G and G.x or 0, G and G.y or 0, S.tvx or 0, S.tvy or 0
  -- the rule's numbers, as they are now (chasefx.h has the same ones as built)
  m.swing, m.lag, m.ease, m.far = cfg.cam_swing, HAND.camLag(), HAND.EASE_AIM, HAND.FAR
  m.dead, m.din, m.still, m.quiet = HAND.DEAD, HAND.DEAD_IN, HAND.DEAD_STILL, HAND.DEAD_QUIET
  if orb then
    m.sx, m.sy, m.orb = sx, sy, orb
    HAND.orbitTune(m)
  else
    m.sx, m.sy, m.orb = nil, nil, nil
  end
  m.turn, m.dslide, m.straight, m.doff = HAND.DEAD_TURN, HAND.DEAD_SLIDE, HAND.DEAD_STRAIGHT, HAND.DEAD_OFF
  -- Most of these are settings that stay as they are from frame to frame. The whole word goes out when one of them has
  -- changed, as the camera comes on, and twice a second; on the frames between only what moves (the plugin keeps the
  -- rest). A plugin that doesn't say it can do that ("brief") gets the whole word on every frame.
  local info = C.pluginInfo
  local whole = not (info and info.brief) or O.since == now or now - (O.wholeAt or -1e9) >= 500 or info ~= O.toldTo
  local was = O.sent
  for i = 1, #O.STAY do
    local k = O.STAY[i]
    if was[k] ~= m[k] then was[k], whole = m[k], true end
  end
  if whole then
    O.wholeAt, O.toldTo = now, info
    vh.emit(C.EV .. "chase", m)
  else
    local q = O.moves
    q.yaw, q.rate, q.look, q.anew, q.gx, q.gy, q.tvx, q.tvy = m.yaw, m.rate, m.look, m.anew, m.gx, m.gy, m.tvx, m.tvy
    q.sx, q.sy, q.orb = m.sx, m.sy, m.orb
    vh.emit(C.EV .. "chase", q)
  end
  -- Not placed? The plugin's own word that it can't (the game's code isn't the build it knows) ends it until a
  -- plugin says hello again. Else it is said once, with why, and tried on.
  if O.why then
    O.dead = O.why
    camOff()
    return
  end
  local why
  if now - O.since >= O.WAIT then
    if not O.heard or now - O.heard > 1500 then
      why = "ViceUnleashed.asi doesn't answer"
    elseif O.idle >= 4 then
      -- (no frame placed for two seconds. Another camera of the game's showing, a cutscene, is no fault: asked
      -- twice a second)
      if now - (O.askedAt or -1000) >= 500 then
        O.askedAt = now
        local ok, g = call("CAM::IS_GAMEPLAY_CAM_RENDERING")
        if ok and g == false then
          O.idle, O.lost = 0, nil
        else
          O.lost = string.format("the game's own camera wasn't reached: %s of its frames seen, %s too far off",
            tostring(O.calls or "?"), tostring(O.far or "?"))
        end
      end
      why = O.lost
    else
      O.lost = nil
    end
  end
  if why ~= O.cant then
    O.cant = why
    vh.log(TAG .. (why and ": the drift camera can't be placed (" .. why .. "): the game's own camera shows " ..
      "until it can" or ": the drift camera is placed again"))
  end
end

-- The drift camera on this side: whether it may show, the looks, this side's own swing, and the word to the plugin.
local function camTick(pos, fv, dt, pad, now)
  local drag = HAND.dragCam()
  if not ((HAND.driftOn() or drag) and S.camOk and pos and fv) then  -- (in race mode too: his word, Dec 23, 3:43 AM)
    if S.one then camOff() end
    return
  end
  -- The phone (its map, its camera) and the game's wheel (L1 held, unless L1 is the clutch: weapons, healing,
  -- outfits) want the game's own camera: stand aside while they're open, back once they close.
  local wheel = pad and pad.lb == true and not HAND.ours("lb") and not HAND.spawnHeld(pad)
                and not C.nav  -- (in the game's Quick Navigation L1 is no wheel: core.lua)
                and not HAND.orbitOn()  -- (the drift camera stays up for it, and lets go of the stick: HAND.orbitSay)
  if wheel then S.wheelSince = S.wheelSince or now else S.wheelSince = nil end
  local phone = C.phoneOpen()
  if phone or HAND.aiming(pad, now) or (S.wheelSince and now - S.wheelSince >= 150) then
    if S.one then
      camOff()
      if phone and not S.phoneSaid then
        S.phoneSaid = true
        vh.log(TAG .. ": the phone is open: the drift camera stands aside until it closes")
      end
    end
    S.phoneAside = true
    return
  elseif S.phoneAside then
    S.phoneAside, S.camWait = false, nil  -- straight back
  end
  HAND.fitAgain(now)
  local fl = math.sqrt(fv.x * fv.x + fv.y * fv.y)
  if fl < 0.1 then return end
  local fx, fy = fv.x / fl, fv.y / fl
  local nose = math.atan(fy, fx)
  if S.prevNose and dt > 0 then  -- how fast the nose turns
    local rate = clamp(wrap(nose - S.prevNose) / dt, -6, 6)
    S.noseRate = (S.noseRate or 0) + (rate - (S.noseRate or 0)) * math.min(1, dt * 10)
  end
  S.prevNose = nose
  -- The right stick turns the view (HAND.orbitSay, below). With a plugin that can't do that yet (the game not started
  -- again since the update): it looks straight left or right, as R3 looks behind: pushed past HAND.SIDE_IN it looks to
  -- that side, back under HAND.SIDE_OUT (so a stick held near the line doesn't flicker).
  local orbit = HAND.orbitOn()
  local sx = not orbit and pad and not C.navLook and pad.rx or 0  -- (an arrow held: the stick is the game's, core.lua)
  if math.abs(sx) >= HAND.SIDE_IN then
    S.side = sx > 0 and -1 or 1  -- (stick left shows the left side: his word, 1:12 AM, "left go left, right go right")
  elseif math.abs(sx) < HAND.SIDE_OUT then
    S.side = 0
  end
  if not S.one and not camAllowed(now) then return end
  -- the wheelie camera: eased over to from the drift camera and back; by itself it is there whole (the plugin eases
  -- the view from the game's own and back). The way over is the plugin's to work out, on every frame drawn: it is told
  -- where to and how long it takes ("glide"). A plugin that doesn't say it can gets it step by step from here.
  local dk = drag == "run" and 1 or 0
  if drag then S.glideUntil = now + 2 * HAND.DRAG_S * 1000 end
  if not S.one or not HAND.driftOn() then S.dragK = drag and 1 or 0
  elseif C.pluginInfo and C.pluginInfo.glides then S.dragK = dk
  else S.dragK = clamp((S.dragK or 0) + clamp(dk - (S.dragK or 0), -dt / HAND.DRAG_S, dt / HAND.DRAG_S), 0, 1) end
  -- where to look from (from a quick travel estimate: the spring smooths it)
  local tw, slide = swingTarget(nose, S.tvx, S.tvy)
  tw = HAND.dead(tw, 0, dt, math.abs(slide) < HAND.DEAD_SLIDE and math.abs(S.noseRate or 0) < HAND.DEAD_TURN)
  -- Reversing on purpose (from a stop, with the brake / reverse held, the car not spinning), the view swings round
  -- to look where the car goes, as a reversing camera would, and back once it drives forwards. Knocked backwards by
  -- a hit, or spinning, it doesn't. R3 held looks the other way.
  local tv = math.sqrt(S.tvx * S.tvx + S.tvy * S.tvy)
  local along = tv > 0.01 and (S.tvx * fx + S.tvy * fy) / tv or 0
  if tv < 1.0 then  -- a stop: under 1 m/s for a quarter of a second (a hit passes through 0 far quicker)
    S.stillSince = S.stillSince or now
    if now - S.stillSince >= 250 then S.stopped = now end
  else
    S.stillSince = nil
  end
  if S.autoBack then
    if (along > 0.3 and tv > 1) or not cfg.cam_reverse then S.autoBack, S.backSince = false, nil end
  elseif along < -0.7 and tv > 1.0 and tv < 11 and math.abs(S.noseRate or 0) < 1.0 and S.stopped and
         (S.backSince or now) - S.stopped < 2500 and
         ((pad and (pad.lt or 0) > 0.3) or try("PAD::IS_CONTROL_PRESSED", 0, INPUT_BRAKE) == true) then
    S.backSince = S.backSince or now
    if cfg.cam_reverse and now - S.backSince >= 300 then S.autoBack = true end
  else
    S.backSince = nil
  end
  -- (not the menu's R3, nor with an arrow held: core.lua; nor an R3 that shifts, nor one clicked together with L3:
  -- HAND.LOOK. The in-car view's isn't in PAD: HAND.quick)
  local r3 = pad ~= nil and pad.rs == true and not C.comboSince and not C.navLook and not HAND.LOOK.both and
             not HAND.ours("rs")
  local behind = r3 ~= (S.autoBack == true)
  -- Where a held look points, from where the view is: behind wins over a side. A look is no other camera and no
  -- cut: an angle added to where the one camera looks from, which the plugin swings round to on every frame drawn,
  -- and back from to where the view has got to meanwhile. To behind and back from there it swings at one pace,
  -- whatever turned it (HAND.BEHIND), to a side and back at another.
  local snap = behind and math.pi or (S.side or 0) ~= 0 and S.side * HAND.SIDE or nil
  -- (the wheelie camera's place to the side is such a look too, a slow one)
  local round = drag == "run" and cfg.drag_cam_angle ~= 0 and math.rad(cfg.drag_cam_angle) or nil
  local slow = not snap and (round or S.dragLook) ~= nil and (S.snap == nil or S.snap == S.dragLook)
  if not snap then snap, S.dragLook = round, round end
  if snap ~= S.snap or not S.lookS then
    S.lookSoft = behind or S.snap == math.pi
    S.lookS = S.lookSoft and HAND.behindS(not behind) or slow and HAND.DRAG_S or HAND.LOOK_S
    S.snap = snap
  end
  -- At drift speeds the aim is eased into the spring (a first-order lag of an eighth of a second), so a swing into,
  -- out of or across a slide starts and ends softly instead of jumping to its full turning speed: smoother to the
  -- eye, hardly later. Not at a crawl, where the aim is the nose itself: no lag is added there.
  local sw = S.swing
  if not S.one or not sw or not S.easedAim then
    S.easedAim = tw
  else
    S.easedAim = wrap(S.easedAim + wrap(tw - S.easedAim) * (1 - math.exp(-dt * HAND.EASE_AIM)))
  end
  local ease = clamp((tv - 4) / 8, 0, 1)
  ease = ease * ease * (3 - 2 * ease)
  tw = wrap(tw + wrap(S.easedAim - tw) * ease)
  if not S.one or not sw then
    sw = {y = tw, v = 0}
    S.swing = sw
  else
    sw.y, sw.v = spring(sw.y, sw.v, tw, HAND.camLag(), dt)
    local far = wrap(tw - sw.y)  -- (HAND.FAR: carried along from there)
    if math.abs(far) > HAND.FAR then sw.y = wrap(tw - (far > 0 and HAND.FAR or -HAND.FAR)) end
  end
  if orbit then HAND.one(now, sw, snap, HAND.orbitSay(pad, now, r3)) else HAND.one(now, sw, snap) end
end

-- ---- gears ---------------------------------------------------------------------------------------------------------

local function flash(kind, now)
  S.flash, S.flashAt, S.flashUntil = kind, now, now + (kind == "rev" and 700 or 250)
end

-- The top gear's limit on every car: 68.6 m/s, 247 km/h (the Elegy's own top speed, the car the feel was tuned on)
local GEAR_TOP = 68.6

-- The speed each gear tops out at (its rev limiter); the top gear has no limiter, so a faster car runs on past it.
local function gearTops(vmax, n)
  local t = {}
  for i = 1, n do t[i] = vmax * (i / n) ^ cfg.spacing end
  return t
end

-- The lowest gear with room above the speed: where the mod starts when it takes over a moving car.
local function bestGear(speed)
  for g = 1, S.n do if speed < S.tops[g] * 0.85 then return g end end
  return S.n
end

-- The mod's own gears over the car's own count N (the plugin's word: HAND.ownSaid).
function HAND.ownGears(n)
  if S.simN == n then return end
  S.simN = n
  S.tops = gearTops(S.vmax, n)
  -- (on the game's own gearbox the count shown is the game's already; the mod's gears wait behind it)
  if not HAND.NATIVE.live then S.n, S.gear, S.wantBest = n, clamp(S.gear, 1, n), true end
  local t = {}
  for i, top in ipairs(S.tops) do t[i] = string.format("%d", math.floor(top * 3.6 + 0.5)) end
  vh.log(string.format("%s: %s has %d gears of its own: top speeds %s km/h", TAG, S.name or "this car", n,
    table.concat(t, "/")))
end
-- The plugin's word about the car's gearbox (V, as it came), for the mod's own gears.
function HAND.ownSaid(v)
  local O, N = HAND.OWN, HAND.NATIVE
  if not (S.car and S.ready) then return end
  local n = v.ok == true and (N.count or 0) >= 2 and clamp(N.count, 2, 10) or nil
  if n then O.known[S.name or S.car] = n end  -- (kept whenever it is said: on the game's own gearbox too)
  local A = O.ask
  if not A or A.car ~= S.car then return end
  O.ask = nil
  if n then return HAND.ownGears(n) end
  -- no count for this car: the gears as set in the menu. A reason that isn't this car's (another game build,
  -- another mod on the game's gearbox) holds for every car: not asked again this run
  O.known[A.key] = false
  local why = tostring(v.why or "no gearbox found")
  if not why:find("this car", 1, true) then O.dead = true end
  vh.log(string.format("%s: %s's own gear count can't be read (%s): %d gears, as set in the menu", TAG,
    S.name or "this car", why, S.n))
end

local function setUp(car, me)
  local v = C.vehicle(car, me)
  local name = v.name
  S.name, S.kind = name, v.kind
  S.bike = C.isBike(v.kind)
  -- what its cameras are: a car's, a bike's (bicycles too), a boat's, or none of this mod's (aircraft: air.lua)
  S.class = v.kind == "car" and "car" or (S.bike or v.kind == "bicycle") and "bike" or C.isBoat(v) and "boat" or nil
  S.camOk = S.class ~= nil
  S.skip = v.skip or not (v.kind == "car" or S.bike) or (name and ELECTRIC[name]) == true
  S.on = S.bike and cfg.manual_bikes or (not S.bike and cfg.manual_cars)
  local own = name and type(cfg.gears_by_model) == "table" and cfg.gears_by_model[name]
  local n = type(own) == "number" and own == own and math.floor(own) or (S.bike and cfg.bike_gears or cfg.gears)
  -- the car's own gear count (car_gears; a count set for the model in config.lua comes first): what the plugin
  -- said of this model before, else it is asked now, and the gears are spread again when it answers
  HAND.OWN.ask = nil
  if cfg.car_gears and type(own) ~= "number" and not S.skip and C.plugin ~= false then
    local known = HAND.OWN.known[name or car]
    if known then
      n = known
    elseif known == nil and not HAND.OWN.dead then
      HAND.OWN.ask = {car = car, key = name or car}
    end
  end
  S.n = clamp(n, 1, 10)
  S.simN = S.n
  -- every car gets the same gears, whatever its own top speed, so they all feel alike
  S.vmax = GEAR_TOP * cfg.top_speed_scale
  S.tops = gearTops(S.vmax, S.n)
  S.gear, S.rpm, S.limiting, S.cutUntil, S.prevPos, S.limCap = 1, IDLE, false, 0, nil, nil
  S.prevSpeed, S.accS, S.vx, S.vy, S.slipCos, S.reversing, S.restAt = nil, 0, 0, 0, 1, false, nil
  S.grade = nil
  S.tvx, S.tvy, S.prevNose, S.noseRate, S.autoBack, S.backSince, S.stillSince, S.stopped =
    0, 0, nil, 0, false, nil, nil, nil
  S.easedAim = nil
  S.ride, S.rideDone, S.rideAt = rideKnown(name), false, nil
  S.boxSure = false
  HAND.fitMeasure(car)
  S.clutchIn, S.kickUntil = false, 0
  S.stallSince, S.launchSince, S.launchArmed, S.blipUntil = nil, nil, false, 0
  -- (the gears spread again from the menu, the engine off: it stays off, the key still to be turned)
  if not S.engineCut then S.stalled, S.keyOff, S.crankUntil = false, false, nil end
  S.launching, S.shock, S.hbSince, S.hbHeld, S.pushed, S.twisted = false, nil, nil, false, nil, false
  S.heading, S.turnAvg, S.turnJump, S.ebFrom, S.ebAsked, S.ebGot, S.ebMs = nil, 0, 0, nil, 0, 0, 0
  S.lfb, S.lfFrom, S.lfAsked, S.lfGot, S.lfMs, S.flungAt, S.spunAt = false, nil, 0, 0, 0, nil, nil
  S.wantUp, S.wantDown, S.wantBest = false, false, true  -- start in the gear that fits the speed
  S.ready = true
  -- the key: only for a car the player was seen getting into, never the one he sits in as the mod loads (a reload
  -- on a save would turn his engine off each time) or as its gears are spread again. The gearbox takes it from here.
  -- Nor for a car taken from its driver, whose engine runs (HAND.TAKE).
  local fresh = S.afoot == true and not S.skip and v.kind == "car" and v.sure
  local how = fresh and HAND.taken(car, me) or nil
  S.armKey = fresh and not how
  if how and cfg.ignition then
    HAND.keySay("this car was taken from its driver (%s): its engine stays on, with no key to turn", how)
  end
  S.afoot, S.taken = false, nil
  local t = {}
  for i, top in ipairs(S.tops) do t[i] = string.format("%d", math.floor(top * 3.6 + 0.5)) end
  vh.log(string.format("%s: %s, %s, %d gears, top speeds %s km/h", TAG, name or "unknown model",
    (S.skip and "left automatic" or v.kind) .. (v.how ~= "by name" and " (" .. v.how .. ")" or ""), S.n,
    table.concat(t, "/")))
end

-- ---- pushes --------------------------------------------------------------------------------------------------------
-- Engine braking, an unmatched downshift's jolt, left-foot braking and the handbrake assist each push the car a
-- little: a change of speed in the car's own axes (an impulse scaled by the car's mass, so every car gets the same).
-- The speed cap can't do this: in GTA VI it only stops a car speeding up. A push is at most PUSH_MOST in a frame, and
-- each is checked on the next frame: if the car's speed or its turning jumped far more than was asked, with nothing
-- hit, twice within a second (a push the game takes wrongly does it on every frame; once is a hitch, or a knock the
-- game didn't report), that kind of push stays off until the mod is loaded again. A native that fails is left alone
-- after three errors, like any other.
local PUSH_MOST = 0.2  -- m/s in one frame
local ARM = 1.4        -- metres ahead of and behind the car's middle that a turning push is made at

-- DV: metres per second along the car's nose (negative slows it).
local function push(car, dv)
  if S.noPush or dv == 0 then return end
  dv = clamp(dv, -PUSH_MOST, PUSH_MOST)
  -- (entity, 1 = an impulse, the push, component 0, in the car's axes, scaled by its mass, not to its children)
  try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", car, 1, {x = 0.0, y = dv, z = 0.0}, false, true, true, false)
  S.pushed = (S.pushed or 0) + dv
end

-- DX, DY: metres per second to the car's right and along its nose.
local function pushXY(car, dx, dy)
  local len = math.sqrt(dx * dx + dy * dy)
  if S.noPush or len == 0 then return end
  if len > PUSH_MOST then dx, dy, len = dx * PUSH_MOST / len, dy * PUSH_MOST / len, PUSH_MOST end
  try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", car, 1, {x = dx, y = dy, z = 0.0}, false, true, true, false)
  S.pushed = (S.pushed or 0) - len
end

-- Turns the car without moving it: the nose pushed one way and the tail the other. DV > 0 turns it left.
local function twist(car, dv)
  if S.noTwist or dv == 0 then return end
  dv = clamp(dv, -PUSH_MOST, PUSH_MOST)
  -- (entity, 1 = an impulse, the push, where, bone 0, push in the car's axes, where in the car's axes, scaled by
  -- its mass, no sound, scaled with slow motion)
  try("ENTITY::APPLY_FORCE_TO_ENTITY", car, 1, {x = -dv, y = 0.0, z = 0.0}, {x = 0.0, y = ARM, z = 0.0}, 0,
    true, true, true, false, true)
  try("ENTITY::APPLY_FORCE_TO_ENTITY", car, 1, {x = dv, y = 0.0, z = 0.0}, {x = 0.0, y = -ARM, z = 0.0}, 0,
    true, true, true, false, true)
  S.twisted = true
end

-- Last frame's pushes against what the car did since (S.prevSpeed is still last frame's), and what engine braking
-- and left-foot braking got for what they asked, for the log (rolling, air and the slide's drag are in what they got).
local STRIKE_MS = 1000  -- a second jump this soon after the first: the push is taken wrongly
local function pushCheck(car, speed, dt, now)
  local jump = S.pushed and S.prevSpeed and not S.noPush and math.abs(speed - S.prevSpeed) or 0
  local flung = jump > 3 + 15 * dt
  local spun = S.twisted and not S.noTwist and S.turnJump > 2.5
  if (flung or spun) and try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", car) ~= true then
    if flung and S.flungAt and now - S.flungAt <= STRIKE_MS then
      S.noPush = true
      vh.log(string.format("%s: twice in a second a push (%.2f m/s) was followed by a change of %.1f m/s in one " ..
        "frame with nothing hit: engine braking, the downshift jolt and left-foot braking are off until the mod " ..
        "is loaded again", TAG, S.pushed, jump))
    elseif flung then
      S.flungAt = now
    end
    if spun and S.spunAt and now - S.spunAt <= STRIKE_MS then
      S.noTwist = true
      vh.log(string.format("%s: twice in a second the handbrake assist's push was followed by a jump of %.1f " ..
        "rad/s in the car's turning with nothing hit: its push is off until the mod is loaded again", TAG,
        S.turnJump))
    elseif spun then
      S.spunAt = now
    end
  end
  S.pushed, S.twisted = nil, false
  if S.lfFrom then
    S.lfAsked, S.lfGot, S.lfMs = S.lfAsked + S.lfDv, S.lfGot + S.lfFrom - speed, S.lfMs + S.lfDt * 1000
    S.lfFrom = nil
    if S.lfMs >= 1500 then
      if S.lfSaid < 3 then
        S.lfSaid = S.lfSaid + 1
        vh.log(string.format("%s: left-foot braking asked for %.1f m/s2, the car slowed %.1f m/s2 (the slide's own " ..
          "drag included)", TAG, S.lfAsked / S.lfMs * 1000, S.lfGot / S.lfMs * 1000))
      end
      S.lfAsked, S.lfGot, S.lfMs = 0, 0, 0
    end
  end
  if S.ebFrom then
    S.ebAsked, S.ebGot, S.ebMs = S.ebAsked + S.ebDv, S.ebGot + S.ebFrom - speed, S.ebMs + S.ebDt * 1000
    S.ebFrom = nil
    if S.ebMs >= 3000 then
      if S.ebSaid < 3 then
        S.ebSaid = S.ebSaid + 1
        vh.log(string.format("%s: engine braking asked for %.1f m/s2, the car slowed %.1f m/s2 (rolling and air " ..
          "included)", TAG, S.ebAsked / S.ebMs * 1000, S.ebGot / S.ebMs * 1000))
      end
      S.ebAsked, S.ebGot, S.ebMs = 0, 0, 0
    end
  end
end

-- How hard gear G pulls at X, the share of that gear's range it's at (0 to 1).
local function pull(x, g)
  if not cfg.lug then return 1 end
  local xe = math.max(x, SLIP[g] or 0.08)
  return clamp(0.15 + (xe - 0.08) / 0.32 * 0.85, 0.15, 1)
end

-- Neutral (neutral), a gear under first for a standing car: a shift down in first. It is out of gear, as with the
-- clutch held in, and gearbox() takes it for that: the revs follow the throttle and nothing drives the car. A shift
-- up is first again, with the clutch's kick if the revs are up. S.gear stays 1 meanwhile; S.neutral says it.
-- Only with the car stopped, stopped for a moment, and not by a press on the heels of another. A shift down too many,
-- driving or braking to a stop, does what it did without Neutral: nothing (his word on the reverse gear, Dec 24:
-- not "if you just downshift from first and you're driving ... I don't want to break how things work").
-- Not without the plugin: only its speed cap keeps the car standing with the throttle in.
HAND.N = {
  IN = 0.5,        -- m/s: slower than this the car is stopped,
  STOOD_MS = 300,  -- and stopped this long (S.stood, kept by gearbox()), Neutral can be selected
  FRESH_MS = 400,  -- by a shift down this long after the one before it
  said = 0,
}
function HAND.neutralOn() return cfg.neutral == true and C.plugin == true end
function HAND.neutralCan(now, last)  -- LAST: when the shift down before this one was (nil: none yet)
  local N = HAND.N
  return HAND.neutralOn() and S.stood ~= nil and S.stood >= N.STOOD_MS and (last == nil or now - last >= N.FRESH_MS)
end
function HAND.neutralGo(now, into)
  local N, revs = HAND.N, S.rpm
  S.neutral, S.stood = into, nil
  if not into then S.gear, S.limCap = bestGear(S.speed), nil end  -- first; if it rolled off, the gear for its speed
  S.cutUntil, S.shiftSpeed = now, S.speed
  flash(into and "down" or "up", now)
  N.said = N.said + 1
  if N.said <= 20 then
    vh.log(into and TAG .. ": Neutral" or
      string.format("%s: out of Neutral, gear %d at %.0f km/h, the revs at %.0f %%", TAG, S.gear, S.speed * 3.6,
        revs * 100))
  end
end

-- QUICK: the clutch is in, so the shift needs no gap of its own.
local function shiftUp(now, quick)
  if S.neutral then return HAND.neutralGo(now, false) end
  if S.gear >= S.n then return flash("top", now) end
  S.gear = S.gear + 1
  S.cutUntil, S.shiftSpeed = quick and now or now + cfg.shift_time * 1000, S.speed
  flash("up", now)
end

local BLIP_MS = 140   -- a rev-matched downshift's blip of the throttle
local BLIP = 0.10     -- and how far past the new gear's revs the needle flicks
local SHOCK_MS = 250  -- an unmatched downshift's jolt lasts this long,
local SHOCK = 4.0     -- and slows the car this many m/s for a whole rev range that the engine had to gain

-- Rev-matched (rev_match), the throttle is blipped up to the new gear's revs: no gap in the drive and no jolt.
-- Unmatched, the shift has its gap and then the engine is dragged up to speed by the wheels: a short jolt, harder
-- the further the revs had to rise.
local function shiftDown(now, quick)
  local last = S.downAt
  S.downAt = now
  if S.gear <= 1 then
    if not S.neutral and HAND.neutralCan(now, last) then return HAND.neutralGo(now, true) end
    return flash("bottom", now)
  end
  local g = S.gear - 1
  if cfg.protect_downshift and not S.reversing and S.speed > S.tops[g] * 1.02 then return flash("rev", now) end
  S.gear = g
  local match = cfg.rev_match and not quick and not S.reversing and not S.stalled
  S.cutUntil, S.shiftSpeed = (quick or match) and now or now + cfg.shift_time * 1000, S.speed
  if match then
    S.blipUntil = now + BLIP_MS
    HAND.pulse(40, 110)
  elseif not quick and not S.reversing and not S.stalled and cfg.engine_braking > 0 then
    local gap = clamp(S.speed / S.tops[g], 0, 1) - S.rpm
    if gap > 0.05 then S.shock = {from = S.cutUntil, till = S.cutUntil + SHOCK_MS, dv = SHOCK * gap} end
  end
  flash("down", now)
end

-- Manual gears on or off, for what the player is on now (bikes have a switch of their own).
local function setOn(on)
  if on == S.on then return end
  S.on = on
  if on then S.wantBest = true else release(S.car) end
  C.note((S.bike and "Bikes: manual gears " or "Cars: manual gears ") .. (on and "ON" or "OFF (automatic)"))
end

-- ---- the panel -----------------------------------------------------------------------------------------------------
-- What doesn't change from frame to frame (the box, the bar's track and its segment gaps, the units) is recorded in two
-- layers once, and drawn each frame with one call each.
--
-- The rev bar has 24 segments: violet to pink, then amber from where a shift up is worth it, then red. The track
-- under them is tinted the same, faintly, so the amber and the red are in sight before the needle gets there. At the
-- shift point the whole bar blinks yellow, red and white (not in the top gear: there is nothing to shift to).

local P = {sig = nil, under = nil, over = nil, live = {}, next = {}}
local SEGS = 24
local AMBER, RED = 17 / SEGS, 21 / SEGS  -- on segment edges
local POP_MS = 160  -- after a shift the gear's number swells a little and settles

-- What the panel shows for the gear, and whether it is one of the forward gears (then their count stands by it):
-- a number, N in Neutral, R while the car backs up.
function HAND.gearSays()
  if S.neutral then return "N", false end
  if S.reversing then return "R", false end
  return tostring(S.gear), true
end

-- The panel's measures (read only): made once, and again only when the screen or the panel's settings change, so a
-- frame makes no table, no functions and no text for them.
local function panelGeometry()
  local sw, sh = 1920, 1080
  if HAS.screen then
    local w, h = C.screen()
    if w and h and h > 0 then sw, sh = w, h end
  end
  local g = P.geo
  if g and g.sw == sw and g.sh == sh and g.x0 == cfg.panel_x and g.y0 == cfg.panel_y and g.k == cfg.panel_scale and
     g.units == cfg.units then
    return g
  end
  local ar, k, x0, y0 = sw / sh, cfg.panel_scale, cfg.panel_x, cfg.panel_y
  g = {sw = sw, sh = sh, x0 = x0, y0 = y0, k = k, units = cfg.units}
  function g.X(px) return x0 + px / 1080 * k / ar end  -- panel pixels at 1080p to screen fractions
  function g.Y(px) return y0 + px / 1080 * k end
  function g.W(px) return px / 1080 * k / ar end
  function g.H(px) return px / 1080 * k end
  g.sig = string.format("%d %d %.3f %.3f %.3f %s", sw, sh, x0, y0, k, cfg.units)
  P.geo = g
  return g
end

-- The look (Dec 21): a Vice City sunset, so it can't be taken for Vice Bike's meter: plum glass, a low striped sun
-- between two palms, hot pink and orange. All of that art is in the cached layer and costs nothing from frame to frame;
-- the one thing added to a frame is the rim, which lights up pink with the revs (a step for each lit segment).
HAND.UI = {
  GLASS_A = 0x1C0B26E0, GLASS_B = 0x3A0F2E98, RIM_A = 0xFF4FA350, RIM_B = 0xFF9A3C40, PALM = 0x12061AE8,
  PINK = 0xFF4FA3FF, VIOLET = 0xB44BE1FF, AMBER = 0xFFB000FF, RED = 0xFF2E3BFF, WHITE = 0xFFF4F8FF,
  DIM = 0xFFD3E4B0, GOOD = 0x7DF5B0FF, GAP = 0x1A0A22FF, YELLOW = 0xFFD400FF, SUN = 0xFFD45AFF, BLUSH = 0xFFB3D4FF,
}

-- The lettering: heavy Impact with a black outline and a fade, like the GTA logos. A style is made once for each size
-- and colour and kept, and ViceHook makes each text into a picture once, so a frame only draws ready pictures (the
-- speed is drawn digit by digit for that: ten pictures do for every number). Without styles it is plain Impact.
HAND.UI.DIGITS = {[0] = "0", "1", "2", "3", "4", "5", "6", "7", "8", "9"}
function HAND.UI.text(g, text, x, y, size, color, align, bottom)
  local U = HAND.UI
  if HAS.styled then
    if U.sig ~= g.sig then U.sig, U.styles = g.sig, {} end
    local fade = bottom or color
    local by = U.styles[fade]
    if not by then by = {} U.styles[fade] = by end
    local key = (size * 4 + align) * 0x100000000 + color
    local st = by[key]
    if st == nil then
      st = vh.text_style({size = g.H(size), font = 1, color = color, gradient = fade, align = align,
                          outline = g.H(size > 30 and 2.5 or 1.5), outline_color = 0x12061AFF}) or false
      by[key] = st
    end
    if st then return vh.draw.text_styled(text, g.X(x), g.Y(y), 0, 0, st) end
  end
  vh.draw.text(text, g.X(x), g.Y(y), g.H(size), color, align, 1)
end

-- The dark glass both boxes stand on
function HAND.UI.glass(g, top, h, x, w)
  local U = HAND.UI
  x, w = x or 0, w or 300
  if HAS.gradient then
    vh.draw.gradient(g.X(x), g.Y(top), g.W(w), g.H(h), U.GLASS_A, U.GLASS_B, true, g.H(10))
    vh.draw.gradient(g.X(x), g.Y(top), g.W(w), g.H(h), U.RIM_A, U.RIM_B, true, g.H(10), g.H(1.5))
  else
    vh.draw.rect(g.X(x), g.Y(top), g.W(w), g.H(h), U.GLASS_A)
  end
end

-- A palm's shape against the sun: the trunk's foot at x, y, its crown h higher and lean to the side
function HAND.UI.palm(g, x, y, h, lean)
  local c, cx, cy = HAND.UI.PALM, x + lean, y - h
  vh.draw.poly({g.X(x - 1.6), g.Y(y), g.X(x + 1.6), g.Y(y), g.X(cx + 0.8), g.Y(cy), g.X(cx - 0.8), g.Y(cy)}, c)
  for _, f in ipairs({{-15, 3}, {-12, -6}, {-4, -10}, {6, -9}, {13, -4}, {14, 5}}) do
    local mx, my = cx + f[1] * 0.5, cy + f[2] * 0.5 - 3.5
    vh.draw.poly({g.X(cx), g.Y(cy - 1), g.X(mx), g.Y(my - 1), g.X(cx + f[1]), g.Y(cy + f[2]),
                  g.X(mx), g.Y(my + 1.6), g.X(cx), g.Y(cy + 1.4)}, c)
  end
end

local function drawUnder(g)
  local U = HAND.UI
  U.glass(g, 0, 104)
  -- the sun, half set behind a thin horizon (the status words have the row under it): strips from yellow down to
  -- pink, the gaps wider the lower they are
  local cx, cy, rad = 164, 74, 37
  local function half(y) return math.sqrt(math.max(0, rad * rad - (cy - y) ^ 2)) end
  for i = 0, 6 do
    local y = cy - rad + i * 5.3
    local y2, f = math.min(cy, y + 5.3 - 0.35 * i), i / 6
    local a, m, b, ym = math.max(3, half(y)), half(y + 1.6), half(y2), math.min(y2, y + 1.6)
    vh.draw.poly({g.X(cx - a), g.Y(y), g.X(cx + a), g.Y(y), g.X(cx + m), g.Y(ym), g.X(cx + b), g.Y(y2),
                  g.X(cx - b), g.Y(y2), g.X(cx - m), g.Y(ym)},
      0xFF000000 + math.floor(200 - 130 * f) * 0x10000 + math.floor(70 + 80 * f) * 0x100 + 0x90)
  end
  vh.draw.rect(g.X(112), g.Y(cy), g.W(104), g.H(1.2), 0xFF4FA3A0)
  U.palm(g, 130, cy, 30, -4)
  U.palm(g, 199, cy, 23, 4)
  vh.draw.rect(g.X(12), g.Y(12), g.W(276 * AMBER), g.H(14), 0xFF4FA330)
  vh.draw.rect(g.X(12 + 276 * AMBER), g.Y(12), g.W(276 * (RED - AMBER)), g.H(14), 0xFFB00050)
  vh.draw.rect(g.X(12 + 276 * RED), g.Y(12), g.W(276 * (1 - RED)), g.H(14), 0xFF2E3B68)
  vh.draw.text(cfg.units == "mph" and "MPH" or "KM/H", g.X(288), g.Y(77), g.H(15), U.DIM, 2, 1)
end

local function drawOver(g)  -- the gaps between the bar's segments, leaning forward
  local segW = (276 - (SEGS - 1) * 2) / SEGS
  for i = 1, SEGS - 1 do
    local x = 12 + i * (segW + 2) - 1
    vh.draw.line(g.X(x + 2), g.Y(12), g.X(x - 2), g.Y(26), g.H(2), HAND.UI.GAP)
  end
end

-- What moves on it, in the picture W says (HAND.UI.sunset): the bar, under the gaps between its segments,
local function drawBar(g, W)
  local U, lit = HAND.UI, W.lit
  local function span(a, b, c)
    if b > a then vh.draw.rect(g.X(12 + 276 * a), g.Y(12), g.W(276 * (b - a)), g.H(14), c) end
  end
  if W.blink then
    -- shift lights: the whole bar, yellow at the ends, red inside them, white in the middle (on segment edges)
    span(0, 5 / SEGS, U.YELLOW) span(5 / SEGS, 9 / SEGS, U.RED)
    span(9 / SEGS, 15 / SEGS, U.WHITE)
    span(15 / SEGS, 19 / SEGS, U.RED) span(19 / SEGS, 1, U.YELLOW)
  else
    if HAS.gradient and lit > 0 then
      vh.draw.gradient(g.X(12), g.Y(12), g.W(276 * math.min(lit, AMBER)), g.H(14), U.VIOLET, U.PINK, true)
    else
      span(0, math.min(lit, AMBER), U.PINK)
    end
    span(AMBER, math.min(lit, RED), U.AMBER)
    span(RED, lit, U.RED)
  end
end
-- and over them the rim, the gear, the word and the speed
local function drawLive(g, W)
  local U, lit = HAND.UI, W.lit
  if HAS.gradient and lit > 0.25 then
    local a = math.floor(230 * lit * lit)
    vh.draw.gradient(g.X(0), g.Y(0), g.W(300), g.H(104), 0xFF4FA300 + a, 0xFF9A3C00 + a, true, g.H(10), g.H(2))
  end
  -- the number swells about its middle (it is 0.54 of its height wide, a digit of this font)
  local grow = W.size - 60
  U.text(g, W.gear, 16 - grow * 0.27 * #W.gear, 27 - grow * 0.6, W.size, W.gc, 0, W.fade or nil)
  if W.count then
    vh.draw.text("/" .. W.count, g.X(W.ten and 98 or 58), g.Y(72), g.H(18), U.DIM, 0, 1)
  end
  -- the status word: centred under the sun, between the gear count and the unit (clear of both with ten gears too)
  if W.word then U.text(g, W.word, W.wide and 178 or 164, 78, 15, W.wc, 1) end
  local v, x = W.v, 277
  repeat
    U.text(g, U.DIGITS[v % 10], x, 28, 40, U.WHITE, 1, U.BLUSH)
    v, x = math.floor(v / 10), x - 22
  until v <= 0
end
local LIVE = {"lit", "v", "gear", "size", "gc", "fade", "word", "wc", "count", "ten", "wide"}

function HAND.UI.sunset(now, g)
  local U = HAND.UI
  if HAS.layers then
    if g.sig ~= P.sig or P.style ~= 1 then
      P.under = vh.layer_begin(P.under) drawUnder(g) vh.layer_end()
      P.over = vh.layer_begin(P.over) drawOver(g) vh.layer_end()
      P.sig, P.style = g.sig, 1
    end
    vh.draw.layer(P.under, 0, 0)
  else
    drawUnder(g)
  end
  -- What moves is put together first. The bar is a call or two and drawn on every frame; the rest only when it isn't
  -- the picture of the frame before: that one is kept in a layer, and most frames show it again with one call. (Only
  -- plain drawing goes into a layer, never another layer: what ViceHook makes of that isn't known.)
  local W, N = P.live, P.next
  local r = clamp(S.rpm, 0, 1)
  N.lit = math.floor(r * SEGS + 0.5) / SEGS
  N.blink = r >= 0.96 and (S.gear < S.n or S.limiting) and not S.reversing and (now // 70) % 2 == 0
  local gc, fade, size = U.SUN, U.PINK, 60
  if now < S.flashUntil then
    fade = false
    gc = S.flash == "up" and U.GOOD or (S.flash == "down" and U.AMBER or U.RED)
    local since = now - (S.flashAt or now)
    if (S.flash == "up" or S.flash == "down") and since < POP_MS then
      size = since < POP_MS * 0.3 and 68 or (since < POP_MS * 0.6 and 64 or 62)  -- (whole sizes: each is a style)
    end
  end
  N.gc, N.fade, N.size = gc, fade, size
  local gear, counts = HAND.gearSays()
  N.gear, N.count, N.ten = gear, counts and S.n or false, S.gear >= 10
  N.wide = S.gear >= 10 and not S.reversing
  local word, wc = false, false
  if now < S.flashUntil and S.flash == "rev" then word, wc = "REV LIMIT", U.RED
  elseif S.stalled or S.kicking then word, wc = HAND.offWord(), U.RED
  elseif S.launching then word, wc = "LAUNCH", U.GOOD
  elseif S.lfb then word, wc = "LEFT FOOT", U.AMBER
  elseif S.limiting then word, wc = "LIMITER", U.RED
  elseif S.clutchIn and not S.neutral then word, wc = "CLUTCH", U.WHITE end
  N.word, N.wc = word, wc
  local v = toUnits(S.speed) + 0.5
  N.v = (v >= 0 and v < 10000) and math.floor(v) or (v >= 10000 and 9999 or 0)  -- (a NaN or below 0 is 0)
  drawBar(g, N)
  if not HAS.layers then drawOver(g) return drawLive(g, N) end
  vh.draw.layer(P.over, 0, 0)
  local same = P.liveSig == g.sig
  if same then
    for i = 1, #LIVE do
      local k = LIVE[i]
      if W[k] ~= N[k] then same = false break end
    end
  end
  if not same then
    P.live, P.next, P.liveSig = N, W, g.sig
    local layer = vh.layer_begin(P.shown)
    if not layer then P.liveSig = nil return drawLive(g, N) end
    P.shown = layer
    drawLive(g, N)
    vh.layer_end()
  end
  vh.draw.layer(P.shown, 0, 0)
end

-- ---- the other gear indicators (his pick, Dec 21 7:27 PM: all six of the previews, chosen in the menu) ------------
-- Each is drawn in the panel's own units (pixels at 1080p from hud_x, hud_y), its bottom right corner where the
-- panel's is (300, 104), so hud_x / hud_y / hud_scale place them all alike. What doesn't move is recorded once into a
-- layer (style.under, style.over); what does is a layer too where it can be: the lit part of a rev scale is recorded
-- once for each number of lit segments (HAND.UI.litLayer), so a frame draws a few ready layers and the numbers.
HAND.UI.STYLES = {"Sunset", "Analog", "Rev arc", "Minimal", "Retro LCD", "Rally bar"}
HAND.UI.LIT = {}  -- [k] = layer of k lit segments; litDone[k]: recorded for the style and measures showing now

-- a ring's piece from angle a0 to a1 (degrees, clockwise from the right, as on screen), radii r0 to r1
function HAND.UI.ring(g, cx, cy, r0, r1, a0, a1, color, steps)
  steps = steps or math.max(1, math.ceil(math.abs(a1 - a0) / 6))
  for i = 0, steps - 1 do
    local p, q = math.rad(a0 + (a1 - a0) * i / steps), math.rad(a0 + (a1 - a0) * (i + 1) / steps)
    vh.draw.poly({g.X(cx + r1 * math.cos(p)), g.Y(cy + r1 * math.sin(p)), g.X(cx + r1 * math.cos(q)),
      g.Y(cy + r1 * math.sin(q)), g.X(cx + r0 * math.cos(q)), g.Y(cy + r0 * math.sin(q)),
      g.X(cx + r0 * math.cos(p)), g.Y(cy + r0 * math.sin(p))}, color)
  end
end
function HAND.UI.disc(g, cx, cy, r, color, a0, a1)
  a0, a1 = a0 or 0, a1 or 360
  local pts, n = {}, math.max(8, math.ceil(math.abs(a1 - a0) / 8))
  if a1 - a0 < 360 then pts[1], pts[2] = g.X(cx), g.Y(cy) end
  for i = 0, n do
    local a = math.rad(a0 + (a1 - a0) * i / n)
    pts[#pts + 1], pts[#pts + 2] = g.X(cx + r * math.cos(a)), g.Y(cy + r * math.sin(a))
  end
  vh.draw.poly(pts, color)
end
-- a colour between two (0xRRGGBBAA), f from 0 to 1
function HAND.UI.mix(a, b, f)
  local c = 0
  for sh = 24, 0, -8 do
    local x, y = (a >> sh) & 0xFF, (b >> sh) & 0xFF
    c = c | (math.floor(x + (y - x) * f + 0.5) << sh)
  end
  return c
end
-- a rev scale's segment colour: violet to pink, then amber, then red (the panel's AMBER and RED points)
function HAND.UI.segColor(i, n)
  local U, f = HAND.UI, (i - 0.5) / n
  if f >= RED then return U.RED elseif f >= AMBER then return U.AMBER end
  return U.mix(U.VIOLET, U.PINK, f / AMBER)
end
-- the speed, digit by digit (ten ready pictures do for every number), centred on x
function HAND.UI.number(g, v, x, y, size, color, fade)
  local U = HAND.UI
  v = (v >= 0 and v < 10000) and math.floor(v + 0.5) or (v >= 10000 and 9999 or 0)
  local n, step = v >= 1000 and 4 or v >= 100 and 3 or v >= 10 and 2 or 1, size * 0.55
  local dx = x + (n - 1) * step / 2
  repeat
    U.text(g, U.DIGITS[v % 10], dx, y, size, color, 1, fade)
    v, dx = v // 10, dx - step
  until v <= 0
end
-- what every style shows, worked out once a frame (into the one table, used again each frame)
HAND.UI.C = {}
function HAND.UI.common(now)
  local U, c = HAND.UI, HAND.UI.C
  c.gear, c.counts = HAND.gearSays()
  c.r, c.gc, c.fade, c.pop = clamp(S.rpm, 0, 1), U.SUN, U.PINK, 0
  c.word, c.wc = nil, nil
  c.blink = c.r >= 0.96 and (S.gear < S.n or S.limiting) and not S.reversing and (now // 70) % 2 == 0
  if now < S.flashUntil then
    c.fade = nil
    c.gc = S.flash == "up" and U.GOOD or (S.flash == "down" and U.AMBER or U.RED)
    local since = now - (S.flashAt or now)
    if (S.flash == "up" or S.flash == "down") and since < POP_MS then
      c.pop = since < POP_MS * 0.3 and 3 or (since < POP_MS * 0.6 and 2 or 1)
    end
  end
  if now < S.flashUntil and S.flash == "rev" then c.word, c.wc = "REV LIMIT", U.RED
  elseif S.stalled or S.kicking then c.word, c.wc = HAND.offWord(), U.RED
  elseif S.launching then c.word, c.wc = "LAUNCH", U.GOOD
  elseif S.lfb then c.word, c.wc = "LEFT FOOT", U.AMBER
  elseif S.limiting then c.word, c.wc = "LIMITER", U.RED
  elseif S.clutchIn and not S.neutral then c.word, c.wc = "CLUTCH", U.WHITE end
  c.speed = toUnits(S.speed)
  c.two = S.gear >= 10 and not S.reversing  -- the gear has two digits: each indicator makes room for it
  return c
end
-- the gear, centred on x, its size swelling by c.pop steps after a shift (whole sizes: each is a style)
function HAND.UI.gearAt(g, c, x, y, size)
  local big = size + c.pop * math.max(2, size // 15)
  HAND.UI.text(g, c.gear, x, y - (big - size) * 0.6, big, c.gc, 1, c.fade)
end
-- the layer of k lit segments of the style: recorded the first time it's needed, then only drawn. A layer made for
-- that count before (another style, other measures) is recorded over, so none is thrown away and none piles up
function HAND.UI.litLayer(g, style, k)
  local U = HAND.UI
  if k == 0 then return end
  if not HAS.layers then return style.lit(g, k) end
  if U.litSig ~= g.sig or U.litStyle ~= style then U.litDone, U.litSig, U.litStyle = {}, g.sig, style end
  local l = U.LIT[k]
  if not U.litDone[k] then
    l = vh.layer_begin(l)
    if not l then return style.lit(g, k) end
    style.lit(g, k)
    vh.layer_end()
    U.LIT[k], U.litDone[k] = l, true
  end
  vh.draw.layer(l, 0, 0)
end

-- Where the status word goes (his word, Dec 22, 1:40 AM: "the left foot and the clutch things is 2. It's off now",
-- "rework all of them"): each indicator has a place kept for it alone, where nothing else is drawn and nothing that
-- moves passes: not the needle, not the gear at its biggest (ten gears, swollen after a shift), not the speed at four
-- digits. tests/test_indicators.lua walks every word through every indicator and measures it against the rest.

-- 2: an analog speedometer: a dial to 280 km/h (180 mph), a needle, the redline, the gear in a window under the hub
-- and the speed under that, in the quarter the needle never crosses. The status word hangs under the dial on a tag
-- of its own (on the face the needle went through it, and it stood against the 80, the 120 and the 160).
HAND.UI.ANALOG = {cx = 204, cy = -12, r = 84, top = -108, n = 28}
function HAND.UI.ANALOG.max() return cfg.units == "mph" and 180 or 280 end
function HAND.UI.ANALOG.under(g)
  local U, A = HAND.UI, HAND.UI.ANALOG
  local cx, cy, r, top = A.cx, A.cy, A.r, A.max()
  U.disc(g, cx, cy, r + 12, 0x4A2A50F0)
  U.disc(g, cx, cy, r + 7, 0x1C0B26F4)
  U.ring(g, cx, cy, r + 6, r + 7.5, 0, 360, U.PINK)
  U.ring(g, cx, cy, r - 7, r - 1, 135 + 270 * (top * 6 / 7) / top, 405, 0xFF2E3BC8)
  for k = 0, top, 5 do
    local a = math.rad(135 + 270 * k / top)
    local long = k % 20 == 0
    local L = long and 13 or (k % 10 == 0 and 8 or 4)
    vh.draw.line(g.X(cx + (r - L) * math.cos(a)), g.Y(cy + (r - L) * math.sin(a)), g.X(cx + r * math.cos(a)),
      g.Y(cy + r * math.sin(a)), g.H(long and 2.4 or 1.2), k >= top * 6 / 7 and U.RED or U.WHITE)
    if k % (top >= 200 and 40 or 20) == 0 then
      vh.draw.text(tostring(k), g.X(cx + (r - 26) * math.cos(a)), g.Y(cy + (r - 26) * math.sin(a) - 7), g.H(13),
        k >= top * 6 / 7 and U.RED or U.DIM, 1, 1)
    end
  end
  vh.draw.rect(g.X(cx - 24), g.Y(cy + 20), g.W(48), g.H(44), 0x0A0410F0)
  vh.draw.rect(g.X(cx - 24), g.Y(cy + 20), g.W(48), g.H(1.2), U.PINK)
  vh.draw.text(cfg.units == "mph" and "MPH" or "KM/H", g.X(cx + 8), g.Y(cy + 69), g.H(12), U.DIM, 0, 1)
end
function HAND.UI.ANALOG.lit(g, k)  -- the arc round the dial, lit up to the speed
  local U, A = HAND.UI, HAND.UI.ANALOG
  for i = 1, k do
    U.ring(g, A.cx, A.cy, A.r + 1.5, A.r + 4.5, 135 + 270 * (i - 1) / A.n, 135 + 270 * i / A.n - 0.6,
      U.segColor(i, A.n), 1)
  end
end
function HAND.UI.ANALOG.live(g, c)
  local U, A = HAND.UI, HAND.UI.ANALOG
  local f = clamp(c.speed / A.max(), 0, 1)
  U.litLayer(g, A, math.floor(f * A.n + 0.5))
  local a = math.rad(135 + 270 * f)
  local ca, sa = math.cos(a), math.sin(a)
  local cx, cy, r = A.cx, A.cy, A.r - 6
  vh.draw.poly({g.X(cx + r * ca), g.Y(cy + r * sa), g.X(cx - 4 * sa), g.Y(cy + 4 * ca), g.X(cx - 16 * ca),
    g.Y(cy - 16 * sa), g.X(cx + 4 * sa), g.Y(cy - 4 * ca)}, c.blink and U.WHITE or U.PINK)
  if HAS.gradient then
    vh.draw.gradient(g.X(cx - 8), g.Y(cy - 8), g.W(16), g.H(16), 0x4A2A50FF, 0x4A2A50FF, false, g.H(8))
  else
    U.disc(g, cx, cy, 8, 0x4A2A50FF)
  end
  U.gearAt(g, c, cx, cy + 22, c.two and 34 or 38)
  U.number(g, c.speed, cx - 14, cy + 67, 15, U.WHITE)
  if c.word then
    if HAS.gradient then
      vh.draw.gradient(g.X(cx - 50), g.Y(84), g.W(100), g.H(20), 0x1C0B26F4, 0x1C0B26F4, true, g.H(10))
    else
      vh.draw.rect(g.X(cx - 50), g.Y(84), g.W(100), g.H(20), 0x1C0B26F4)
    end
    U.text(g, c.word, cx, 86, 14, c.wc, 1)
  end
end

-- 3: a rev arc, as racing games have: the gear big in the middle, the speed under it, and a foot under the arc
-- that is the status word's (the word stood on the speed, half off the indicator's bottom)
HAND.UI.ARC = {cx = 198, cy = 80, r = 84, w = 14, top = -23, n = 28}
function HAND.UI.ARC.under(g)
  local U, A = HAND.UI, HAND.UI.ARC
  U.disc(g, A.cx, A.cy, A.r + 18, U.GLASS_A, 180, 360)
  vh.draw.rect(g.X(A.cx - A.r - 18), g.Y(A.cy), g.W(2 * A.r + 36), g.H(24), U.GLASS_A)
  U.ring(g, A.cx, A.cy, A.r + 17, A.r + 18.5, 180, 360, U.PINK)
  vh.draw.rect(g.X(A.cx - A.r - 18), g.Y(A.cy), g.W(2 * A.r + 36), g.H(1.2), 0xFF4FA360)
  for i = 1, A.n do
    U.ring(g, A.cx, A.cy, A.r - A.w, A.r, 182 + 176 * (i - 1) / A.n, 182 + 176 * i / A.n - 1.6,
      (U.segColor(i, A.n) & 0xFFFFFF00) | 0x2C, 1)
  end
  -- the scale's numbers, outside the arc, between it and the rim. (They were inside it, and the gear stood on the
  -- 4 at the top and against the 3 and the 5: his word, Dec 22, 12:09 AM, "the shift number is over the 4,000 RPM")
  for k = 0, 8 do
    local a = math.rad(182 + 176 * k / 8)
    local rr = A.r + 8.5
    vh.draw.text(tostring(k), g.X(A.cx + rr * math.cos(a)), g.Y(A.cy + rr * math.sin(a) - 6.5), g.H(11),
      k >= 7 and U.RED or U.DIM, 1, 1)
  end
  vh.draw.text(cfg.units == "mph" and "MPH" or "KM/H", g.X(A.cx + 8), g.Y(A.cy - 17), g.H(12), U.DIM, 0, 1)
end
function HAND.UI.ARC.lit(g, k)
  local U, A = HAND.UI, HAND.UI.ARC
  for i = 1, math.abs(k) do
    local col = k < 0 and ((i <= 5 or i > A.n - 5) and U.YELLOW or (i <= 10 or i > A.n - 10) and U.RED or U.WHITE)
      or U.segColor(i, A.n)
    U.ring(g, A.cx, A.cy, A.r - A.w, A.r, 182 + 176 * (i - 1) / A.n, 182 + 176 * i / A.n - 1.6, col, 1)
  end
end
function HAND.UI.ARC.live(g, c)
  local U, A = HAND.UI, HAND.UI.ARC
  U.litLayer(g, A, c.blink and -A.n or math.floor(c.r * A.n + 0.5))  -- (-n: the shift lights)
  U.gearAt(g, c, A.cx, A.cy - (c.two and 66 or 70), c.two and 44 or 48)
  U.number(g, c.speed, A.cx - 16, A.cy - 20, 19, U.WHITE)
  if c.word then U.text(g, c.word, A.cx, A.cy + 4, 15, c.wc, 1) end
end

-- 4: minimal: the gear big, a thin rev line under it, the speed, and a row under the speed for the status word
-- (it stood on the gear's lower corner)
HAND.UI.MINIMAL = {top = -54}
function HAND.UI.MINIMAL.under(g)
  local U = HAND.UI
  vh.draw.rect(g.X(176), g.Y(55), g.W(124), g.H(6), 0xFFFFFF2E)
  vh.draw.rect(g.X(176 + 124 * RED), g.Y(52), g.W(2), g.H(12), U.RED)
  vh.draw.text(cfg.units == "mph" and "MPH" or "KM/H", g.X(300), g.Y(70), g.H(13), U.DIM, 2, 1)
end
function HAND.UI.MINIMAL.live(g, c)
  local U = HAND.UI
  local w = 124 * c.r
  if w > 0 then
    if c.blink then vh.draw.rect(g.X(176), g.Y(55), g.W(124), g.H(6), U.WHITE)
    elseif HAS.gradient then vh.draw.gradient(g.X(176), g.Y(55), g.W(w), g.H(6), U.VIOLET,
      c.r >= RED and U.RED or U.PINK, true)
    else vh.draw.rect(g.X(176), g.Y(55), g.W(w), g.H(6), U.PINK) end
  end
  if c.two then  -- two digits: smaller and further left, the count of gears at the right edge
    U.gearAt(g, c, 210, -34, 78)
    vh.draw.text("/" .. S.n, g.X(300), g.Y(-14), g.H(18), U.DIM, 2, 1)
  else
    U.gearAt(g, c, 232, -52, 96)
    if c.counts then vh.draw.text("/" .. S.n, g.X(270), g.Y(-30), g.H(18), U.DIM, 0, 1) end
  end
  U.number(g, c.speed, 220, 66, 22, U.WHITE)
  if c.word then U.text(g, c.word, 300, 89, 14, c.wc, 2) end
end

-- 5: a retro LCD: amber, a bar graph of the revs, the gear and the speed in it, the status word beside the gear
-- under its label
HAND.UI.LCD = {top = -6, n = 30, AMB = 0xFFB000FF}
function HAND.UI.LCD.under(g)
  local L = HAND.UI.LCD
  vh.draw.rect(g.X(0), g.Y(-6), g.W(300), g.H(110), 0x4A2A50F0)
  if HAS.gradient then
    vh.draw.gradient(g.X(4), g.Y(-2), g.W(292), g.H(102), 0x2A1A06F4, 0x120B03F4, true, g.H(6))
  else
    vh.draw.rect(g.X(4), g.Y(-2), g.W(292), g.H(102), 0x1A1206F4)
  end
  for i = 1, L.n do
    local h = 6 + i * 0.9
    vh.draw.rect(g.X(10 + (i - 1) * 9.3), g.Y(36 - h), g.W(7), g.H(h), i > L.n * RED and 0xFF2E3B22 or 0xFFB00022)
  end
  vh.draw.rect(g.X(10), g.Y(42), g.W(278), g.H(1), 0xFFB0004C)
  vh.draw.text("GEAR", g.X(76), g.Y(50), g.H(12), 0xFFB000B0, 0, 1)
  vh.draw.text(cfg.units == "mph" and "MPH" or "KM/H", g.X(288), g.Y(84), g.H(12), 0xFFB000B0, 2, 1)
end
function HAND.UI.LCD.lit(g, k)
  local U, L = HAND.UI, HAND.UI.LCD
  for i = 1, math.abs(k) do
    local h = 6 + i * 0.9
    local col = k < 0 and U.WHITE or (i > L.n * RED and U.RED or L.AMB)
    vh.draw.rect(g.X(10 + (i - 1) * 9.3), g.Y(36 - h), g.W(7), g.H(h), col)
  end
end
function HAND.UI.LCD.live(g, c)
  local U, L = HAND.UI, HAND.UI.LCD
  U.litLayer(g, L, c.blink and -L.n or math.floor(c.r * L.n + 0.5))
  local gc = c.gc == U.SUN and L.AMB or c.gc
  local size = (c.two and 46 or 50) + c.pop * 2
  U.text(g, c.gear, 40, 46 - c.pop, size, gc, 1)
  U.number(g, c.speed, 232, 44, 36, L.AMB)
  if c.word then U.text(g, c.word, 76, 70, 15, c.wc == U.WHITE and L.AMB or c.wc, 0) end
end

-- 6: a rally bar: the revs up a tall bar, five shift lights over it, the gear and the speed beside, and under the
-- speed the status word, on two lines where it is two words (in one line it ran from the bar to the glass's edge)
HAND.UI.RALLY = {top = -156, n = 22, TWO = {}}
function HAND.UI.RALLY.seg(g, i, col)
  local y = 92 - (i - 1) * 10.4
  vh.draw.poly({g.X(208), g.Y(y), g.X(232), g.Y(y - 3), g.X(232), g.Y(y + 4), g.X(208), g.Y(y + 7)}, col)
end
function HAND.UI.RALLY.under(g)
  local U, R = HAND.UI, HAND.UI.RALLY
  U.glass(g, -156, 260, 196, 104)
  for i = 1, R.n do R.seg(g, i, (U.segColor(i, R.n) & 0xFFFFFF00) | 0x2C) end
  local lights = {U.YELLOW, U.RED, U.WHITE, U.RED, U.YELLOW}
  for k = 0, 4 do U.disc(g, 216 + k * 16, -140, 5, lights[k + 1] & 0xFFFFFF3C) end
  vh.draw.rect(g.X(242), g.Y(-22), g.W(50), g.H(1), U.PINK)
  vh.draw.text(cfg.units == "mph" and "MPH" or "KM/H", g.X(267), g.Y(22), g.H(12), U.DIM, 1, 1)
end
function HAND.UI.RALLY.lit(g, k)
  local U, R = HAND.UI, HAND.UI.RALLY
  if k < 0 then  -- the shift lights, and the bar white
    for k2 = 0, 4 do U.disc(g, 216 + k2 * 16, -140, 5, ({U.YELLOW, U.RED, U.WHITE, U.RED, U.YELLOW})[k2 + 1]) end
  end
  for i = 1, math.abs(k) do R.seg(g, i, k < 0 and U.WHITE or U.segColor(i, R.n)) end
end
function HAND.UI.RALLY.live(g, c)
  local U, R = HAND.UI, HAND.UI.RALLY
  U.litLayer(g, R, c.blink and -R.n or math.floor(c.r * R.n + 0.5))
  U.gearAt(g, c, 267, c.two and -104 or -114, c.two and 50 or 66)
  if c.counts then U.text(g, "/" .. S.n, 267, -44, 14, U.DIM, 1) end
  U.number(g, c.speed, 267, -12, c.speed >= 999.5 and 22 or 28, U.WHITE)
  if c.word then
    local two = R.TWO[c.word]
    if two == nil then  -- (worked out once for each word)
      local a, b = c.word:match("^(%S+) (%S+)$")
      two = a and {a, b} or false
      R.TWO[c.word] = two
    end
    if two then
      U.text(g, two[1], 267, 50, 15, c.wc, 1)
      U.text(g, two[2], 267, 66, 15, c.wc, 1)
    else
      U.text(g, c.word, 267, 58, 14, c.wc, 1)
    end
  end
end

HAND.UI.BY = {[2] = HAND.UI.ANALOG, [3] = HAND.UI.ARC, [4] = HAND.UI.MINIMAL, [5] = HAND.UI.LCD, [6] = HAND.UI.RALLY}
function HAND.UI.top()  -- where the indicator showing starts (panel units), for the score box over it
  local st = HAND.UI.BY[cfg.panel_style]
  return st and st.top or 0
end

local function hud(now)
  if not HAS.draw or C.shy then return end
  C.drew = true
  local g, U = panelGeometry(), HAND.UI
  HAND.keyDial(now, g)
  local st = U.BY[cfg.panel_style]
  if not st then return U.sunset(now, g) end
  if HAS.layers then
    if g.sig ~= P.sig or P.style ~= cfg.panel_style then
      P.under = vh.layer_begin(P.under) st.under(g) vh.layer_end()
      P.sig, P.style = g.sig, cfg.panel_style
    end
    vh.draw.layer(P.under, 0, 0)
  else
    st.under(g)
  end
  st.live(g, U.common(now))
end

-- ---- the drift score -----------------------------------------------------------------------------------------------
-- While the car slides (drift mode only), points run up in a chain. The slide's side changing and time spent in the
-- chain raise a multiplier. When the slide ends the chain waits a moment for the next one; if none comes it is banked.
-- A hit, a spin or reversing loses the chain. A small box above the gear panel shows it.

local SCORE_MIN_SPEED = 8        -- m/s: slower than this is not a drift
local SCORE_MIN_ANGLE = 12       -- degrees between the way it travels and the way the nose points
local SCORE_MAX_ANGLE = 120
local SCORE_SPIN = 150           -- past this angle the car has spun out: the chain is lost
local SCORE_RATE = 10            -- points a second at 15 degrees and 10 m/s (it grows with both)
local SCORE_SIDE_TIME = 0.4      -- seconds on one side before changing sides counts
local SCORE_TIME_STEP = 5        -- seconds of drifting in a chain for each step of the multiplier
local SCORE_MAX_MULT = 9
local SCORE_GRACE = 1.2          -- seconds the chain waits after the slide ends
local SCORE_MIN_POINTS = 50      -- a chain under this is dropped without a word
local SCORE_SHOW = 2.5           -- seconds a banked chain stays on show
local SCORE_LOST_SHOW = 1.5
local SCORE_BRAKING = 14         -- m/s per second: the hardest slowing that isn't a hit,
local SCORE_KNOCK = 2            -- and how many m/s under that a knock has to leave the car
local SCORE_GRADES = {{10000, "LEGENDARY"}, {4000, "SUPERB"}, {1500, "GREAT"}, {500, "NICE"}}

-- Clears the chain and what the box shows (the best score stays)
local function scoreReset()
  local best = S.score and S.score.best
  S.score = {
    alive = false, sliding = false, pts = 0, flips = 0, drifted = 0, side = 0, sideT = 0, grace = 0,  -- the chain
    shown = 0, total = 0, word = "", isBest = false, lost = 0,  -- after it
    best = best, fast = nil,
  }
end

local function scoreBank(sc)
  sc.alive = false
  if sc.pts < SCORE_MIN_POINTS then return end
  sc.total, sc.shown, sc.word = math.floor(sc.pts), SCORE_SHOW, ""
  for _, g in ipairs(SCORE_GRADES) do
    if sc.total >= g[1] then sc.word = g[2] break end
  end
  sc.isBest = sc.total > sc.best
  if sc.isBest then
    sc.best = sc.total
    vh.store.set("score", {best = sc.best})
  end
end

local function scoreLose(sc)
  sc.alive = false
  if sc.pts >= SCORE_MIN_POINTS then sc.lost, sc.shown = SCORE_LOST_SHOW, 0 end
end

local function scoreMult(sc)
  return math.min(SCORE_MAX_MULT, 1 + sc.flips + math.floor(sc.drifted / SCORE_TIME_STEP))
end

-- The box sits above the gear panel, or below it when there is no room above.
local function drawScore(sc, g)
  local top = math.min(0, cfg.gear_panel and HAND.UI.top() or 0) - 52
  if g.Y(top) < 0 then top = 112 end
  local U = HAND.UI
  local function box() U.glass(g, top, 44) end
  if sc.alive then
    box()
    vh.draw.text(tostring(math.floor(sc.pts)), g.X(14), g.Y(top + 4), g.H(27), U.WHITE, 0, 1)
    U.text(g, "x" .. scoreMult(sc), 286, top + 7, 24, U.SUN, 2, U.PINK)
    if sc.grace > 0 then
      vh.draw.rect(g.X(12), g.Y(top + 38), g.W(276 * sc.grace / SCORE_GRACE), g.H(3), U.PINK)
    end
  elseif sc.shown > 0 then
    box()
    U.text(g, tostring(sc.total), 14, top + 4, 27, U.WHITE, 0, U.BLUSH)
    local word = sc.word
    if sc.isBest then word = word == "" and "BEST" or (word .. " BEST") end
    if word ~= "" then U.text(g, word, 286, top + 9, 20, U.GOOD, 2) end
  elseif sc.lost > 0 then
    box()
    U.text(g, "LOST", 14, top + 4, 27, U.RED, 0)
  end
end

-- fv is the car's forward vector
local function scoreTick(dt, car, fv)
  local sc = S.score
  if not cfg.drift_score or cfg.race or S.bike then
    if sc and (sc.alive or sc.shown > 0 or sc.lost > 0) then scoreReset() end
    return
  end
  if not sc then scoreReset() sc = S.score end
  if not sc.best then
    local kept = vh.store.get("score", {})  -- (store.json is the player's to edit: anything may be in it)
    sc.best = type(kept) == "table" and tonumber(kept.best) or 0
  end
  dt = clamp(dt or 0, 0, 0.1)
  sc.shown, sc.lost = math.max(0, sc.shown - dt), math.max(0, sc.lost - dt)

  local angle, side = 0, 0
  if S.slipCos < 1 then angle = math.deg(math.acos(clamp(S.slipCos, -1, 1))) end
  if angle > 0 then side = (S.vx * fv.y - S.vy * fv.x) >= 0 and 1 or -1 end
  local on = S.onWheels and not S.reversing and S.speed >= SCORE_MIN_SPEED and
             angle >= SCORE_MIN_ANGLE and angle <= SCORE_MAX_ANGLE

  -- A hit: the car lost speed faster than any braking does (sc.fast falls no quicker than the hardest braking, so
  -- only a knock leaves the speed well under it), and the game says it touched something. The game is asked only
  -- then: a kerb or a brush that costs no speed isn't a hit.
  sc.fast = math.max(S.speed, (sc.fast or S.speed) - SCORE_BRAKING * dt)
  if sc.alive then
    local hit = S.speed < sc.fast - SCORE_KNOCK and try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", car) == true
    if hit or angle > SCORE_SPIN or S.reversing then
      scoreLose(sc)
      on = false
    end
  end
  if on and sc.lost <= 0 then  -- (no new chain while LOST shows: a scrape along a wall would start one each frame)
    if not sc.alive then
      sc.alive, sc.pts, sc.flips, sc.drifted, sc.side, sc.sideT, sc.shown = true, 0, 0, 0, 0, 0, 0
    end
    sc.sliding, sc.grace = true, 0
    if side ~= sc.side then
      if sc.side ~= 0 and sc.sideT >= SCORE_SIDE_TIME then sc.flips = sc.flips + 1 end
      sc.side, sc.sideT = side, 0
    end
    sc.sideT, sc.drifted = sc.sideT + dt, sc.drifted + dt
    sc.pts = sc.pts + angle / 15 * (S.speed / 10) * SCORE_RATE * scoreMult(sc) * dt
  elseif sc.alive then
    if sc.sliding then sc.sliding, sc.grace = false, SCORE_GRACE end
    sc.grace = sc.grace - dt
    if sc.grace <= 0 then scoreBank(sc) sc.grace = 0 end
  end

  if HAS.draw and not S.faded and not C.shy and (sc.alive or sc.shown > 0 or sc.lost > 0) then
    C.drew = true
    drawScore(sc, panelGeometry())
  end
end

-- ---- each frame ---------------------------------------------------------------------------------------------------

-- The throttle and brake, 0 to 1: the pad's triggers, else the game's own controls (a keyboard, or a pad the runner
-- reads in a way ViceHook doesn't see).
local function pedals(pad, speed)
  local throttle = pad and pad.rt or 0
  local brake = pad and pad.lt or 0
  if throttle < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, INPUT_ACCELERATE) == true then throttle = 1 end
  if brake < 0.05 and speed < 1.5 and try("PAD::IS_CONTROL_PRESSED", 0, INPUT_BRAKE) == true then brake = 1 end
  return throttle, brake
end

local KICK_MS = 400  -- a clutch kick's extra power fades out over this
local STALL_X = 0.07      -- below this share of the gear's top speed, in third or higher with the clutch out,
local STALL_MS = 500      -- for this long, the engine stalls
local RESTART_X = 0.12    -- it comes back in first or second, with the clutch in, in reverse or rolling this fast,
local CRANK_MS = 600      -- after cranking for this long
local STALL_DRAG = 3.0    -- m/s per second: a dead engine in gear drags the car to a stop
local LAUNCH_ARM_MS = 400 -- the brake and the throttle held this long, standing in first, arm launch control
local LAUNCH_MS = 1500    -- a launch's extra power fades out over this
local LAUNCH_REVS = 0.62  -- where the needle holds while it is armed
local HB_SPEED = 8.0      -- m/s: the handbrake assist works above this
local HB_MS = 600         -- its push fades out over this from when the handbrake goes on,
local HB_PUSH = 0.6       -- from this (m/s per second at each end of the car, full steering)
local HB_KICK = 1.3       -- letting the handbrake go with the throttle in: this much power,
local HB_KICK_MS = 500    -- fading out over this
-- Held in a slide, the handbrake carries it on, as locking the rear wheels does in a real car: of the speed lost while
-- it is held this share is given back along the way the car goes (the slide runs on further instead of stopping),
-- and while the car straightens up from the angle it had when the handbrake went on it is turned back toward it
-- (the tail stays out). His word (Dec 21, 1:11 AM): "the real car with the handbrake only engages kind of like the
-- rear tires ... I just wanted to help it extend the drift".
HAND.HB_CARRY = 0.5
HAND.HB_HOLD = 0.8        -- m/s per second at each end of the car, ten degrees or more straighter than at the start,
HAND.HB_FROM, HAND.HB_TO = math.rad(8), math.rad(45)  -- in slides of between these
local LF_SPEED, LF_ANGLE, LF_THROTTLE = 8.0, 12, 0.2  -- left-foot braking starts above these (m/s, degrees of slide),
local LF_SPEED_STAY, LF_ANGLE_STAY, LF_THROTTLE_STAY = 5.0, 6, 0.1  -- and carries on above these

function HAND.hbCarry(car, speed, dt)
  local a = math.acos(clamp(S.slipCos or 1, -1, 1))
  local sliding = S.onWheels and not S.reversing and speed > HB_SPEED and a >= HAND.HB_FROM and a <= HAND.HB_TO + 0.1
  if not sliding then
    S.hbAngle, S.hbSpeed = nil, nil
    return
  end
  local side = (S.slipSin or 0) < 0 and 1 or -1  -- the way the nose turns to slide more (the travel right of it: left)
  if not S.hbAngle or S.hbSide ~= side then S.hbAngle, S.hbSide = math.min(a, HAND.HB_TO), side end
  if S.hbSpeed and speed < S.hbSpeed then  -- give back part of what it lost since the last frame
    local give = (S.hbSpeed - speed) * HAND.HB_CARRY
    pushXY(car, -(S.slipSin or 0) * give, (S.slipCos or 1) * give)
  end
  S.hbSpeed = speed
  local short = S.hbAngle - a
  if short > 0 then twist(car, side * HAND.HB_HOLD * math.min(1, short / math.rad(10)) * dt) end
end

-- The handbrake: the game's own control, whatever button or key it is on (Cross / A on a pad in GTA VI). R1 was
-- taken for it here as well, as in GTA V, so R1 alone gave the assist's turn and kick with no handbrake on (his
-- word, Dec 21, 7:59 PM: "Handbrake on gta is x or a"). Not while the menu's combo is held.
local function handbrakeHeld()
  if C.comboSince then return false end
  return try("PAD::IS_CONTROL_PRESSED", 0, INPUT_HANDBRAKE) == true
end

-- The clutch pedal: pad_clutch or key_clutch held, with the clutch turned on. Never while a menu or the phone has
-- the buttons.
local function clutchHeld(pad, busy)
  if not cfg.clutch or busy then return false end
  if pad and cfg.pad_clutch ~= "" and pad[cfg.pad_clutch] == true and not C.navKey(cfg.pad_clutch) then
    return true
  end
  if cfg.key_clutch ~= "" and HAS.key_down and not S.badClutchKey then
    local ok, down = pcall(vh.key_down, cfg.key_clutch)
    if ok then return down == true end
    S.badClutchKey = true
    vh.log(TAG .. ": key_clutch \"" .. cfg.key_clutch .. "\" isn't a key name: no clutch key")
  end
  return false
end

-- The shift buttons are kept from the game for as long as the player drives: standing still and with the engine
-- stalled too. (Standing for a second with the throttle out they used to be the game's again, for a shop's menu the
-- mod might not know of; so a stalled car, which stands, had Circle and Square doing the game's things while he
-- shifted down to start it. His word, Dec 22, 1:15 AM: "when the car is stalled, circle and square are active. So
-- let's make sure that doesn't work", "completely disabled" but for the phone and the menus.) The game gets them
-- with the phone or a menu open, in a shop or a garage (standAside) and in the pause menu: BUSY, and release.
-- (HAND.ours: is this pad button a shift button or the clutch just now, and so kept from the game? Then an L1 held is
-- not the game's wheel, and an R3 no look behind. In automatic they are the game's again.)
-- The game's own races ask for Circle held down on the screen after the finish, the car standing (his word, Dec 27:
-- "after the race you have to hold circle, and then it doesn't work"; his log: the gear went up at each try, 3 to 6 at
-- 0 km/h). The game can't be asked for that screen. So a shift button held for HOLD_MS with the car standing, no pedal
-- and no clutch down, is the game's from then until it is let go, and the shift it made is taken back. A tap stays the
-- mod's alone, a stalled car's too. Not in a rally stage.
-- Rolling with no pedal down (the car after the finish line) it takes HOLD_ROLL_MS, and the gear stays as shifted.
HAND.HOLD_MS, HAND.HOLD_ROLL_MS = 400, 800
function HAND.giveTick(now, up, down, pad, speed, busy, clutch)
  local name = up and not down and cfg.pad_up or down and not up and cfg.pad_down or nil
  if not name or busy or clutch or C.locked or S.held ~= name then
    S.held, S.heldAt, S.heldGear, S.heldN = nil, now, S.gear, S.neutral
    if name and not (busy or clutch or C.locked) and not (S.padUp or S.padDown) then S.held = name end
    S.give = nil
    return
  end
  if S.give then return end
  if (pad.rt or 0) > 0.1 or (pad.lt or 0) > 0.1 then S.heldAt = nil end
  local rolls = speed >= 0.5
  if not S.heldAt or now - S.heldAt < (rolls and HAND.HOLD_ROLL_MS or HAND.HOLD_MS) then return end
  S.give = C.bit(name)
  if not rolls then S.gear, S.neutral = clamp(S.heldGear, 1, S.n), S.heldN end
  S.gives = (S.gives or 0) + 1
  if S.gives <= 20 then
    vh.log(string.format("%s: %s held with no pedal down: the game has it until it is let go (the game's own camera " ..
      "shows: %s)", TAG, name, tostring(try("CAM::IS_GAMEPLAY_CAM_RENDERING"))))
  end
end
-- The card before one of the game's races shows with the player's own camera and none of the game's button prompts
-- (his screenshot and trace, Dec 27), so nothing says that it is up. What is always so there: the car stands and
-- nobody drives. After REST_MS of that the shift buttons are the game's, taps too, and the panel is off the screen; so
-- there is a way out of any screen of the game's, a stalled car's too. A pedal, the clutch, the car moving or the
-- stick going round to turn the key (not a flick of it, which picks a race on the card) bring both back at once. Shift
-- buttons don't: whoever taps Circle to get out of a screen mustn't start the wait again. Not in a rally stage. The
-- drift camera stays as it is, unlike in standAside.
HAND.REST_MS, HAND.REST_KEY = 3000, math.rad(60)
local function driven(pad, speed, busy, clutch)
  if speed >= 0.5 or busy or clutch or C.locked or S.spawnArm then return true end
  if math.abs(S.keyAng or 0) > HAND.REST_KEY then return true end
  local throttle, brake = pedals(pad, speed)
  return throttle > 0.1 or brake > 0.1
end
function HAND.restTick(now, pad, speed, busy, clutch)
  local off = S.engineCut or S.stalled or S.kicking
  -- (the engine just off or on; just got in, or back from a shop: a new wait)
  if off ~= S.restOff or S.armKey or now - (S.restTicked or now) > 500 then S.restSince = nil end
  S.restOff, S.restTicked = off, now
  if driven(pad, speed, busy, clutch) then S.restSince, S.rest = nil, false return end
  S.restSince = S.restSince or now
  local rest = now - S.restSince >= HAND.REST_MS
  if rest and not S.rest then
    S.rests = (S.rests or 0) + 1
    if S.rests <= 20 then
      vh.log(TAG .. ": the car stands and nobody drives: the shift buttons are the game's and the panel is off, " ..
        "until a pedal or the clutch")
    end
  end
  S.rest = rest
end
function HAND.ours(name)
  return S.on and not S.skip and
         (cfg.pad_up == name or cfg.pad_down == name or (cfg.clutch and cfg.pad_clutch == name)) or false
end
function HAND.hideNow(busy)
  local hide = (cfg.block_buttons and not busy) and hideMask() or 0
  hide = hide & ~(S.give or 0)  -- (held: HAND.giveTick)
  if S.rest and not busy then hide = hide & ~(C.bit(cfg.pad_up) | C.bit(cfg.pad_down)) end
  if S.gunOut then hide = hide & ~(1 << SDL_BUTTON.lb) end  -- (L1 puts it away: HAND.gun)
  if S.spawnArm and not busy then hide = hide | HAND.SPAWN_HIDE end
  return hide
end

-- ---- backing up, or only sliding backwards? ----------------------------------------------------------------------
-- Past about 107 degrees between the way the car travels and the way its nose points (BACK.COS) it moves against
-- its nose. That alone used to be "reversing": so a slide or a spin that went past it at speed, the throttle held
-- and the wheels driving forwards all the while, showed R on the panel, lifted the gear's speed limit, stopped the
-- drift torque, the wheelspin's revs and the handbrake's carry, and lost the drift score's chain at 107 degrees,
-- short of the 120 it counts to and the 150 it calls a spin (the review of Dec 24).
-- It is reversing now only when the driver backs up. A car moving against its nose begins to reverse
--   with the throttle out (the wheels aren't driving forwards), and
--   from rest (it stood or crept, under BACK.REST m/s, within the last BACK.REST_MS: backed up, or rolling back), or
--   with the brake in: the game's own reverse pedal, at any speed.
-- Once reversing it stays so until it no longer moves against its nose, whatever the pedals do then (the throttle
-- that stops it, a turn round on the spot out of reverse). So backing up is as it was, from the first metre; a
-- slide or a spin at speed is one in the gear the car is in, until the driver brakes in it with the throttle out,
-- which is where the game itself goes into reverse.
HAND.BACK = {COS = -0.3, REST = 1.0, REST_MS = 1500, PEDAL = 0.2}
function HAND.backing(back, now)
  if not back then return false end
  if S.reversing then return true end
  local B = HAND.BACK
  local pad = C.pad()
  local throttle = pad and tonumber(pad.rt) or 0
  if throttle < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, INPUT_ACCELERATE) == true then throttle = 1 end
  if throttle >= B.PEDAL then return false end
  if S.restAt and now - S.restAt <= B.REST_MS then return true end
  local brake = pad and tonumber(pad.lt) or 0
  if brake < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, INPUT_BRAKE) == true then brake = 1 end
  return brake >= B.PEDAL
end

-- ---- the game's own gearbox (native_gears) -----------------------------------------------------------------------
-- With native_gears on, the plugin finds the player's car's own gearbox and holds the gear the mod asks for: each car
-- keeps its own gear count, ratios, shifts and sound, and the mod only says which gear. No speed cap, no bog, no
-- shift gap of the mod's: the game's gearbox does those. The plugin says what it found about ten times a second;
-- when it can't (another game build, an electric car), the mod's own gears carry on as before.
-- Reverse is the game's own, from first: braking to a stop in first backs the car up as it always did. A car held in
-- a higher gear keeps pulling at a crawl and never quite stops (the engine stays coupled), so braking to a near
-- stop drops it to first, once for each stop (as vise-manuals found and does).
HAND.NATIVE = {ok = false, ROLL = 0.6, MOVING = 1.5}  -- m/s: the roll to first under ROLL, armed again over MOVING
function HAND.nativeOn(now)
  local N = HAND.NATIVE
  return cfg.native_gears and N.ok and now - (N.at or -1e9) < 600 and (N.count or 0) >= 2
end
function HAND.nativeTick(now, dt, car, pad, speed, busy)
  local N = HAND.NATIVE
  if S.n ~= N.count then S.n = N.count S.gear = clamp(S.gear, 1, S.n) end
  -- coming to it (a new car, the switch, a respawn): the gear the game has in now, first if that is reverse
  if S.wantBest or not N.live then S.gear, S.wantBest, N.live = clamp(N.gear or 1, 1, S.n), false, true end
  if S.wantUp then
    if S.gear < S.n then S.gear = S.gear + 1 flash("up", now) else flash("top", now) end
  end
  if S.wantDown then
    if S.gear > 1 then S.gear = S.gear - 1 flash("down", now) else flash("bottom", now) end
  end
  S.wantUp, S.wantDown = false, false
  local throttle, brake = pedals(pad, speed)
  if speed > N.MOVING then
    N.rolls = true
  elseif N.rolls and speed < N.ROLL and brake > 0.5 and throttle < 0.25 and not S.reversing then
    N.rolls = false
    if S.gear > 1 then S.gear = 1 flash("down", now) end
  end
  S.throttle, S.clutchIn = throttle, false  -- (no clutch on the game's gearbox: the button does nothing there)
  S.prevSpeed = speed  -- (for the check on the pushes, next frame: pushCheck)
  S.rpm = S.rpm + (clamp(N.rpm or IDLE, 0, 1) - S.rpm) * math.min(1, dt * 14)
  S.limiting = S.rpm >= 0.97 and throttle > 0.3 and not S.stalled
  -- the key still works on the game's gearbox: off when got in, a half turn starts it, and switches it off standing
  HAND.keyOffTick(now, car, pad, busy, speed, throttle, brake)
  if S.stalled and HAND.keyed(pad) then
    HAND.keyTick(now, dt, car, pad, busy, speed, throttle, true)
  elseif S.stalled or S.engineCut then
    S.stalled, S.keyOff, S.crankUntil = false, false, nil
    if S.engineCut then HAND.engine(car, true) end
  end
  HAND.keyHold(now, car)
  -- left-foot braking, brake strength and the handbrake assist as on the mod's own gears; of the engine's power only
  -- what config.lua's power and the handbrake's kick ask for (a low gear pulls harder by itself here)
  HAND.assists(now, dt, car, pad, speed, throttle, brake, busy, S.stalled or S.kicking, false)
  local kick = 1
  if now < S.kickUntil then kick = 1 + (S.kickPower - 1) * (S.kickUntil - now) / (S.kickMs or KICK_MS) end
  local power = (S.stalled or S.kicking) and 1 or math.min(5, cfg.power * kick)
  if power > 1.001 or S.powered then
    -- (the game's own power exactly, once the extra is gone: not the last hair of a fading kick, for good)
    try("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", car, power > 1.001 and power or 1.0)
    S.powered = power > 1.001
  end
  S.holdGear = S.gear
  sendState(now, 0, HAND.hideNow(busy))
end

-- ---- the ignition ---------------------------------------------------------------------------------------------
-- With ignition on, a stalled engine is really off (the game's own engine, sound and lights), and so is a standing
-- car's when the player gets in. A half turn of the left stick, like a key, within KEY_MS cranks it; it catches in
-- first or second, with the clutch in, in reverse or rolling fast enough, as a stall's restart always did.
-- The engine is handled as Vice Bike's kickstart handles it, which is proven in his game: the game is asked to keep
-- it off on every frame (it starts it again by itself otherwise), and a car that drives off on the throttle all the
-- same is given up on: twice, and the key is left out for the run (the log says so). Without a pad, and with no
-- key_ignition set, there is nothing to turn the key with: the engine is the game's, a stall the mod's own.
HAND.KEY_TURN = math.pi  -- half a circle
HAND.KEY_MS = 1500       -- to be turned within this long
HAND.KEY_RING = 0.6      -- the stick at least this far out
HAND.KEY_FLICK = 2.5     -- radians between two frames: more is the stick thrown across, not turned
-- The key turned, the engine catches after this long on the starter (a stall's own restart, with no key to turn,
-- takes CRANK_MS). It was CRANK_MS here too: his word (Dec 22, 12:00 AM), "after I started and I have R2 held down,
-- it does take a little bit": the half turn has taken its time already.
HAND.KEY_CRANK = 200
-- For this long after the key's start the game is asked to keep the engine on, on every frame, as it is asked to
-- keep it off while it is off. His word (Dec 22, 1:16 AM), the throttle held all the way after a stall: "sometimes
-- it goes and then it seems like it stops and then it gets turned on again". It doesn't happen in the stand-in and
-- his log had nothing; the likeliest cause is the game's own start (the throttle asks for one while the engine is
-- off) running on after the mod's and taking the engine through its starter once more. A stall and each turn of the
-- key say a line in the log (the first forty), so the next time it shows what the mod did.
HAND.KEY_HOLD = 1500
-- The starter (Dec 24: a LibertyCity commenter's word, which he took up, "turning the stick to ignite the engine it
-- now does not have an ignition sound any longer ... The starter sound is what makes it cool"). The key's start put
-- the engine on "at once", which is the game's way of skipping its own start: no starter turns and none is heard.
-- With starter_sound the key's start asks for the game's own start instead (SET_VEHICLE_ENGINE_ON's third argument
-- false): the starter turns, is heard, and the engine runs when the game has it running, as when the game starts
-- a car itself. Nothing tells the mod when that is. So the mod's own engine counts as running from the turn of the
-- key (the gear on the panel, the pedals its own), and for KEY_STARTER ms nothing more is asked of the game's: an
-- "at once" would cut its starter short. After that the engine is put on at once, in case the game didn't, and
-- held on for KEY_HOLD as before. The pretended starter time before it (KEY_CRANK) is left out: the real one comes.
HAND.KEY_STARTER = 1500
function HAND.keyHold(now, car)
  if not S.keyHoldUntil then return end
  if now >= S.keyHoldUntil or S.stalled or S.engineCut then S.keyHoldUntil, S.starterUntil = nil, nil return end
  if S.starterUntil then
    if now < S.starterUntil then return end  -- on the game's starter
    -- the starter's time is up: from here the engine is put on at once, where the game didn't. Not one that died
    -- on the starter: that one is the game's (HAND.engine)
    S.starterUntil = nil
    if HAND.engineDead(car) then
      S.keyHoldUntil = nil
      return HAND.engine(car, true)
    end
  end
  C.engine("key", car, true, true)
end
function HAND.keySay(fmt, ...)
  HAND.KEYS.said = (HAND.KEYS.said or 0) + 1
  if HAND.KEYS.said <= 40 then vh.log(TAG .. ": " .. string.format(fmt, ...)) end
end
HAND.KEYS = {strikes = 0, off = false}
-- A car taken from its driver has its engine running, and no key to turn. The game calls a car the player's to use
-- only as he sits in it, too late to see who sat at the wheel. So the player is watched on foot, ten times a second,
-- one question each time: which car he is getting into (the game may say so from his first step towards it or only at
-- its door: asked both ways), and whether he is pulling somebody out. Of the car he is getting into it is asked who
-- sits at the wheel, and once who last did: a driver who has just run off left his engine running too. And once more
-- who last did, as he sits down. Any one of these is enough, and the log says which it was. At the wheel nothing of
-- this is asked, nor anywhere with the ignition off.
HAND.TAKEN_MS = 10000  -- from the driver last seen there, or pulled out, to the player at the wheel
HAND.TAKE = {EVERY = 100, KNOWN = 500, turn = 0}
-- Is PED another than the player, and there still?
function HAND.another(ped, me)
  return ped ~= nil and ped ~= 0 and ped ~= me and try("ENTITY::DOES_ENTITY_EXIST", ped) ~= false
end
-- CAR (true: the game didn't say which) is being taken from its driver: BY what that is known
function HAND.takenBy(car, by, now)
  S.taken, S.takenAt, S.takenHow = car, now, by
end
function HAND.takeTick(me, now)
  local T = HAND.TAKE
  S.takeNext, T.turn = now + T.EVERY, T.turn % 3 + 1
  local known = T.car ~= nil and now - T.at <= T.KNOWN
  if T.turn == 3 then
    if try("PED::IS_PED_JACKING", me) == true then HAND.takenBy(known and T.car or true, "pulled out", now) end
  else
    local car = try("PED::GET_VEHICLE_PED_IS_ENTERING", me, T.turn == 1)
    if car ~= nil and car ~= 0 then
      if not known or car ~= T.car then
        T.from = now
        if HAND.another(try("VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT", car, -1), me) then
          HAND.takenBy(car, "gone from the wheel", now)
        end
      end
      T.car, T.at, known = car, now, true
    end
  end
  if known and HAND.another(try("VEHICLE::GET_PED_IN_VEHICLE_SEAT", T.car, -1), me) then
    HAND.takenBy(T.car, "at the wheel", now)
  end
end
-- He sits at the wheel of CAR: was it taken from its driver, and how is that known? (nil: it was not)
function HAND.taken(car, me)
  local now = vh.ticks()
  local how = (S.taken == car or S.taken == true) and now - S.takenAt <= HAND.TAKEN_MS and S.takenHow or nil
  local last
  if cfg.ignition and not how then
    last = try("VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT", car, -1)
    if HAND.another(last, me) then how = "last at the wheel" end
  end
  return how
end
-- A dead engine isn't the key's to start (the review of Dec 24: the key started a wreck, and a car under water: the
-- start put the game's engine on at once and held it on, whatever state it was in). The game tells an engine's
-- health (1000 whole; at 0 and below it burns and is gone), a wreck, and how much of the car is under water. None
-- of the three had been read in his game, and a reading that is wrong would take the key away from every car. So
-- each is believed only once it has read as it must on a car that plainly runs (HAND.keyProve: driven at speed on
-- the throttle, once a run, and the log has what was read): a health that isn't above 0 there, a wreck there, a
-- car under water there, says nothing in this game and is left out for the run. Until then, and with none of the
-- three to go by, the key starts any car, as it did.
-- A dead engine is the game's: the mod doesn't put it on, and doesn't hold it off either (HAND.engine). So a car
-- got into dead has no key to turn, and a turn of the key in one that died with its engine off gives the engine
-- back to the game. Nothing is ever stuck off by this: what the game can start after all, it starts by itself.
HAND.KEY_DEAD = 0    -- an engine's health at or under this,
HAND.KEY_WET = 0.5   -- or this much of the car under water
HAND.KEY_PROOF = 8   -- m/s, on the throttle: this car runs
function HAND.engineDead(car)
  local K = HAND.KEYS
  if not K.proved then return nil end
  if K.health then
    local h = try("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", car)
    if type(h) == "number" and h <= HAND.KEY_DEAD then return "its engine is destroyed" end
  end
  if K.wreck and try("ENTITY::IS_ENTITY_DEAD", car) == true then return "it is a wreck" end
  if K.wet then
    local w = try("ENTITY::GET_ENTITY_SUBMERGED_LEVEL", car)
    if type(w) == "number" and w >= HAND.KEY_WET then return "it is under water" end
  end
  return nil
end
function HAND.keyProve(car, speed, throttle)
  local K = HAND.KEYS
  if K.proved or S.stalled or S.engineCut or not S.onWheels or S.reversing or speed < HAND.KEY_PROOF or
     throttle < 0.5 then
    return
  end
  K.proved = true
  local h = try("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", car)
  local d = try("ENTITY::IS_ENTITY_DEAD", car)
  local w = try("ENTITY::GET_ENTITY_SUBMERGED_LEVEL", car)
  K.health = type(h) == "number" and h > HAND.KEY_DEAD
  K.wreck = d == false
  K.wet = type(w) == "number" and w >= 0 and w < HAND.KEY_WET
  local by = {}
  if K.health then by[#by + 1] = "its health" end
  if K.wreck then by[#by + 1] = "a wreck" end
  if K.wet then by[#by + 1] = "water" end
  vh.log(string.format("%s: a car that runs reads engine health %s, wreck %s, under water %s: %s", TAG,
    type(h) == "number" and string.format("%.0f", h) or tostring(h), tostring(d),
    type(w) == "number" and string.format("%.2f", w) or tostring(w),
    #by > 0 and "a dead engine is told by " .. table.concat(by, ", ") .. ", and isn't the key's to start" or
    "nothing tells a dead engine here: the key starts any car"))
end
-- Off by hand (Dec 24: the same commenter, "You cannot turn the engine off once it is started"). With ignition_off
-- the stick turned a full circle (or key_ignition pressed) switches a running engine off, where nothing else can be
-- meant by it: the car standing on its wheels (KEY_STILL), both pedals out, for KEY_PARK ms, and the stick let go
-- (KEY_REST) since then. A full circle and not the start's half: a thumb rolled round the rim from one lock to the
-- other is half a circle, and steering is never to switch an engine off. So none of these does it: a turn begun
-- while the car still rolled; the turn that started the engine, carried on round; steering, through the middle or
-- round the rim; the stick whirled to rock a car off its roof; a turn with a menu, the phone or one of the game's
-- held menus up. Past the half the key's dial shows, its dots going out as the stick goes on round (HAND.keyDial):
-- whoever tries the start's half turn sees that there is more to it. The engine is then off as it is in a car just
-- got into (ENGINE OFF on the panel, the key's dial) and a half turn starts it again, once the stick has been let
-- go in between (S.keyWait): one long turn isn't off and on again.
HAND.KEY_STILL = 0.5              -- m/s
HAND.KEY_PARK = 500
HAND.KEY_REST = 0.3
HAND.KEY_OFF_TURN = 2 * math.pi   -- a full circle,
HAND.KEY_OFF_MS = 3000            -- within this long
-- The stick let go and the keyboard's key up: where a turn of the key by hand begins
function HAND.keyRest(pad)
  if cfg.key_ignition ~= "" and HAS.key_down then
    local ok, down = pcall(vh.key_down, cfg.key_ignition)
    if ok and down then return false end
  end
  local lx, ly = pad and pad.lx or 0, pad and pad.ly or 0
  return type(lx) ~= "number" or type(ly) ~= "number" or lx * lx + ly * ly < HAND.KEY_REST ^ 2
end
-- Each frame, before the engine's own rules: the key turned back?
function HAND.keyOffTick(now, car, pad, busy, speed, throttle, brake)
  if not HAND.KEYS.proved then HAND.keyProve(car, speed, throttle) end
  local parked = cfg.ignition_off and not S.stalled and not S.engineCut and not busy and not C.shy and not S.bike and
                 not C.locked and S.onWheels and speed < HAND.KEY_STILL and throttle < 0.05 and brake < 0.05 and
                 HAND.keyed(pad)
  -- (frames the gearbox didn't run for, a pause or the mod switched off, don't count as standing)
  local gap = S.keySeen ~= nil and now - S.keySeen > 250
  S.keySeen = now
  if not parked or gap then
    if S.keyArmed then S.keyAng, S.keyPrev, S.keyFrom = 0, nil, nil end  -- a turn under way is dropped
    S.keyParkAt, S.keyArmed = nil, false
    return
  end
  S.keyParkAt = S.keyParkAt or now
  if not S.keyArmed then
    if now - S.keyParkAt < HAND.KEY_PARK or not HAND.keyRest(pad) then return end
    S.keyArmed = true
    S.keyAng, S.keyPrev, S.keyFrom = 0, nil, nil
  end
  if not HAND.keyTurned(pad, now, false, HAND.KEY_OFF_TURN, HAND.KEY_OFF_MS) then return end
  S.keyParkAt, S.keyArmed = nil, false
  S.stalled, S.keyOff, S.keyWait, S.stallSince, S.crankUntil = true, true, true, nil, nil
  HAND.engine(car, false)
  HAND.keySay("the key turned with the car standing: the engine is off (gear %d)", S.gear)
end
-- Is there a key to turn here? Only in a car: a motorbike or a quad has its kick (wheelie.lua), and a vehicle that
-- could be either has neither.
function HAND.keyed(pad)
  local v = C.vehicle(S.car, C.me)
  return cfg.ignition and not HAND.KEYS.off and v.kind == "car" and v.sure and
         (pad ~= nil or (cfg.key_ignition ~= "" and HAS.key_down))
end
function HAND.engine(car, on)
  -- a dead engine asked for on is left off, and the game's own to start if it can after all (HAND.engineDead)
  local lost = on and HAND.engineDead(car)
  local took = C.engine("key", car, on and not lost, on)
  if took == false then  -- (the game wouldn't take it, three times in a row: there is no key)
    HAND.KEYS.fails = (HAND.KEYS.fails or 0) + 1
    if HAND.KEYS.fails >= 3 then HAND.KEYS.off = true end
  else
    HAND.KEYS.fails = 0
  end
  if not on and not S.engineCut then S.keyV0, S.keyGasMs = S.speed or 0, 0 end
  S.engineCut = not on
end
-- The engine didn't stay off: it is the game's again, on this car and, the second time, for the run.
function HAND.keyGive(car, speed)
  local K = HAND.KEYS
  K.strikes = K.strikes + 1
  K.off = K.strikes >= 2
  S.stalled, S.keyOff, S.crankUntil, S.stallSince = false, false, nil, nil
  HAND.engine(car, true)
  vh.log(string.format("%s: the engine didn't stay off (%.0f km/h on the throttle): no key %s", TAG, speed * 3.6,
    K.off and "again this run" or "for this start"))
end
-- Each frame with the engine off and a key to turn. CATCHES: would it start now (the gear, the clutch)?
function HAND.keyTick(now, dt, car, pad, busy, speed, throttle, catches)
  HAND.engine(car, false)
  if throttle > 0.5 then S.keyGasMs = (S.keyGasMs or 0) + dt * 1000 end
  if (S.keyGasMs or 0) > 800 and speed > (S.keyV0 or 0) + 4 then return HAND.keyGive(car, speed) end
  if S.crankUntil then
    if now >= S.crankUntil then
      S.crankUntil = nil
      local dead = catches and HAND.engineDead(car)
      if dead then
        -- a wreck, or a car under water: the key starts nothing, and the engine is the game's from here
        S.stalled, S.keyOff, S.keyHoldUntil, S.starterUntil = false, false, nil, nil
        HAND.engine(car, true)
        HAND.keySay("the key turned: %s: nothing is started, and the engine is the game's from here", dead)
        HAND.pulse(150, 160)
      elseif catches then
        S.stalled, S.keyOff, S.keyStartedAt = false, false, now
        if cfg.starter_sound then
          C.engine("key", car, true, true, true)  -- the game's own start: not at once, its starter turns
          S.engineCut, S.starterUntil = false, now + HAND.KEY_STARTER
        else
          S.starterUntil = nil
          HAND.engine(car, true)
        end
        S.keyHoldUntil = (S.starterUntil or now) + HAND.KEY_HOLD
        HAND.keySay("the key turned: the engine %s (gear %d, %.0f km/h, throttle %.0f %%)",
          cfg.starter_sound and "is on the game's starter" or "started", S.gear, speed * 3.6, throttle * 100)
      else
        S.keyNoCatch = now  -- turned over, didn't catch: in gear, the clutch out
        HAND.keySay("the key turned: no start in gear %d with the clutch out (first or second starts it)", S.gear)
        HAND.pulse(150, 160)
      end
    end
  elseif S.keyWait then
    -- switched off by hand: the stick is let go before the next turn counts
    if HAND.keyRest(pad) then S.keyWait = nil end
  elseif HAND.keyTurned(pad, now, busy) then
    S.crankUntil = now + (cfg.starter_sound and 0 or HAND.KEY_CRANK)
  end
end
-- What the panel says with the engine off (steady: how to start it is on the key's dial, HAND.keyDial)
function HAND.offWord()
  if S.engineCut and S.crankUntil then return "STARTING" end
  return (S.keyOff or S.kicking) and "ENGINE OFF" or "STALLED"
end

-- The key's dial, in the look of Vice Bike's kickstart dial (his asks, Dec 21: "white, clear, somewhere in the
-- middle"; then no words on it, only the left stick's mark and a little arrow for the way to turn it; then off the
-- car, a little right and lower). While the engine is off: the left stick as a white ring with L in it (its cap
-- leaning the way the stick does) and an arc of dots over it, the half turn, ending in an arrowhead. The dots light
-- up as the stick goes round; all of it turns green as the engine catches, and goes.
-- Every white mark has a dark rim under it (K.RIM: a dot, a ring or an arrowhead a little bigger, drawn first): his
-- word, Dec 22, 4:01 AM, "the engine starts sometimes if the surface is too light, you can't really see it". White
-- alone was lost on a pale road, sand and the sky; on dark ground the rims don't show and it looks as it did. About
-- thirty five things drawn, while the engine is off.
HAND.KD = {X = 0.68, Y = 0.72, R = 32, N = 13, RIM = 0x12061AB0, styles = {}, made = 0}
function HAND.kdWrite(g, text, x, y, size, color, align)
  local K = HAND.KD
  if HAS.styled then
    if K.sig ~= g.sig then K.sig, K.styles = g.sig, {} end
    local key = (size * 4 + align) * 0x100000000 + color
    local st = K.styles[key]
    if st == nil and K.made < 40 then
      K.made = K.made + 1
      st = vh.text_style({size = g.H(size), font = 1, color = color, align = align, outline = g.H(size * 0.07),
        outline_color = 0x12061AFF}) or false
      K.styles[key] = st
    end
    if st then return vh.draw.text_styled(text, x, y, 0, 0, st) end
  end
  vh.draw.text(text, x, y, g.H(size), color, align, 1)
end
function HAND.kdDot(g, x, y, d, c, ring)
  if HAS.gradient then
    vh.draw.gradient(x - g.W(d / 2), y - g.H(d / 2), g.W(d), g.H(d), c, c, false, g.H(d / 2), ring and g.H(ring))
  elseif not ring then
    vh.draw.rect(x - g.W(d / 2), y - g.H(d / 2), g.W(d), g.H(d), c)
  end
end
function HAND.keyDial(now, g)
  local K = HAND.KD
  local started = S.keyStartedAt and now - S.keyStartedAt < 900
  -- the key being turned back with the engine running (HAND.keyOffTick), past the half: all its dots lit, going
  -- out as the stick goes on round to the full circle that switches the engine off
  local back = S.keyArmed and not S.engineCut and math.abs(S.keyAng or 0) >= HAND.KEY_TURN
  if not (S.engineCut or started or back) or C.shy then return end
  C.drew = true
  local cx, cy, r = K.X, K.Y, K.R
  local function at(a, rr) return cx + g.W(rr or r) * math.cos(a), cy - g.H(rr or r) * math.sin(a) end
  local green = not back and (started or S.crankUntil)
  local done = green and 1 or math.min(1, math.abs(S.keyAng or 0) / HAND.KEY_TURN)
  if back then done = clamp(2 - math.abs(S.keyAng) / HAND.KEY_TURN, 0, 1) end
  local lit = math.floor(done * K.N + 0.5)
  local hot = green and 0x6CF08AFF or 0xFFFFFFFF
  if not green and S.keyNoCatch and now - S.keyNoCatch < 700 then hot = 0xFF3B30FF end  -- turned over, no catch
  -- the arc: the half turn from the left over the top to the right, lit from where the turn began
  local fromRight = (S.keyAng or 0) > 0
  for i = 0, K.N - 1 do
    local on = fromRight and i < lit or (not fromRight and i >= K.N - lit)
    local x, y = at(math.pi * i / (K.N - 1))
    HAND.kdDot(g, x, y, on and 10 or 8, K.RIM)
    HAND.kdDot(g, x, y, on and 6 or 4, on and hot or 0xFFFFFF80)
  end
  -- the arrowhead at the arc's right end, pointing on round (down): the way to turn
  local ax, ay = at(0)
  local tip = g.H(9)
  vh.draw.poly({ax - g.W(10.5), ay + g.H(0.5), ax + g.W(10.5), ay + g.H(0.5), ax, ay + tip + g.H(5)}, K.RIM)
  vh.draw.poly({ax - g.W(7), ay + g.H(2), ax + g.W(7), ay + g.H(2), ax, ay + tip + g.H(2)}, hot)
  -- the left stick: a ring with L in it, the cap leaning the way the stick does
  local lx, ly = 0, 0
  if not green and HAS.pad then
    local pad = C.pad()
    lx, ly = pad and tonumber(pad.lx) or 0, pad and tonumber(pad.ly) or 0
  end
  local sx, sy = cx + g.W(6 * lx), cy - g.H(6 * ly)
  HAND.kdDot(g, cx, cy, 33, 0x12061A90, 4.5)
  HAND.kdDot(g, cx, cy, 30, 0xFFFFFF50, 1.5)
  HAND.kdDot(g, sx, sy, 22, 0x12061AC0)
  HAND.kdDot(g, sx, sy, 22, hot, 1.5)
  HAND.kdWrite(g, "L", sx, sy - g.H(9), 16, hot, 1)
end

-- (TURN and MS: how far round and within how long; the start's half circle when left out)
function HAND.keyTurned(pad, now, busy, turn, ms)
  if cfg.key_ignition ~= "" and HAS.key_down and not busy then
    local ok, down = pcall(vh.key_down, cfg.key_ignition)
    if ok and down then S.keyAng, S.keyPrev = 0, nil return true end
  end
  local lx, ly = pad and pad.lx or 0, pad and pad.ly or 0
  if busy or type(lx) ~= "number" or type(ly) ~= "number" or lx * lx + ly * ly < HAND.KEY_RING ^ 2 then
    S.keyAng, S.keyPrev, S.keyFrom = 0, nil, nil
    return false
  end
  local a = math.atan(ly, lx)
  if not S.keyPrev or now - (S.keyFrom or now) > (ms or HAND.KEY_MS) then
    S.keyAng, S.keyPrev, S.keyFrom = 0, a, now
    return false
  end
  local d = (a - S.keyPrev + math.pi) % (2 * math.pi) - math.pi
  S.keyPrev = a
  -- a flick across the middle, not a turn (a quick turn still counts when the mod misses a frame of it)
  if math.abs(d) > HAND.KEY_FLICK then S.keyAng, S.keyFrom = 0, now return false end
  -- one way only: turning back undoes it
  S.keyAng = S.keyAng + d
  if math.abs(S.keyAng) >= (turn or HAND.KEY_TURN) then
    S.keyAng, S.keyPrev, S.keyFrom = 0, nil, nil
    return true
  end
  return false
end

-- The driving add-ons that have nothing to do with which gearbox does the gears (left-foot braking, brake strength,
-- the handbrake assist): the same on the mod's own gears and on the game's. DEAD: the engine is off.
-- (Left-foot braking takes the brake from the game and the handbrake help turns the car: on two wheels either would
-- throw the rider, or stop a stoppie. Cars only. Brake strength works on a bike with both wheels down.)
function HAND.assists(now, dt, car, pad, speed, throttle, brake, busy, dead, clutch)
  -- left-foot braking (drift mode): in a slide with the throttle held, the brake pedal is kept from the game (its
  -- brake would end the slide) and slows the car gently instead, against the way it travels: the same on every car.
  -- The brake alone, the throttle lifted, is the game's own
  local lf = false
  if cfg.left_foot_brake > 0 and not S.bike and not cfg.race and not busy and not dead and not S.noPush and
     S.onWheels and not S.reversing and brake > 0.05 and not broken["PAD::DISABLE_CONTROL_ACTION"] and
     not broken["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] then
    local slide = math.deg(math.acos(clamp(S.slipCos, -1, 1)))
    if S.lfb then
      lf = throttle > LF_THROTTLE_STAY and speed > LF_SPEED_STAY and slide > LF_ANGLE_STAY
    else
      lf = throttle > LF_THROTTLE and speed > LF_SPEED and slide > LF_ANGLE
    end
  end
  if lf then
    try("PAD::DISABLE_CONTROL_ACTION", 0, INPUT_BRAKE, true)
    local v = math.sqrt(S.vx * S.vx + S.vy * S.vy)
    if v > 1 and S.heading then
      local dv = math.min(cfg.left_foot_brake * brake * dt, PUSH_MOST)
      local fx, fy = math.cos(S.heading), math.sin(S.heading)
      local ux, uy = S.vx / v, S.vy / v
      pushXY(car, -dv * (ux * fy - uy * fx), -dv * (ux * fx + uy * fy))
      S.lfFrom, S.lfDv, S.lfDt = speed, dv, dt
    end
  end
  S.lfb = lf

  -- Brake strength (his ask, Dec 21 12:03 PM): the game's foot brake, made stronger or weaker by a push along the
  -- way the car travels, in proportion to the pedal. GTA VI gives a mod no brake force to set, so this is the same
  -- kind of push as left-foot braking's; HAND.BRAKE is about what the game's brake does at the full pedal.
  -- (a keyboard's brake has no pedal to read, and pedals() only looks at it standing: pressed is the full pedal)
  local pedal = brake
  if cfg.brake_strength ~= 1 and pedal < 0.05 and speed > 2 and not S.reversing and not lf and
     try("PAD::IS_CONTROL_PRESSED", 0, INPUT_BRAKE) == true then
    pedal = 1
  end
  if cfg.brake_strength ~= 1 and not lf and not busy and not dead and not S.noPush and S.onWheels and
     not S.reversing and pedal > 0.05 and speed > 2 and not broken["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] then
    local v = math.sqrt(S.vx * S.vx + S.vy * S.vy)
    if v > 1 and S.heading then
      local dv = (cfg.brake_strength - 1) * HAND.BRAKE * pedal * dt
      local fx, fy = math.cos(S.heading), math.sin(S.heading)
      local ux, uy = S.vx / v, S.vy / v
      pushXY(car, -dv * (ux * fy - uy * fx), -dv * (ux * fx + uy * fy))
    end
  end

  -- the handbrake assist (drift mode): with the steering over, the car is turned in a little more while the
  -- handbrake first bites (less the further it already slides); let go with the throttle in, a short kick
  local hb = false
  if cfg.handbrake_assist and not S.bike and not cfg.race and not busy and (speed > HB_SPEED or S.hbHeld) then
    hb = handbrakeHeld()
    if hb and not S.hbSaid then
      S.hbSaid = true  -- (once a load, for the log: here the game does say when the handbrake is on)
      vh.log(TAG .. ": the handbrake is on (the game's own control says so): its drift assist works here")
    end
  end
  if hb then
    if not S.hbHeld then S.hbSince = now end
    local lx = pad and type(pad.lx) == "number" and pad.lx or 0
    local since = now - S.hbSince
    if since < HB_MS and S.onWheels and not S.reversing and speed > HB_SPEED and math.abs(lx) > 0.2 then
      local slide = math.deg(math.acos(clamp(S.slipCos, -1, 1)))
      twist(car, (lx < 0 and 1 or -1) * HB_PUSH * math.min(1, math.abs(lx)) * (1 - since / HB_MS) *
        clamp((35 - slide) / 20, 0, 1) * dt)
    end
    HAND.hbCarry(car, speed, dt)
  else
    S.hbAngle, S.hbSpeed = nil, nil
  end
  if not hb and S.hbHeld and S.hbSince then
    if now - S.hbSince >= 150 and speed > HB_SPEED and throttle > 0.5 and not clutch and not dead and
       now >= S.kickUntil then
      S.kickUntil, S.kickMs, S.kickPower = now + HB_KICK_MS, HB_KICK_MS, HB_KICK
    end
    S.hbSince = nil
  end
  S.hbHeld = hb
end

-- The shift buttons can't be kept from the game: the pad shifted a few times and none of it was kept, or (MISSING)
-- there is no SDL3 to keep it in. That is a PlayStation controller that VODKA doesn't read through SDL3. Said on the
-- screen once, since every shift also does what its button does in the game until it is set.
function HAND.padLost(missing)
  if (S.padShifts or 0) < 4 or S.buttonsReach ~= nil then return end
  S.buttonsReach = false
  C.note("PlayStation controller under VODKA: SDL3 is required (see the README)")
  local how = missing and "doesn't read this pad through SDL3" or "reads this pad some other way"
  vh.log(TAG .. ": the game " .. how .. ", so every shift also does what its button does in the game. For a " ..
    "PlayStation controller under VODKA SDL3 is required: install it in VODKA's launcher (System > Runtimes), set " ..
    "Controls > Controller > PlayStation controller input to SDL, and start the game again")
end

local function gearbox(now, dt, car, pad, speed)
  local busy = C.viceMenu or C.menuOpen or C.menuDrain or C.phoneOpen() or S.aside ~= nil
  local up = pad and cfg.pad_up ~= "" and pad[cfg.pad_up] == true and not C.navKey(cfg.pad_up) or false
  local down = pad and cfg.pad_down ~= "" and pad[cfg.pad_down] == true and not C.navKey(cfg.pad_down) or false
  local clutch = clutchHeld(pad, busy)
  pushCheck(car, speed, dt, now)
  HAND.restTick(now, pad, speed, busy, clutch)
  if not busy and not S.rest then
    if up and not S.padUp and not down then S.wantUp = true end
    if down and not S.padDown and not up then S.wantDown = true end
    if cfg.block_buttons and ((up and not S.padUp) or (down and not S.padDown)) then
      S.padShifts = (S.padShifts or 0) + 1
      -- (the plugin looks for the pad's SDL3 for two minutes after a start)
      if C.plugin and not C.hooked and not C.leftover and now - C.loadedAt > 130000 then HAND.padLost(true) end
    end
  end
  HAND.giveTick(now, up, down, pad, speed, busy or S.rest, clutch)
  S.padUp, S.padDown = up, down
  if S.armKey then
    -- just got into a standing car, with a key to turn: the engine is off until it is turned. Not a dead one's:
    -- there is nothing for the key to start (HAND.engineDead)
    S.armKey = false
    if HAND.keyed(pad) and speed < 2 then
      local dead = HAND.engineDead(car)
      if dead then
        HAND.keySay("got into a standing car: %s: no key to turn, its engine is the game's", dead)
      else
        S.stalled, S.keyOff, S.keyWait = true, true, nil
      end
    end
  end
  -- a bike whose engine waits for its kick: the bikes' half has the engine, the gears only know it is off. Kicked
  -- over, it is in first or second, or it would stall again as it stands
  local kicking = S.bike and C.kickWaiting(car)
  if S.kicking and not kicking and S.gear > 2 then S.gear, S.limiting, S.limCap = 1, false, nil end
  S.kicking = kicking
  if HAND.nativeOn(now) then
    S.neutral, S.stood = false, nil  -- (the game's own gearbox has none)
    return HAND.nativeTick(now, dt, car, pad, speed, busy)
  end
  if HAND.NATIVE.live then HAND.NATIVE.live, S.wantBest = false, true end  -- back on the mod's own gears
  S.holdGear = 0
  if S.n ~= S.simN and S.simN then S.n = S.simN S.gear = clamp(S.gear, 1, S.n) end
  if S.wantBest then S.gear, S.wantBest, S.limiting, S.limCap, S.neutral = bestGear(speed), false, false, nil, false end
  -- how long the car has stood, for Neutral: counted in frames, so that one that comes late isn't a wait
  if cfg.neutral and HAND.neutralOn() then
    S.stood = speed < HAND.N.IN and (S.stood or 0) + math.min(dt, 0.033) * 1000 or nil
  elseif S.neutral or S.stood then
    S.neutral, S.stood = false, nil  -- (switched off in the menu while in it: first)
  end
  if S.wantUp then shiftUp(now, clutch) end
  if S.wantDown then shiftDown(now, clutch) end
  S.wantUp, S.wantDown = false, false
  if S.neutral then clutch = true end  -- out of gear for as long as it is selected

  local g, n = S.gear, S.n
  local top = S.tops[g]
  local throttle, brake = pedals(pad, speed)
  S.throttle = throttle
  -- the clutch let out with the revs above the wheels': a kick, harder the further apart they were
  if S.clutchIn and not clutch and not busy and cfg.clutch_kick > 0 then
    local gap = S.rpm - clamp(speed / top, IDLE, 1)
    if gap > 0.1 then S.kickUntil, S.kickMs, S.kickPower = now + KICK_MS, KICK_MS, 1 + cfg.clutch_kick * gap end
  end
  S.clutchIn = clutch
  local wasLimiting = S.limiting
  local road = speed / top
  local x = road

  -- the stall, where the bog ends: a gear far too high for a car that is almost standing, the clutch out. The engine
  -- comes back in first or second, with the clutch in, in reverse, or rolling fast enough for the gear, after a
  -- moment's cranking
  local keyed = HAND.keyed(pad)
  HAND.keyOffTick(now, car, pad, busy, speed, throttle, brake)
  if S.kicking then
    S.stalled, S.stallSince, S.crankUntil, S.kickUntil, S.shock = false, nil, nil, 0, nil
  elseif S.stalled and keyed then
    HAND.keyTick(now, dt, car, pad, busy, speed, throttle, g <= 2 or clutch or S.reversing or road >= RESTART_X)
  elseif S.engineCut then
    S.stalled, S.keyOff, S.crankUntil = false, false, nil
    HAND.engine(car, true)  -- the ignition switched off, or the pad gone, with the engine off
  elseif not (cfg.stall and cfg.lug) then
    S.stalled, S.keyOff, S.stallSince, S.crankUntil = false, false, nil, nil
  elseif S.stalled then
    if g <= 2 or clutch or S.reversing or road >= RESTART_X then
      S.crankUntil = S.crankUntil or now + CRANK_MS
      if now >= S.crankUntil then S.stalled, S.keyOff, S.crankUntil = false, false, nil end
    else
      S.crankUntil = nil
    end
  elseif g >= 3 and road < STALL_X and not clutch and not S.reversing and S.onWheels then
    S.stallSince = S.stallSince or now
    if now - S.stallSince >= STALL_MS then
      S.stalled, S.stallSince, S.kickUntil, S.shock, S.keyWait = true, nil, 0, nil, nil
      -- (a bike is kicked over again; with the kickstart off it cranks by itself, as below)
      if S.bike and C.kickAgain(car, now) then S.stalled, S.kicking = false, true end
      HAND.pulse(220, 200)
      if keyed then HAND.engine(car, false) end
      HAND.keySay("stalled in gear %d at %.0f km/h (throttle %.0f %%)%s", g, speed * 3.6, throttle * 100,
        S.keyStartedAt and now - S.keyStartedAt < 5000 and
        string.format(", %.1f s after the key's start", (now - S.keyStartedAt) / 1000) or "")
    end
  else
    S.stallSince = nil
  end
  HAND.keyHold(now, car)
  local dead = S.stalled or S.kicking

  -- launch control: standing in first with the brake and the throttle down, the revs hold and the car with them;
  -- the brake let go, it goes with more power, fading out. Not on the starter: after the key's turn the mod's own
  -- engine counts as running at once, but the game's is still being started (KEY_STARTER), and a launch armed and
  -- let go in that time spent its power on an engine that wasn't running yet (the review of Dec 24).
  local launch = false
  local starting = S.starterUntil ~= nil and now < S.starterUntil
  if cfg.launch_control and g == 1 and not clutch and not busy and not dead and not starting and S.onWheels and
     not S.reversing and throttle > 0.8 then
    if S.launchArmed then
      if brake < 0.2 then
        S.launchArmed, S.launchSince = false, nil
        if cfg.launch_boost > 1 then
          S.kickUntil, S.kickMs, S.kickPower = now + LAUNCH_MS, LAUNCH_MS, cfg.launch_boost
        end
      elseif speed > 2 then
        S.launchArmed, S.launchSince = false, nil
      else
        launch = true
      end
    elseif speed < 1 and brake > 0.5 and throttle > 0.9 then
      S.launchSince = S.launchSince or now
      if now - S.launchSince >= LAUNCH_ARM_MS then
        S.launchArmed, launch = true, true
        HAND.pulse(80, 180)
      end
    else
      S.launchSince = nil
    end
  else
    S.launchArmed, S.launchSince = false, nil
  end
  S.launching = launch
  -- sliding with the throttle in, the wheels turn faster than the car moves: the revs run ahead of the road speed
  local spin = 1
  if S.onWheels and not S.reversing then spin = 1 + 1.5 * throttle * clamp(1 - S.slipCos, 0, 0.3) end
  x = x * spin

  -- how quickly this car really speeds up in a good gear, for the bog
  local a = S.prevSpeed and (speed - S.prevSpeed) / dt or 0
  S.prevSpeed = speed
  S.accS = S.accS + (a - S.accS) * math.min(1, dt * 8)
  if throttle > 0.8 and S.onWheels and not S.reversing and x > 0.4 and x < 0.97 and now >= S.cutUntil and
     not clutch and now >= S.kickUntil then
    S.accRef = math.max(S.accRef * (1 - 0.05 * dt), math.min(S.accS, 20))
  end

  -- the cap: the limiter, then a downshift's braking, the bog, the shift's gap; the clutch, a dead engine and
  -- launch control's hold over all
  local cap
  local free = S.reversing or (speed < 1.0 and brake > 0.2 and throttle < 0.1)
  if not free then
    if g < n then
      -- in a slide the limiter only sounds sooner: its cap stays at the gear's top speed, so the wheels keep spinning.
      -- In race mode wheelspin that reaches it gains no more speed (but isn't braked either).
      local limit = top
      if cfg.race and spin > 1 then limit = math.max(top / spin, math.min(speed, top)) end
      if not S.limCap or limit >= S.limCap then
        S.limCap = limit
      else
        S.limCap = math.max(limit, math.min(S.limCap, speed + 0.5) - cfg.downshift_braking * dt)
      end
      cap = S.limCap
    else
      S.limCap = nil
    end
    if S.onWheels then
      local p = pull(x, g)
      if p < 0.999 and throttle > 0.05 then
        cap = math.min(cap or math.huge, speed + math.max(0.3, p * S.accRef) * dt * 1.5)
      end
      if now < S.cutUntil then cap = math.min(cap or math.huge, math.max(speed, S.shiftSpeed)) end
    end
  else
    S.limCap = nil
  end
  -- out of gear: no drive either way. The game's own drive still pushes while the throttle is in, so the cap comes
  -- down as a coasting car slows (rolling and air), from where it was: the speed follows it
  if S.neutral and throttle < 0.05 and brake < 0.05 then
    -- Neutral with both pedals out: nothing drives, so there is nothing to hold. The car rolls down a hill and gives
    -- way to a push (with the brake in, the cap keeps the game from backing the car up on it)
    S.coastCap, cap = nil, nil
  elseif clutch then
    S.coastCap = math.min(S.coastCap or speed, speed) - (0.25 + 0.0025 * speed ^ 1.5) * dt
    cap = S.coastCap
  elseif dead and not free and not (brake > 0.2 and throttle < 0.1) then
    -- a dead engine in gear: no drive, and it drags the car to a stop (the brake alone is left to the game: it
    -- is also how the car is put into reverse)
    S.coastCap = math.min(S.coastCap or speed, speed) - STALL_DRAG * dt
    cap = S.coastCap
  else
    S.coastCap = nil
  end
  if launch then cap = 0.05 end
  if cap then cap = math.max(cap, 0.05) end
  S.limiting = g < n and x >= 0.995 and not dead
  if clutch then S.limiting = throttle > 0.3 and S.rpm >= (wasLimiting and 0.9 or 0.95) and not dead end

  -- engine braking off the throttle (most in a low gear near its top, none in a deep slide), and an unmatched
  -- downshift's jolt: small pushes against the car, along its nose
  if S.shock and now >= S.shock.till then S.shock = nil end
  if S.onWheels and not clutch and not dead and not S.reversing and speed > 3 and not S.noPush then
    local grip = clamp((S.slipCos - 0.5) / 0.4, 0, 1)
    local slow = 0
    if cfg.engine_braking > 0 and throttle < 0.05 then
      local share = n > 1 and (n - g) / (n - 1) * 0.8 + 0.2 or 1
      slow = cfg.engine_braking * share * clamp(road, 0, 1) * grip * dt
      if brake < 0.05 and not S.shock and slow > 0 then S.ebFrom, S.ebDv, S.ebDt = speed, slow, dt end
    end
    if S.shock and now >= S.shock.from then slow = slow + S.shock.dv * grip * dt * 1000 / SHOCK_MS end
    push(car, -slow)
  end

  HAND.assists(now, dt, car, pad, speed, throttle, brake, busy, dead, clutch)
  sendState(now, cap, HAND.hideNow(busy))

  -- a short gear pulls harder than the game's automatic would here (that one keeps about 65 % of its range); race
  -- mode leaves the game's own pull
  local boost = 1
  if cfg.low_gear_torque > 1 and not free and not cfg.race then
    boost = clamp(clamp(speed / 0.65, S.tops[1], S.vmax) / top, 1, cfg.low_gear_torque)
  end
  local kick = 1
  if now < S.kickUntil and not clutch then
    kick = 1 + (S.kickPower - 1) * (S.kickUntil - now) / (S.kickMs or KICK_MS)
  end
  if dead then boost, kick = 1, 1 end
  local power = math.min(5, cfg.power * boost * kick)
  if power > 1.001 or S.powered then
    -- (the game's own power exactly, once the extra is gone: not the last hair of a fading kick, for good)
    try("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", car, power > 1.001 and power or 1.0)
    S.powered = power > 1.001
  end

  -- without the plugin: the backup limiter, if asked for
  if C.plugin == false and cfg.hard_limiter and g < n and S.onWheels and not S.reversing and S.slipCos > 0.95 and
     speed > top * 1.04 and not clutch then
    local hold = speed <= top * 1.12 and top * 1.02 or math.max(top, speed - 20.0 * dt)
    try("VEHICLE::SET_VEHICLE_FORWARD_SPEED", car, hold, false)
    if not S.backstopSaid then
      S.backstopSaid = true
      vh.log(string.format("%s: the backup limiter held gear %d at %.0f km/h", TAG, g, top * 3.6))
    end
  end

  -- the rev needle
  local target
  if dead then
    target = S.crankUntil and 0.07 + 0.02 * math.sin(now / 18) or 0  -- still, or turning over on the starter
  elseif clutch then
    target = IDLE + (1 - IDLE) * throttle  -- out of gear: the throttle alone
  elseif launch then
    target = LAUNCH_REVS + 0.02 * math.sin(now / 30)
  elseif S.reversing then
    target = clamp(speed / (S.tops[1] * 0.6), IDLE, 1)
  else
    target = math.max(IDLE, math.min(x, 1.0))
    local slip = SLIP[g] or 0.08
    if throttle > 0.05 and x < slip + 0.15 and S.onWheels then
      target = math.max(target, IDLE + (slip + 0.15 - IDLE) * throttle)
    end
    -- (in the air the engine runs free; in a wheelie the back wheel still drives, and the revs are the road's)
    if not S.onWheels and not C.wheelie and throttle > 0.05 then target = math.max(target, 0.85 * throttle) end
  end
  if S.limiting then target = 0.965 + 0.035 * math.sin(now / 25) end
  local rate = clutch and (target > S.rpm and 5 or 2.5) or 14  -- out of gear the engine revs up and down freely
  if dead then
    rate = 6
  elseif now < S.blipUntil and not clutch then  -- a rev-matched downshift: the needle flicks up past the new revs
    target, rate = math.min(1, target + BLIP), 30
  end
  S.rpm = S.rpm + (target - S.rpm) * math.min(1, dt * rate)
end

-- ---- the limiter's buzz -------------------------------------------------------------------------------------------

-- The pad's rumble: one held rumble, not pulses. NEAR: the needle has reached the shift point (where the gear
-- panel's bar blinks) with the throttle in and a gear left to go up to. ON: on the limiter with the throttle in.
-- While either holds the pad rumbles without a break, and it stops with the shift (or as the revs fall). The game
-- shakes the pad itself all the time (the road, the engine) and each of its shakes takes the place of the mod's:
-- one long shake was gone within a frame or two (barely felt), and one every 100 ms came through as pulses. So the
-- mod asks again on every frame, each time for a short while, and the pad never gets to stop in between. The
-- number is buzz_peak at the top of the "Rumble" slider (buzz_strength 3) and less below: 180 is the heavy
-- motor in the pad's left grip, and 255 landed on the light one.
-- With the slider at the top both sides shake: the game takes one number at a time and each number is one motor, so
-- the two are asked for in turn, one a tick, and neither has time to stop. His word (Dec 21, 2:26 AM): "I personally
-- don't think the rumble is strong enough. Maybe if everything was vibrating at the same time". HAND.BUZZ_LIGHT = nil
-- is the heavy motor alone again.
HAND.BUZZ_LIGHT = 255
-- One short rumble (a stall, the key, a downshift), N at the top of the slider
function HAND.pulse(ms, n)
  local share = SET.rumble()
  if share > 0 then try("PAD::SET_CONTROL_SHAKE", 0, ms, math.max(1, math.floor(n * share + 0.5))) end
end
function HAND.buzz()
  S.buzzTurn = not S.buzzTurn
  if HAND.BUZZ_LIGHT and cfg.buzz_strength >= 3 and S.buzzTurn then return HAND.BUZZ_LIGHT end
  return clamp(math.floor(cfg.buzz_peak * cfg.buzz_strength / 3 + 0.5), 1, 255)
end
local BUZZ_MS, BUZZ_LINGER = 250, 150
local function limiterBuzz(now, near, on)
  if cfg.limiter_buzz and (near or on) then
    S.buzzing, S.buzzOff, S.buzzGear = true, nil, S.gear
    try("PAD::SET_CONTROL_SHAKE", 0, BUZZ_MS, HAND.buzz())
  elseif S.buzzing then
    -- a shift or falling revs stop it at once; a flicker of the limiter doesn't make a gap
    S.buzzOff = S.buzzOff or now
    if not cfg.limiter_buzz or S.buzzGear ~= S.gear or S.rpm < 0.9 or now - S.buzzOff >= BUZZ_LINGER then
      buzzStop()
    else
      try("PAD::SET_CONTROL_SHAKE", 0, BUZZ_MS, HAND.buzz())
    end
  end
end

-- ---- standing aside: a shop, a garage ------------------------------------------------------------------------------
-- In a repair, paint or mod shop the game takes the car, shows its own menu and wants Circle to back out. The mod
-- can't ask the game "is this a shop", so it goes by what it can see: the car stands still inside a building, or the
-- screen faded to black and the car hasn't driven off since. Then the mod stands aside: the game's own camera, no
-- gear panel, no shifting, and the shift buttons are the game's again; the car drives on the game's own gears
-- meanwhile. It comes back when the car drives off.
local ASIDE_STILL_MS = 700  -- standing this long inside a building
local ASIDE_FADE_MS = 4000  -- or standing within this long of a fade
local ASIDE_GO = 2.5        -- m/s: driving again (or half that, with the throttle in)
local AFTER_FADE = "standing after a fade"
-- The pop-up before one of the game's races and the screen after it: the car stands and the game shows it, or something
-- else, with a camera of its own. The mod is back as soon as the player's camera is.
local GAME_SCREEN = "standing, with a camera of the game's own on the screen"
-- (Believed only once the game has said that the player's camera shows.)
local function gameScreen(now)
  if now - (S.screenAt or -1e9) >= 200 then
    local shows = try("CAM::IS_GAMEPLAY_CAM_RENDERING")
    S.screenAt, S.screen, S.screenKnown = now, shows == false, S.screenKnown or shows == true
  end
  return S.screenKnown and S.screen
end
-- The map or the pause menu asked for (C.asked) and the car hasn't moved a metre since: the screen is taken to be up,
-- until the car moves. A game that holds the mod's frames under it (C.stale, C.paused) says itself when it is gone.
-- His word, Dec 27: "I also don't think square works in the map".
local GAME_MAP = "the map or the pause menu asked for, and the car hasn't moved since"
function HAND.mapUp(now, pos)
  if C.stale then S.map = nil end
  if not pos then return false end
  if C.asked and not S.map then S.map = {at = now, x = pos.x, y = pos.y} end
  local from = S.map
  if not from then return false end
  if (pos.x - from.x) ^ 2 + (pos.y - from.y) ^ 2 > 1 then S.map = nil return false end
  return now - from.at >= 500
end
local function standAside(now, car, speed, pad, pos)
  local map = HAND.mapUp(now, pos)
  if not S.screenKnown then gameScreen(now) end
  if S.faded then S.fadedAt = now end
  if speed < 0.5 then S.stoodSince = S.stoodSince or now else S.stoodSince = nil end
  local throttle = pad and type(pad.rt) == "number" and pad.rt or 0
  if S.aside == GAME_SCREEN or S.aside == GAME_MAP then
    if not S.faded and not map and not gameScreen(now) then
      vh.log(TAG .. ": the game's screen is gone: the mod is back")
      S.aside, S.camWait, S.wantBest = nil, nil, true
    end
    return
  end
  if S.aside then
    -- Back once the car drives off; after a fade alone (a respawn in a race puts the car back standing, behind a
    -- fade), as soon as the throttle goes in. In the gear for its speed: first, from a standstill.
    if not S.faded and (speed > ASIDE_GO or (speed > ASIDE_GO / 2 and throttle > 0.3) or
                        (S.aside == AFTER_FADE and throttle > 0.3)) then
      vh.log(TAG .. ": driving again: the mod is back")
      S.aside, S.fadedAt, S.camWait, S.wantBest = nil, nil, nil, true
    end
    return
  end
  if not S.stoodSince and not map then return end
  local stood = S.stoodSince and now - S.stoodSince or 0
  if stood >= ASIDE_STILL_MS and (not S.insideAt or now - S.insideAt >= 500) then
    local i = try("INTERIOR::GET_INTERIOR_FROM_ENTITY", car)
    S.inside, S.insideAt = type(i) == "number" and i ~= 0, now
  end
  local why = map and GAME_MAP or stood >= ASIDE_STILL_MS and S.inside and "standing inside a building" or
              (S.fadedAt and now - S.fadedAt <= ASIDE_FADE_MS and stood >= 300 and AFTER_FADE) or
              (stood >= 300 and not C.locked and gameScreen(now) and GAME_SCREEN)
  if why then
    S.aside = why
    local own = why == GAME_SCREEN or why == GAME_MAP
    vh.log(TAG .. ": " .. why .. (own and ": the mod stands aside until it is gone" or
      " (a shop, a garage): the mod stands aside until the car drives off"))
  end
end

local RESPAWN_FAR = 6                  -- m, further than this beyond what the car's speed explains
local RESPAWN_TURN = math.rad(50)      -- or turned this far in one tick, standing
local RESPAWN_SETTLE_MS = 400
-- With the drift camera on, a weapon left out at the wheel is put away (put_gun_away): after HAND.GUN_MS, or
-- HAND.GUN_USED_MS from when it was last aimed or fired, so never in the middle of a shot. Taken out again, it is put
-- away again. Where the drift camera isn't showing yet, it goes first and the camera waits for it (S.gunHold, at most
-- HAND.GUN_HOLD_MS). And while a weapon is out, the game gets L1 even where that is the clutch (S.gunOut): L1 is how
-- the player puts it away, and the clutch kept it from the game. A weapon the game won't put away is asked for three
-- times, then left alone until it is put away or the car changes.
-- (Here, not a local function: the file is at Lua's limit of 200 locals.)
HAND.GUN_MS, HAND.GUN_USED_MS, HAND.GUN_HOLD_MS = 500, 1500, 2500
HAND.HOLSTER = "INPUT_TOGGLE_HOLSTER"  -- the control pressed for an L1 tap
HAND.L1_NAMES = {"INPUT_TOGGLE_HOLSTER", "INPUT_OPEN_WHEEL_MENU", "INPUT_SELECT_WEAPON", "INPUT_VEH_AIM",
  "INPUT_VEH_ATTACK", "INPUT_VEH_PASSENGER_AIM", "INPUT_VEH_SELECT_NEXT_WEAPON", "INPUT_VEH_SELECT_PREV_WEAPON"}
-- Every tick: the simulated tap (S.gunTap ticks of it left), and, for the log, which controls the game says are
-- pressed while the player holds L1 with a weapon out.
function HAND.gunKeys()
  if (S.gunTap or 0) > 0 then
    S.gunTap = S.gunTap - 1
    local ok = try("PAD::SET_CONTROL_VALUE_NEXT_FRAME", 0, vh.joaat(HAND.HOLSTER), 1.0)
    if S.gunTap == 0 then
      vh.log(string.format("%s: tapped L1 for the player (the game took it: %s)", TAG, tostring(ok)))
    end
  end
end
function HAND.gun(me, now, pad)
  HAND.gunTick(me, now, pad)
  if C.plugin == nil then return end  -- (whether the camera can is not known yet: a moment after a load)
  if HAND.gunMay() then  -- (the weapon is his to keep out: L1 takes it out and puts it away, as the game has it)
    S.gunAt, S.gunHold, S.gunHeldAt, S.gunTap, S.gunTries = nil, nil, nil, nil, 0
    return
  end
  if not (cfg.put_gun_away and cfg.drift_cam and S.class == "car") or S.phoneAside then
    S.gunAt, S.gunOut, S.gunHold, S.gunHeldAt, S.gunTap = nil, nil, nil, nil, nil
    return
  end
  HAND.gunKeys()
  if S.gunCar ~= S.car then S.gunLook = nil end  -- (a car just got into: looked at before the camera starts)
  if now - (S.gunLook or -10000) < 200 then return end
  S.gunLook = now
  if S.gunCar ~= S.car then S.gunCar, S.gunAt, S.gunTries, S.gunSaid, S.gunHeldAt = S.car, nil, 0, nil, nil end
  local out, held, bare, holstered, thing = C.weapon(me)
  local said = string.format("%08X %s %s", held, tostring(holstered), tostring(thing))
  if said ~= S.gunSaid then  -- (what the game says, in each car and each time it changes: for the log)
    S.gunSaid = said
    vh.log(string.format("%s: at the wheel: weapon in the hand %08X (bare hands %08X), holstered %s, a weapon " ..
      "object in the hand %s", TAG, held, bare, tostring(holstered), tostring(thing)))
  end
  if not out then
    if S.gunAt and S.gunTries > 0 then vh.log(TAG .. ": the weapon left out is put away") end
    S.gunAt, S.gunTries, S.gunOut, S.gunHold, S.gunHeldAt, S.gunTap = nil, 0, nil, nil, nil, nil
    return
  end
  S.gunOut = true
  local showing = S.one
  if not showing and not S.gunHeldAt then
    S.gunHeldAt = now
    vh.log(TAG .. ": a weapon is out: the drift camera waits until it is put away")
  end
  S.gunHold = S.gunHeldAt ~= nil and now - S.gunHeldAt < HAND.GUN_HOLD_MS
  if S.gunTries >= 3 then return end
  local player = try("PLAYER::GET_PLAYER_INDEX")
  -- (the game may call a weapon merely held at the wheel "aimed": with a pad, it is aimed only with L1 or R1 held)
  local aimed = player and try("PLAYER::IS_PLAYER_FREE_AIMING", player) == true or false
  if try("PED::IS_PED_SHOOTING", me) == true or (aimed and (not pad or pad.lb == true or pad.rb == true)) then
    S.gunAt = now + HAND.GUN_USED_MS - HAND.GUN_MS
    return
  end
  if not S.gunAt then S.gunAt = now return end
  if now - S.gunAt < (S.gunTries == 0 and not showing and 0 or HAND.GUN_MS) then return end
  -- three ways to put it away, each tried if the one before did nothing: bare hands chosen, an L1 tap, and the weapons
  -- hidden, as on a horse
  if S.gunTries == 1 then
    S.gunTap = 3
  else
    try("WEAPON::SET_CURRENT_PED_WEAPON", me, bare, true, 0, false, false, 0)
    if S.gunTries == 2 then try("WEAPON::_HIDE_PED_WEAPONS", me, 2, true) end
  end
  S.gunAt, S.gunTries = now, S.gunTries + 1
  vh.log(string.format("%s: asked the game to put the weapon away (%08X), try %d (aimed, it says: %s)", TAG, out,
    S.gunTries, tostring(aimed)))
  if S.gunTries == 3 then
    vh.log(string.format("%s: the game keeps the weapon out (%08X): it is left alone", TAG, out))
  end
end

-- The spawn point (his idea, Dec 21, 11:32 AM, like Skate's): L1 + D-pad down held for a second keeps where the car
-- is (its place, the way it faces and leans, its speed and its gear); L1 + D-pad up held half a second puts it back
-- there, as it was, to try a drift line again and again. With spawn_fix (the menu's "Fix car on respawn") the car is
-- repaired each time. While L1 and an arrow are held the game doesn't get the pad's buttons (D-pad up is the phone)
-- and L1 isn't taken for the game's wheel. The camera is put behind the car with a cut, the way a look is: no other
-- camera, no change of kind.
HAND.SPAWN_SET_MS, HAND.SPAWN_GO_MS = 1000, 500
HAND.BRAKE = 9  -- m/s per second: about what the game's foot brake does at the full pedal (for Brake strength)
-- From the moment L1 is down, D-pad up and down are kept from the game by the plugin (vh.block_input comes a frame
-- late: in his game, Dec 21 11:45 AM, the phone opened on L1 + up). So: L1 first, then the arrow.
HAND.SPAWN_HIDE = (1 << SDL_BUTTON.up) | (1 << SDL_BUTTON.down)
function HAND.spawnOn() return cfg.spawn_point and not C.locked end  -- (not with a rally stage on)
function HAND.spawnHeld(pad)
  return HAND.spawnOn() and pad ~= nil and pad.lb == true and (pad.up == true or pad.down == true) and not C.nav
end
-- The ground at a spawn point far off (the review's point 2, Dec 24). The game keeps the ground's shape loaded only
-- round the player, so a car put down across the map could be on nothing for a moment and fall through. So the
-- ground there is asked for, and for a quarter of a second after the car is put down the game is asked whether the
-- ground round it is loaded. Told that it isn't, the car is kept at the spot, standing, until it is: then it is put
-- down afresh, as it was there, with its speed. A spawn point near by (the use it was made for: a drift line again
-- and again) has its ground loaded, and nothing waits: the car arrives exactly as before.
-- None of these calls is proven in his game, so: what the game says of the ground is believed only once it has said
-- "loaded" where the car was driving (proved); the wait ends by itself after WAIT_MS, and after one such wait the
-- spawn point no longer waits in this run (off); a call that fails is "nothing told", and the car arrives at once.
-- Nothing of this is asked on a frame without a respawn.
HAND.SPAWN = {WATCH_MS = 250, WAIT_MS = 5000, FRAME_MS = 100, STILL = {x = 0, y = 0, z = 0}}

-- the car put at the spawn point SP, moving as VEL says; what the mod knows of its motion starts again from there
-- (not taken for the game's own respawn, nor for a push that went wrong)
function HAND.spawnPut(car, sp, vel)
  try("ENTITY::SET_ENTITY_COORDS", car, sp.pos, false, false, false, false, -1.0)
  try("ENTITY::SET_ENTITY_ROTATION", car, sp.rot, 2, true)
  try("ENTITY::SET_ENTITY_VELOCITY", car, vel)
  try("ENTITY::SET_ENTITY_ANGULAR_VELOCITY", car, {x = 0, y = 0, z = 0})
  S.prevPos, S.respawnAt, S.pushed, S.twisted, S.prevSpeed = nil, nil, nil, false, nil
  S.vx, S.vy, S.tvx, S.tvy = vel.x, vel.y, vel.x, vel.y
  S.heading, S.prevNose, S.noseRate = nil, nil, 0
  S.stallSince = nil  -- (and no stall is counted for a car kept standing in a high gear)
end

-- the car arrives at the spawn point as it was there: its speed, its gear, its engine, the camera behind it
function HAND.spawnArrive(car, sp)
  HAND.spawnPut(car, sp, sp.vel)
  local gear = math.tointeger(tonumber(sp.gear))
  if gear and gear >= 1 and gear <= (S.n or gear) then S.gear = gear end
  S.neutral, S.stood = false, nil  -- (gone back to from Neutral: in gear, as the gear says)
  -- its engine running, as it was there: a stall on the way (the ignition has it off) isn't brought along, or
  -- every try at the line after one would start at speed with a dead engine and the key to turn
  if S.stalled and not sp.off then
    S.stalled, S.keyOff, S.crankUntil = false, false, nil
    if S.engineCut then HAND.engine(car, true) end
  end
  -- the camera: behind the car at once, its swing and hold started afresh (the plugin's begin anew with them)
  S.swing, S.easedAim, S.holdAt, S.holdT = nil, nil, nil, nil
  scoreReset()
end

-- a frame of the watch, or of the wait, after the car was put down (W = S.spawnWait)
function HAND.spawnWaitTick(car, now, W)
  local G = HAND.SPAWN
  if W.car ~= car then S.spawnWait = nil return end
  W.ms, W.at = W.ms + math.min(now - W.at, G.FRAME_MS), now  -- (a frame the loading held up isn't counted whole)
  local there = try("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY", car)
  if not W.held then
    if there ~= false then
      if W.ms >= G.WATCH_MS then S.spawnWait = nil end
      return
    end
    W.held, W.ms = true, 0
    C.note("Spawn point: waiting for the map to load there")
    vh.log(TAG .. ": the ground at the spawn point isn't loaded yet: the car is kept there until it is")
  elseif there ~= false or W.ms >= G.WAIT_MS then
    S.spawnWait = nil
    HAND.spawnArrive(car, W.sp)
    if there ~= false then
      vh.log(string.format("%s: the ground at the spawn point is there after %.1f s: the car is let go", TAG,
        W.ms / 1000))
    else
      G.off = true
      vh.log(string.format("%s: the game still says the ground at the spawn point isn't loaded after %.0f s: " ..
        "the car is let go, and the spawn point doesn't wait again in this run", TAG, W.ms / 1000))
    end
    return
  end
  try("STREAMING::REQUEST_COLLISION_AT_COORD", W.sp.pos)
  HAND.spawnPut(car, W.sp, G.STILL)
end

function HAND.spawnTick(car, now)
  if S.spawnWait then HAND.spawnWaitTick(car, now, S.spawnWait) end
  local pad = not C.menuOpen and C.pad() or nil
  local held = HAND.spawnHeld(pad) and (pad.down and "set" or "go") or nil
  S.spawnArm = HAND.spawnOn() and pad ~= nil and pad.lb == true and not C.nav
  if held and HAS.block then vh.block_input("pad") end
  if held ~= S.spawnHold then S.spawnHold, S.spawnSince, S.spawnDone = held, now, false end
  if not held or S.spawnDone then return end
  if now - S.spawnSince < (held == "set" and HAND.SPAWN_SET_MS or HAND.SPAWN_GO_MS) then return end
  S.spawnDone = true
  if held == "set" then
    local pos = try("ENTITY::GET_ENTITY_COORDS", car, true)
    local rot = try("ENTITY::GET_ENTITY_ROTATION", car, 2)
    if not (pos and rot) then return end
    -- (the game has no call for an entity's velocity here: the way the car moves, as worked out each tick, at the
    -- game's own speed)
    local mv, v = math.sqrt(S.vx * S.vx + S.vy * S.vy), S.speed or 0
    local vel = mv > 0.5 and {x = S.vx / mv * v, y = S.vy / mv * v, z = 0} or {x = 0, y = 0, z = 0}
    S.spawn = {pos = pos, rot = rot, vel = vel, gear = S.gear, off = S.stalled == true}
    vh.store.set("spawn", S.spawn)  -- (kept, so a reload of the mod doesn't lose it)
    C.note("Spawn point set: hold L1 + up to come back here")
    return
  end
  if S.spawn == nil then
    -- (store.json is the player's to edit: a point is only taken with every number of it there)
    local kept = vh.store.get("spawn", false)
    local function vec(t)
      return type(t) == "table" and type(t.x) == "number" and type(t.y) == "number" and type(t.z) == "number" and
             t.x == t.x and t.y == t.y and t.z == t.z
    end
    S.spawn = type(kept) == "table" and vec(kept.pos) and vec(kept.rot) and vec(kept.vel) and kept or false
  end
  local sp = S.spawn
  if C.staging then return C.note("Not in a stage: R1 + L3 puts you back on the road") end
  if not sp then return C.note("No spawn point yet: hold L1 + down for a second to set one") end
  if cfg.spawn_fix then
    try("VEHICLE::SET_VEHICLE_FIXED", car)
    try("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", car, 1000.0)
  end
  -- the ground there is asked for; and where the car drives now the game must say the ground is loaded, or what it
  -- says of the ground isn't believed (HAND.SPAWN)
  local G = HAND.SPAWN
  if not G.off and not G.proved and try("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY", car) == true then
    G.proved = true
  end
  try("STREAMING::REQUEST_COLLISION_AT_COORD", sp.pos)
  HAND.spawnArrive(car, sp)
  if G.proved and not G.off then
    S.spawnWait = {car = car, sp = sp, at = now, ms = 0}
    HAND.spawnWaitTick(car, now, S.spawnWait)
  end
end

-- The rally side has put the car on a start line or back on the road, standing: first gear, and nothing of the way it
-- was moving is taken along. Its engine stays as it was. (The gears see a car put far away by themselves; one put
-- back a few metres would have kept its gear, and bogged or stalled in it.)
function C.placed(car)
  if S.car ~= car then return end
  S.prevPos, S.pushed, S.twisted, S.prevSpeed = nil, nil, false, nil
  S.vx, S.vy, S.tvx, S.tvy = 0, 0, 0, 0
  S.heading, S.prevNose, S.noseRate = nil, nil, 0
  S.swing, S.easedAim, S.holdAt, S.holdT = nil, nil, nil, nil
  S.stallSince, S.respawnAt = nil, vh.ticks()
  scoreReset()
end
function C.keyWaiting(car) return S.car == car and S.engineCut == true and not C.kickWaiting(car) end

local function tick(now, dt)
  if C.paused ~= S.paused then
    S.paused = C.paused
    S.map = nil
    if S.paused then release(S.car, true) end  -- the pause menu gets Circle and Square back
  end
  if S.paused then return end
  HAND.IN.want = false  -- (said again below, driving)
  if not cfg.mod_on or C.rival then
    -- the menu's top switch: everything off, the game as it comes (the menu still opens, to turn it on again)
    release(S.car)
    S.spawnWait = nil
    if S.one then camOff() end
    if not S.allOff then
      S.allOff = true
      scoreReset()
      S.aside, S.stoodSince, S.fadedAt, S.prevPos = nil, nil, nil, nil
    end
    S.wantUp, S.wantDown = false, false
    return
  elseif S.allOff then
    S.allOff, S.wantBest, S.camWait = false, true, nil
    S.gunCar = nil  -- (a weapon out is looked at afresh, and put away before the camera starts: HAND.gun)
  end
  local me, car, seated, seat = C.seat()

  if car ~= S.car then
    release(S.car)
    camOff()
    S.car, S.ready, S.camWait, S.spawnWait = car, false, nil, nil
    -- (what the plugin said of the game's gearbox was the last car's: its next word, in a moment, is this one's)
    HAND.NATIVE.ok, HAND.NATIVE.skipUntil = false, now + 150
    S.keyHoldUntil, S.keyStartedAt = nil, nil  -- (the key of the last one)
    S.aside, S.stoodSince, S.fadedAt, S.inside, S.insideAt = nil, nil, nil, false, nil
    scoreReset()
  end
  if not car then
    S.wantUp, S.wantDown, S.afoot = false, false, true
    if now >= (S.takeNext or 0) and cfg.ignition then HAND.takeTick(me, now) end  -- (whose car is he getting into?)
    return
  end

  local driving = seated and
                  (S.ready or try("PED::IS_PED_SITTING_IN_ANY_VEHICLE", me) ~= false)
  if not driving then
    release(car)
    if S.one then camOff() end
    S.ready, S.wantUp, S.wantDown, S.camWait, S.spawnWait = false, false, false, nil, nil
    S.afoot = true  -- (seen out of the driver's seat: the next car he drives is one he got into)
    -- another at the wheel of the car he is getting into: a car taken from its driver (setUp: no key for it)
    if seat ~= nil and seat ~= 0 and seat ~= me then
      S.taken, S.takenAt, S.takenHow = car, now, "at the wheel"
    elseif now >= (S.takeNext or 0) and cfg.ignition then
      HAND.takeTick(me, now)
    end
    scoreReset()
    return
  end
  if S.rev ~= C.rev then
    -- (taken for a car and it is a motorbike: the key lets go of its engine)
    if S.ready then release(car) camOff() S.ready = false end
    S.rev = C.rev
  end
  if not S.ready then setUp(car, me) end
  local manual = S.bike and cfg.manual_bikes or (not S.bike and cfg.manual_cars)  -- (the menu may have changed it)
  if manual and not S.on then S.wantBest = true end
  S.on = manual
  S.driveMs = S.driveMs + dt * 1000
  HAND.spawnTick(car, now)

  -- motion
  local speed = vh.native("ENTITY::GET_ENTITY_SPEED", car) or 0
  if speed ~= speed or speed < 0 then speed = 0 end
  local pos = vh.native("ENTITY::GET_ENTITY_COORDS", car, true)
  local fv = vh.native("ENTITY::GET_ENTITY_FORWARD_VECTOR", car)
  S.speed = speed
  if S.prevPos and pos and fv then
    -- the direction the car moved since the last tick, at the game's own speed: ticks come unevenly, two can see the
    -- same frame (no movement) and one can be late, so the distance only gives the direction
    local mx, my = pos.x - S.prevPos.x, pos.y - S.prevPos.y
    local moved = math.sqrt(mx * mx + my * my)
    local hspeed = math.min(speed, 200)
    if moved > 0.02 and moved < (hspeed + 5) * 0.25 then
      local vx, vy = mx / moved * hspeed, my / moved * hspeed
      S.vx = S.vx + (vx - S.vx) * math.min(1, dt * 8)
      S.vy = S.vy + (vy - S.vy) * math.min(1, dt * 8)
      S.tvx = S.tvx + (vx - S.tvx) * math.min(1, dt * 20)  -- quicker, for the camera (its spring smooths it)
      S.tvy = S.tvy + (vy - S.tvy) * math.min(1, dt * 20)
    elseif speed < 0.5 then
      S.vx, S.vy, S.tvx, S.tvy = 0, 0, 0, 0
    end
    local sv = math.sqrt(S.vx * S.vx + S.vy * S.vy)
    local fl = math.sqrt(fv.x * fv.x + fv.y * fv.y)
    if speed < HAND.BACK.REST then S.restAt = now end
    if sv > 0.7 and fl > 0.1 then
      S.slipCos = (S.vx * fv.x + S.vy * fv.y) / (sv * fl)
      S.slipSin = (fv.x * S.vy - fv.y * S.vx) / (sv * fl)  -- (> 0: the car goes to the left of its nose)
      S.reversing = HAND.backing(S.slipCos < HAND.BACK.COS, now)
    else
      S.slipCos, S.slipSin, S.reversing = 1, 0, false
    end
  end
  -- A respawn (in a race, after a crash) puts the car back on the road, standing or rolling, in whatever gear it
  -- crashed in: a high one, which bogs. Some respawns fade the screen (standAside sees those); all of them move the
  -- car further than it could have driven since the last tick, or turn it round on the spot. Then the gear is the
  -- one for the car's speed, first from a standstill, and stays so for a moment while the game settles the car.
  local since = math.max(now - (S.posAt or now), 16) / 1000
  local heading = fv and math.atan(fv.y, fv.x)
  local yaw = fv and fv.x * fv.x + fv.y * fv.y > 0.25 and heading or nil  -- not of a car on its nose or tail
  if S.prevPos and pos then
    local dx, dy, dz = pos.x - S.prevPos.x, pos.y - S.prevPos.y, (pos.z or 0) - (S.prevPos.z or 0)
    local far = math.sqrt(dx * dx + dy * dy + dz * dz)
    local turned = yaw and S.yawWas and math.abs(wrap(yaw - S.yawWas)) or 0
    if far > RESPAWN_FAR + 2 * math.max(speed, S.speedWas or 0) * since or
       (turned > RESPAWN_TURN and since <= 0.1 and speed < 3) then
      if now - (S.respawnAt or -10000) > 2000 then
        vh.log(string.format("%s: the car was put back on the road (%.0f m away, turned %.0f degrees): the gear " ..
          "for its speed", TAG, far, math.deg(turned)))
      end
      S.respawnAt, S.restSince = now, nil
      S.vx, S.vy, S.tvx, S.tvy = 0, 0, 0, 0
    end
  end
  if S.respawnAt and now - S.respawnAt <= RESPAWN_SETTLE_MS then S.wantBest = true end
  S.prevPos, S.posAt, S.speedWas, S.yawWas = pos, now, speed, yaw
  if fv then  -- how far this tick's turning is from the usual, for the check on the handbrake assist's push
    if S.heading and dt > 0 then
      local rate = wrap(heading - S.heading) / dt
      S.turnJump = math.abs(rate - S.turnAvg)
      S.turnAvg = S.turnAvg + (rate - S.turnAvg) * math.min(1, dt * 10)
    end
    S.heading = heading
  end
  S.onWheels = try("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", car) ~= false
  S.frames = S.frames + 1
  S.faded = C.faded

  local pad = C.pad()
  standAside(now, car, speed, pad, pos)
  gradeTick(pos, dt, fv)
  -- (Not with the phone out: from the hood or the bumper it can't be seen, so the game has its own view back until
  -- the phone is put away. The drift camera stands aside for it as well: camTick.)
  HAND.IN.want = HAND.innerView() ~= nil and not HAND.dragCam() and S.ready
    and S.camOk and not S.aside and not C.phoneOpen()
  do
    -- No longer wanted, with the game in first person at the plugin's asking: the drift camera waits for the plugin's
    -- word that the game's own view is in third person again, a second at most (HAND.inside). His report, Dec 23,
    -- 12:28 AM: "I'm stuck on first person", with the in-car view off. His log: the drift camera came on 35 ms
    -- before the plugin began to give the view back, and the game's view stayed in first person under it, to be seen
    -- as soon as the drift camera was unticked or stood aside.
    local I = HAND.IN
    if not I.want and I.since and I.ok and I.first and not I.leftAt and C.pluginInfo and C.pluginInfo.back == true then
      I.leftAt = now
    end
  end
  if S.faded or S.aside then
    if S.one then camOff() end
  elseif HAND.inside(now) then
    if S.one then camOff() end
    S.insideWas = true
    HAND.insideAim(me, now, pad)
  else
    if S.insideWas then  -- the drift camera: straight back
      S.insideWas, S.camWait = nil, nil
      HAND.aimSay(nil)
    end
    if S.class ~= "boat" then rideTick() end
    HAND.gun(me, now, pad)
    if not S.gunHold or S.one then camTick(pos, fv, S.camDt or dt, pad, now) end
  end

  if S.skip or not S.on then
    release(car)
    S.wantUp, S.wantDown = false, false
    scoreReset()
    return
  end
  if S.aside then
    -- standing aside, the car is the game's: its own gears, no limit from the mod's (in a high gear the car
    -- couldn't pull away, and so the mod would never come back)
    release(car)
    S.wantUp, S.wantDown = false, false
    return
  end
  gearbox(now, dt, car, pad, speed)
  limiterBuzz(now, S.rpm >= 0.96 and S.throttle > 0.3 and S.gear < S.n and not S.clutchIn and not S.reversing,
    S.limiting and S.throttle > 0.3)
  scoreTick(dt, car, fv)
  if not S.faded and not S.aside and not S.rest then
    -- (the key's dial always)
    if cfg.gear_panel then hud(now) elseif HAS.draw then HAND.keyDial(now, panelGeometry()) end
  end

  if cfg.perf_log and HAS.perf and S.driveMs - S.perfAt >= 30000 then
    S.perfAt = S.driveMs
    local avg, most = vh.perf()
    vh.log(string.format("%s: %.2f ms a frame on average, %.2f ms at most", TAG, avg or 0, most or 0))
  end
end

-- The frame clock. vh.ticks() moves in steps of Windows' clock (15.6 ms), so by it a 23 ms frame is 15, 16, 31 or
-- 32 ms long: too rough to time a camera's blends by, or to work out a turning speed. The game's own frame time is
-- exact, and it is the time the game's blends run on, so the clock (S.clock, ms) is the sum of those. Only spans of
-- it are used, so it needn't agree with vh.ticks() to the millisecond: it is checked against it over every 240
-- ticks instead. A source that isn't there, or is over 8 % out over those ticks, isn't used for the next 240:
-- then the game's timer (whole ms) is, and failing that vh.ticks() alone: rougher, never wrong.
--
-- The game draws frames the mod isn't run on (recorded: one in twenty, one in three in a donut), and the frame time
-- is only the last frame's: counted alone, the clock lost each of those frames, the next blend was handed over a
-- frame late and the view stood still for a frame. So the frames since the last tick are counted: by the game's
-- timer against the frame time, or without the timer by the game's frame counter. A tick that spans more than one
-- frame takes the timer's step (or the frame time, times the frames); one that spans more than six (a pause, a
-- loading hitch) takes vh.ticks()'s and isn't judged by. A frame that vh.ticks() says took far longer or shorter
-- than the source does is taken from vh.ticks() too. Returns the tick's length in seconds; S.frameMs is the usual
-- single frame's length (frames far from it count for little: one long frame isn't a trend).
local CLOCK_BY = {"the game's frame time", "the game's timer", "ViceHook's clock"}
local function frameClock(now)
  local step = S.lastNow and now - S.lastNow or 1000 / 60
  S.lastNow = now
  local ft = C.frameTime()
  ft = type(ft) == "number" and ft == ft and ft * 1000 or nil
  local gt = HAS.game_time and C.gameTime() or nil
  local gms = type(gt) == "number" and type(S.lastGt) == "number" and gt - S.lastGt or nil
  S.lastGt, S.frameTime, S.gameMs = gt, ft, gms
  -- Slow motion (a crash): the game's time, its frame time and its timer, goes on at a share of the real time, and
  -- its blends and the car with it. Both say so on the very tick: a frame time and a timer step of well under half
  -- the tick (frames the mod wasn't run on make the frame time short, never the timer's step). The clock then goes
  -- by the game's time too, however short the frames: a frame time of under 2 ms used to be thrown away as no frame
  -- time at all, the clock went by ViceHook's instead, ten times too fast for the blends, and every blend was cut
  -- off a tenth of the way through. (His log, Dec 21, 1:16 AM, at a crash: "the game's frame time doesn't keep time
  -- here"; his word: "when you crash and the screen goes like slow mo ... if it's not too choppy". In the stand-in
  -- the view's turning stepped by 170 to 320 degrees a second from frame to frame at a tenth speed, for 2 to 5.)
  local slow = ft ~= nil and ft > 0.05 and gms ~= nil and gms > 0 and step >= 10 and
               step <= (S.slowMo and 250 or 100) and ft < step * 0.45 and gms < step * 0.45
  -- (and over the last six ticks together: at a high frame rate vh.ticks() reads 0 for most ticks and 15 or 16 for
  -- the rest, and the timer's whole milliseconds read 0 for a frame of under one)
  local W = S.slowWin
  if not W or step > 100 or gms == nil then  -- (a hitch: the game shows only a capped time for a long frame)
    W = {n = 0, i = 0, step = 0, gms = 0, steps = {}, gmss = {}}
    S.slowWin = W
  end
  if gms ~= nil and step <= 100 then
    W.i = W.i % 6 + 1
    W.step, W.gms = W.step + step - (W.steps[W.i] or 0), W.gms + gms - (W.gmss[W.i] or 0)
    W.steps[W.i], W.gmss[W.i], W.n = step, gms, math.min(W.n + 1, 6)
    slow = slow or (W.n == 6 and W.step >= 30 and W.step <= 600 and W.gms < W.step * 0.55 and ft ~= nil and
                    ft > 0.05 and ft * 6 < W.step * 0.55)
  end
  -- Three such ticks running and it is slow motion, until the timer has kept up with the real time for three: one
  -- tick that reads otherwise (vh.ticks() reads 15 for a frame of 24, a run of frames the mod wasn't run on) mustn't
  -- put the clock back on the real time for that tick, forty frames of the game's time at a tenth speed.
  if slow then
    S.slowN = math.min((S.slowN or 0) + 1, 3)
    if S.slowN == 3 and not S.slowMo then
      S.slowMo = {frameMs = S.frameMs, frameSlow = S.frameSlow, at = now, back = 0}
      S.frameMs = clamp(ft, 1, 60)  -- (the frames are this short now, on the game's time; a blend is whole ms)
      S.frameSlow = S.frameMs
    end
    if S.slowMo then S.slowMo.back = 0 end
  else
    S.slowN = 0
    local sm = S.slowMo
    if sm then
      if gms ~= nil and step >= 10 and gms >= step * 0.7 then sm.back = sm.back + 1 end
      if sm.back >= 3 or gms == nil or ft == nil or ft <= 0.05 then
        S.frameMs, S.frameSlow = sm.frameMs, sm.frameSlow
        S.slowMo = nil
      else
        slow = true
      end
    end
  end
  if ft and ((ft <= 2 and not slow) or ft >= 250) then ft = nil end
  local paused = gms == 0  -- (the game's timer stands still in the pause menu: nothing to judge by)
  if gms and (gms <= 2 or gms >= 250) then gms = nil end
  -- the frames the game drew since the last tick
  local frames = 1
  local fc = try("MISC::GET_FRAME_COUNT")
  local drawn = type(fc) == "number" and type(S.lastFc) == "number" and fc > S.lastFc and fc - S.lastFc or nil
  S.lastFc = fc
  if ft and gms and not slow then
    frames = math.max(1, math.floor(gms / ft + 0.5))
  elseif ft and (slow or type(gt) ~= "number") then  -- (in slow motion the timer's whole milliseconds are too rough)
    frames = drawn or 1
  end
  local gap = frames > 6
  -- what the frame time makes of this tick
  local byFt = ft and (frames == 1 and ft or (gms and math.abs(gms - step) <= 24 and gms) or ft * frames)
  -- (nor by a tick of over a tenth of a second: a hitch, a loading screen or a menu, where the timer's step is thrown
  -- away as too long and the frame time is one frame's: one of two seconds drops the exact clock for the next 240
  -- ticks. In his recording of 9:03 PM it was dropped for the first eleven seconds of a drive, though it kept time to
  -- half a percent, and the blends were timed by steps of 16 and 31 ms)
  if not paused and not gap and step <= 100 and not slow then
    local w = S.clockSums
    w.n, w.ticks = w.n + 1, w.ticks + step
    if ft then w.ft, w.ftN, w.ftT = w.ft + ft * frames, w.ftN + 1, (w.ftT or 0) + step end
    if gms then w.gm, w.gmN, w.gmT = w.gm + gms, w.gmN + 1, (w.gmT or 0) + step end
    -- (off the exact clock, it is judged again every 60 ticks: back within a second and a half, not six)
    if w.n >= (S.clockBy == 1 and 240 or 60) then
      local function keepsTime(sum, n, ticks) return n >= w.n * 0.9 and math.abs(sum - ticks) < ticks * 0.08 end
      local by = keepsTime(w.ft, w.ftN, w.ftT or 0) and 1 or (keepsTime(w.gm, w.gmN, w.gmT or 0) and 2 or 3)
      -- Once the game's frame time has kept time for a stretch it is trusted for good, and before that one bad stretch
      -- alone doesn't drop it: it is the time the blends run on, in slow motion too. (It was dropped again in his
      -- recording of 9:24 PM, after the menu, for 240 ticks of driving in which it was right to half a percent.)
      if by == 1 then
        S.ftGood, S.ftBad = true, 0
      elseif w.ftN >= w.n * 0.9 then
        S.ftBad = (S.ftBad or 0) + 1
        if S.ftGood or S.ftBad < 2 then by = 1 end
      end
      if by ~= S.clockBy and S.clockSaid < 4 then
        S.clockSaid = S.clockSaid + 1
        vh.log(TAG .. ": " .. CLOCK_BY[S.clockBy] .. (by > S.clockBy and " doesn't keep time here" or
          " isn't needed") .. ": the camera goes by " .. CLOCK_BY[by])
      end
      S.clockBy = by
      S.clockSums = {n = 0, ticks = 0, ft = 0, ftN = 0, gm = 0, gmN = 0}
    end
  end
  local ms = not gap and (S.clockBy == 1 and byFt or (S.clockBy == 2 and gms)) or step
  if slow then
    ms = clamp(ft * math.min(frames, 6), 0.05, 250)  -- (the game's time, whichever clock is in use otherwise)
  else
    if math.abs(ms - step) > 24 then ms = step end
    ms = clamp(ms, 1, 250)
  end
  S.clock = (S.clock or now) + ms
  if not gap then
    local one = ms / frames
    S.frameMs = clamp(S.frameMs + (clamp(one, S.frameMs * 0.85, S.frameMs * 1.15) - S.frameMs) * 0.2,
      S.slowMo and 1 or 5, 60)
    -- (and the longest of the last half dozen frames, for a change of camera kind: HAND.len)
    S.frameSlow = math.max(S.frameMs, math.min(one, S.frameMs * 1.6), (S.frameSlow or 0) - S.frameMs * 0.1)
  end
  S.tickFrames = frames
  S.camDt = math.min(ms, 250) / 1000  -- (the camera keeps time through a run of frames the mod wasn't run on)
  return math.min(ms, 100) / 1000
end


-- ---- for main.lua and the menu -------------------------------------------------------------------------------------

-- Smooth switching (claus, Dec 30: "do the smooth switching on all of them. Any camera that we've worked on."): from
-- one view to the next the picture glides, and the plugin does it, on the finished frame of every view there is
-- (ViceFlight.cpp, glidefx.h). This side says how long a glide takes: when that changes, when a plugin says hello,
-- and every two seconds besides (settings are put back without a word when the menu is closed with the pad). With
-- the mod switched off it is 0: nothing is looked at.
-- With it go the numbers of the camera that keeps out of the world, when config.lua has any (cam_walls_tune): the
-- plugin's own are guesses until the camera has been seen at walls in the game, and a plugin's numbers can only be
-- changed by starting the game again. These can be changed while it runs: the file is read again when it is saved.
-- The same for the drift camera as it comes in (cam_arrive_tune; claus, Dec 31, on getting into a car from the foot
-- camera: "twitchy and very aggressive"): it begins looking the way the game's own view looks and swings round the
-- car from there, and how long that takes is the plugin's first guess. Since his next word on it the same day ("the
-- foot to drift isnt smooth enought yet") the drift camera comes in whole and the picture glides over to it in one
-- move, as it does getting out, which he calls very smooth: times is how many of Smooth switching's lengths that
-- glide takes as he gets in, and show = 0 leaves the game's own picture as it comes meanwhile (the plugin puts the
-- drift camera's in where the game blends its own cameras under it). By the plugin's names for the numbers.
HAND.SMOOTH = {EVERY = 2000,
  TUNE = {"skin", "clear", "thin", "lead", "askin", "athin", "alead", "tin", "tout", "thold", "kinds"},
  ARRIVE = {{"base", "arrive"}, {"turn", "aturn"}, {"times", "atimes"}, {"show", "ashow"}}}
function HAND.smoothTick(now)
  local M_ = HAND.SMOOTH
  local s = cfg.mod_on and tonumber(cfg.cam_smooth) or 0
  -- (and whether the air camera keeps out of the world, cam_walls: the drift camera's own word says it for that one)
  local walls = cfg.mod_on and cfg.cam_walls and 1 or 0
  if s == M_.sent and walls == M_.walls and now - (M_.at or -1e9) < M_.EVERY then return end
  M_.sent, M_.walls, M_.at = s, walls, now
  -- (and how long half a turn takes where the game itself looks behind: HAND.BEHIND)
  local word = {s = s, walls = walls}
  if s > 0 then word.behind, word.ahead = HAND.behindS(), HAND.behindS(true) end
  local tune = cfg.cam_walls_tune
  for i = 1, #M_.TUNE do
    local k = M_.TUNE[i]
    local v = tune[k]
    if type(v) == "number" and v == v then word[k] = v end
  end
  local arrive = type(cfg.cam_arrive_tune) == "table" and cfg.cam_arrive_tune or {}
  for i = 1, #M_.ARRIVE do
    local k = M_.ARRIVE[i]
    local v = arrive[k[1]]
    if type(v) == "number" and v == v then word[k[2]] = v end
  end
  vh.emit(C.EV .. "smooth", word)
end
function M.frame(now)
  local dt = frameClock(now)
  tick(now, dt)
  HAND.insideTick(now)
  HAND.smoothTick(now)
  C.aside, C.clutchIn = S.aside, S.clutchIn
end
-- Everything back to the game (the mod reloaded, or stopped after an error).
function M.stop()
  pcall(camOff)
  pcall(release, S.car)
  if HAND.IN.since then
    HAND.IN.since = nil
    pcall(vh.emit, C.EV .. "neck", {["in"] = 0, look = 0})
  end
end
M.S, M.HAND, M.setOn, M.toUnits, M.unitName, M.camOff = S, HAND, setOn, toUnits, unitName, camOff

-- ---- keys, events --------------------------------------------------------------------------------------------------

-- The quick buttons: two pad buttons, the first held and then the last one pressed, that switch something while
-- driving. The cameras have one (pad_view, R1 + R3 as the mod comes: on to the next)
-- and the gears have one (pad_toggle, R1 + L1).
--
-- Each is its menu row's setting, kept as the menu keeps it. At the press, not after a hold.
-- Only while the player drives a car it can work in, with the mod's menu shut; not over the game's pause menu, map or
-- hold menus, nor with the phone, a shop or another mod's menu up, nor with L1 held for the spawn point (whose
-- arrows up and down are): the buttons are theirs then.
--
-- Why these pairs: R1 goes with every arrow and with L3 already, in this mod (its menu, a rally stage's button) and in
-- ViceMenu. The menu's Buttons page changes them. In a rally stage the cameras' works on (claus, Dec 27), and the
-- gears' is off (C.locked).
--
-- The game has work for the button pressed (R3 looks behind; L1 is the weapons'; an arrow is the phone's or a hold
-- menu's), and it does it at the press. So from the frame the first is held the plugin keeps the last from the game
-- (as it does the spawn point's arrows from L1 on, and the menu combo's arrow): pressed then, the game never sees it.
-- Both pressed in one frame, or the last a moment (QUICK.GRACE) before the first, work all the same, but the game has
-- had the press by then (a glance behind; with the up arrow the phone may come up). So: the first one first. Not so
-- L1: a tap of it takes out a weapon, so an L1 the game has had is the game's, and so is every L1 while the player
-- aims or has a weapon out (R1 held is then a shot, not the start of this).
-- A button the plugin kept from the game at its press stays kept until it is let go, whatever it was kept for (R1
-- or L1 let go before the arrow handed the game an arrow held down). An arrow of the game's hold menus as the last
-- button (rb+left) takes R1 first every time: pressed before R1 it is the game's (core.lua).
-- A button pressed for one is nothing else of the mod's until it is let go: it is taken out of the frame's C.pad(),
-- so R3 is no look behind, and L1 no clutch, no spawn point and no game's wheel for the camera to stand aside for.
-- A key can do the same (key_view, key_toggle; none as the mod comes).
HAND.QUICK = {GRACE = 200, {combo = "view_combo"}, {combo = "toggle_combo"}}
-- Does the player drive a car the cameras can show in? (The plugin makes the view, and keeps the button.)
function HAND.viewCan()
  if C.airView and C.airView.can() then return true end  -- (an aircraft has cameras of its own: air.lua)
  return cfg.mod_on and C.plugin == true and S.car ~= nil and S.ready == true and S.camOk == true and
         not C.menuOpen and not C.paused
end
-- ... one with gears to switch? (Not one that stays automatic.)
function HAND.gearsCan()
  return cfg.mod_on and C.plugin == true and S.car ~= nil and S.ready == true and not S.skip and
         not C.menuOpen and not C.paused and not C.locked
end
-- Does the player aim, or have a weapon out? (Asked only with a quick button's first button held.)
function HAND.armed()
  if S.gunOut then return true end
  local player = try("PLAYER::GET_PLAYER_INDEX")
  return player ~= nil and try("PLAYER::IS_PLAYER_FREE_AIMING", player) == true
end
-- Is the button the mod's to take for it now? (Asked only with one of them down: the phone is asked after.)
function HAND.quickFree(V, pad, name)
  if C.shy or C.arrowDown or not V.can() then return false end
  if HAND.spawnOn() and pad.lb == true and (name == "up" or name == "down") then return false end
  if name == "lb" and HAND.armed() then return false end
  if name == "rs" and HAND.ORBIT.out then return false end  -- (R1 fires, and R3 is under the thumb that aims)
  return not C.elsewhere()
end
function HAND.quickSay(V, text, ...)
  if (V.said or 0) >= 20 then return end
  V.said = (V.said or 0) + 1
  vh.log(TAG .. ": " .. string.format(text, ...))
end
-- The cameras in the order the button goes through them, and round again. The first is the game's own, the second the
-- drift camera, and then the in-car view's places (neck_view: HAND.VIEWS).
HAND.CAMS = {"the game's own", "drift"}
for i, v in ipairs(HAND.VIEWS) do HAND.CAMS[i + 2] = v[1]:lower() end
HAND.BIKE_CAMS = {"the game's own", "drift", "first person"}
HAND.BOAT_CAMS = {"the game's own", "boat camera", "first person", "bow"}
-- The ones of what he is on (or of CLASS: the menu's)
function HAND.cams(class)
  class = class or S.class
  return class == "bike" and HAND.BIKE_CAMS or class == "boat" and HAND.BOAT_CAMS or HAND.CAMS
end
function HAND.viewNow()
  if S.class == "bike" then return cfg.bike_view elseif S.class == "boat" then return cfg.boat_view end
  return cfg.cam_inside and cfg.neck_view + 2 or cfg.drift_cam and 2 or 1
end
function HAND.viewSwitch(how)
  if C.airView and C.airView.can() then return C.airView.next(how) end
  local cams = HAND.cams()
  local new = HAND.viewNow() % #cams + 1
  if new == 2 and HAND.oneWhy() then new = 3 end  -- (the drift camera can't be placed here: past it)
  if cams == HAND.BOAT_CAMS and new == 4 and not HAND.bowCan() then new = 1 end  -- (nor the bow)
  HAND.viewTo(new)
  C.note("Camera: " .. cams[new])
  HAND.quickSay(HAND.QUICK[1], "the camera was switched to %s with %s", cams[new], how)
end
function HAND.viewTo(new)
  local t
  if S.class == "bike" then t = {bike_view = new}
  elseif S.class == "boat" then t = {boat_view = new}
  else
    t = {cam_inside = new > 2, drift_cam = new == 2}
    if new > 2 then t.neck_view = new - 2 end
  end
  S.camWait = nil
  if new ~= 2 and S.one then camOff() end
  SET.keepAll(t)
end
-- (the menu's "Manual gears" row: setOn picks the gear for the car's speed on the way to manual, and gives the car
-- back to the game's automatic on the way out)
function HAND.gearsSwitch(how)
  local on = not S.on
  SET.keep(S.bike and "manual_bikes" or "manual_cars", on)
  setOn(on)
  HAND.quickSay(HAND.QUICK[2], "the gears were switched to %s with %s", S.on and "manual" or "automatic", how)
end
HAND.QUICK[1].can, HAND.QUICK[1].go = HAND.viewCan, HAND.viewSwitch
HAND.QUICK[2].can, HAND.QUICK[2].go = HAND.gearsCan, HAND.gearsSwitch
-- One of them, COMBO its buttons (checkButtons).
function HAND.quick(V, combo, pad, now)
  if not (pad and combo) then
    V.was, V.mine, V.its, V.at, V.free, V.done = nil, nil, nil, nil, nil, nil
    return
  end
  local name, bit = combo.last, combo.bit
  local down, rest = pad[name] == true, true
  for i = 1, #combo - 1 do
    if pad[combo[i]] ~= true then rest = false break end
  end
  if V.was == nil or C.stale then
    -- (the first frame, or the first after a pause or the map, where the button worked the game's screen: held
    -- now, it is no press, and the game's until it is let go)
    V.was, V.mine, V.its, V.at, V.free, V.done = down, nil, nil, now, false, nil
  end
  if not down then
    V.was, V.mine, V.its, V.done = false, nil, nil, nil
    -- with the rest held, the button is kept from the game before it is pressed
    if rest and HAND.quickFree(V, pad, name) then C.arrowHide = (C.arrowHide or 0) | bit end
    return
  end
  if not V.was then  -- pressed in this frame
    local sent = (C.stale or (C.sentHide or 0) < 0) and 0 or C.sentHide
    V.was, V.at = true, now
    -- MINE: the plugin kept the press from the game, and goes on keeping the button until it is let go (not a
    -- clutch pressed by itself: that one is HAND.hideNow's; nor an R3 for the look behind: HAND.lookTick's). ITS:
    -- pressed with the rest held, for this.
    V.look = name == "rs" and HAND.LOOK.kept
    V.mine = sent & bit ~= 0 and (rest or not (V.look or HAND.ours(name)))
    V.free = HAND.quickFree(V, pad, name) and (V.mine or name ~= "lb")
    V.its = V.mine and V.free and rest
  end
  if V.free and not V.done and rest and (V.mine or now - V.at <= HAND.QUICK.GRACE) and V.can() then
    V.done = true
    V.mine, V.its = true, true
    V.go("its button")
  end
  if V.mine then C.arrowHide = (C.arrowHide or 0) | bit end
  if V.its then
    pad[name] = false  -- (this frame's own copy: HAND.pad)
    if name == "rs" then HAND.ORBIT.quickAt = now end  -- (its thumb is on the stick: HAND.orbitSay)
  end
end
-- Once a frame, after HAND.shy (core.lua has made C.arrowHide for this frame: the buttons' bits join it).
function HAND.quickTick(now)
  local view, gears = cfg.view_combo, cfg.toggle_combo
  local pad = not C.paused and C.pad() or nil
  local V, G = HAND.QUICK[1], HAND.QUICK[2]
  -- (nearly every frame: neither's first button nor its last is down, and none was before)
  if not (pad and view and gears and V.was == false and G.was == false and not C.stale) or
     pad[view[1]] or pad[gears[1]] or pad[view.last] or pad[gears.last] then
    HAND.quick(V, view, pad, now)
    HAND.quick(G, gears, pad, now)
  end
  HAND.lookTick(pad, now)
end
-- R3 while the drift camera shows: the mod's look behind, and kept from the game.
-- The game has a look behind of its own on R3, and it got the press as well as the mod did: its camera cut round at
-- once under the view the plugin places over it. That is the one thing the two looks differed in: backing up, nothing
-- is pressed, and the game's camera stays as it is under the view's swing. (Why a cut nobody sees costs frames is a
-- guess: upscaling and the frames made in between start anew at a cut, wherever the view is.) So from before it is
-- pressed, for as long as the drift camera shows, the plugin keeps R3 from the game, and R3 held is the very move
-- that backing up is, at the same pace (HAND.BEHIND).
-- A press is whose it was as it began, until it is let go: one the plugin kept stays kept, the camera standing aside
-- or not (the phone opened over a look: the game's camera would cut at once), and one the game has had stays the
-- game's (R3 held as the camera comes back).
-- R3 is the game's as ever where it has other work: with one of its hold menus up (C.navLook: it sets Quick
-- Navigation's direction), and with L3, both sticks clicked being its Focus Mode: L3 held first, or no later than BOTH
-- after R3. That is no look of the mod's either. L3 later than that is the horn, under a look that goes on.
-- PAD: this frame's (nil: a pause, or none). KEPT: the plugin keeps the press, or the next one, from the game.
HAND.LOOK = {BIT = 1 << SET.SDL_BUTTON.rs, BOTH = 250}
function HAND.lookTick(pad, now)
  local L = HAND.LOOK
  if not (pad and pad.rs) then
    if L.at then
      L.at, L.both = nil, nil
    end
    L.kept = S.one and pad and not (C.navLook or pad.ls or HAND.ONE.cant or (cfg.rs_shifts and S.on and not S.skip))
    if L.kept then C.arrowHide = (C.arrowHide or 0) | L.BIT end
    return
  end
  if not L.at or C.stale then  -- pressed in this frame (or held over a pause, where it worked the game's screen)
    L.at = now
    if C.stale or C.navLook then L.kept = false end  -- (its own screen, or one of its menus come up just before)
  end
  if pad.ls and not (L.kept and now - L.at > L.BOTH) then L.kept, L.both = false, true end
  if L.kept then C.arrowHide = (C.arrowHide or 0) | L.BIT end
end

keys.on("key_up", "shift up", function() S.wantUp = true end)
keys.on("key_down", "shift down", function() S.wantDown = true end)
keys.on("key_toggle", "automatic / manual", function() if not C.locked then HAND.gearsSwitch("its key") end end)
keys.on("key_view", "next camera", function() if HAND.viewCan() then HAND.viewSwitch("its key") end end)
keys.on("key_ignition", "start the engine", nil, function() return cfg.ignition end)
keys.on("key_clutch", "clutch", nil, function() return cfg.clutch end)
keys.pad("pad_up", "shift up")
keys.pad("pad_down", "shift down")
keys.pad("pad_clutch", "clutch", function() return cfg.clutch end)
keys.pad("pad_view", "next camera", function() return cfg.view_combo end)
keys.pad("pad_toggle", "automatic / manual", function() return cfg.toggle_combo end)
-- The buttons or keys were changed in the menu: what is held in this moment was pressed for the row that waited, so
-- it is no shift and no quick button
function M.rebound()
  S.badClutchKey, S.padUp, S.padDown = false, true, true
  for _, V in ipairs(HAND.QUICK) do V.was = nil end
end
M.quick = HAND.quickTick

C.onPlugin[#C.onPlugin + 1] = function(first)
  HAND.SMOOTH.sent = nil  -- (a plugin that says hello may be a new one: told how long a glide takes)
  if not first then return end
  HAND.ONE.dead, HAND.ONE.told = nil, nil  -- (a plugin just loaded: the drift camera is tried again)
  if cfg.native_gears and C.pluginInfo.native ~= true then
    vh.log(TAG .. ": native_gears is on, but this ViceUnleashed.asi can't work the game's own gearbox: the mod's " ..
      "own gears instead")
  end
end
vh.on(C.EV .. "cap_refused", function() S.capRefused = true end)
vh.on(C.EV .. "chased", function(_, v)  -- (the one camera: HAND.one)
  local O = HAND.ONE
  if type(v) ~= "table" or not S.one then return end
  O.heard = vh.ticks()
  if v.ok ~= true then O.why = tostring(v.why or "?") return end
  O.calls, O.far = tonumber(v.calls), tonumber(v.far)
  HAND.ORBIT.yaw, HAND.ORBIT.up = tonumber(v.yaw), tonumber(v.up)
  if (tonumber(v.frames) or 0) > 0 or v.first == true then O.idle = 0 else O.idle = (O.idle or 0) + 1 end
end)
vh.on(C.EV .. "view", function(_, v)
  local I = HAND.IN
  if type(v) ~= "table" then return end
  if v.back == true then I.leftAt = nil return end  -- (given back: the game's own view again)
  if not I.since then return end
  I.ok, I.first = v.ok == true, v.ok == true and v.first == true
  I.why = not I.ok and tostring(v.why or "?") or nil
end)
vh.on(C.EV .. "gearbox", function(_, v)
  if type(v) ~= "table" then return end
  local N = HAND.NATIVE
  if vh.ticks() < (N.skipUntil or 0) then return end
  local was = N.ok
  N.ok, N.at = v.ok == true, vh.ticks()
  N.count = math.tointeger(tonumber(v.count) or 0) or 0
  N.gear, N.rpm = tonumber(v.gear), tonumber(v.rpm)
  HAND.ownSaid(v)
  -- (asked only for the car's gear count, with the mod's own gears: the game's gearbox isn't in use)
  if not cfg.native_gears then N.ok = false return end
  if was ~= N.ok then
    vh.log(TAG .. ": the game's own gearbox " .. (N.ok and ("in use, " .. N.count .. " gears") or
      ("not in use: " .. tostring(v.why or "?") .. "; the mod's own gears instead")))
  end
end)
-- The plugin's count of the hidden buttons' presses it kept from the game. When the pad shifted a few times while
-- they were hidden and it kept none, the game reads this pad some other way (a DualSense that the runner reads from
-- its HID reports): nothing can keep the buttons from it.
vh.on(C.EV .. "buttons", function(_, v)
  if type(v) ~= "table" or type(v.kept) ~= "number" then return end
  -- the plugin counts the game's reads only from its own hook: so it is hooked (whatever its first hello said, which
  -- can come before it hooked and reach this mod after)
  if (tonumber(v.reads) or 0) > 0 then C.hooked = true end
  if v.kept > 0 then
    S.buttonsReach = true
  else HAND.padLost(false)
  end
end)
function M.unload()
  M.stop()
end
function M.reset()  -- (every setting back to config.lua's)
  HAND.presetLoad()
  if not HAND.driftOn() then camOff() end
  S.ready = false
end

return M
