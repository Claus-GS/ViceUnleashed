-- Motorboats: a bow that comes up as it pulls away, a hull that planes, and
-- steering with some weight in it. hull.lua has how it rides; this file measures the boat, does the pushing and has the
-- menu's page. It takes no button and shows nothing on the screen.
--
-- Which boats: the ones core.lua names, and any other the game calls a boat; but not the airboat (boats.lua has that
-- one), what has no engine to speak of or is ridden (a jet ski, a kayak, a sailing boat, the inflatables), nor a
-- ship (LONGEST). The log says which it took, and of every other "other" vehicle why it didn't.
local C = require("core")
local SET = require("settings")
local menu = require("menu")
local hull = require("hull")
local row, cfg, try = menu.row, SET.cfg, C.try

local M = {}

local RAD = math.pi / 180
local LONGEST, UNKNOWN = 30, 16        -- metres: of a boat known by name (a blade500 is 17), and of any other
local ARM = 1.5                        -- metres from the middle that the turning pushes are made at
local INERTIA, ROLL_INERTIA = 2.5, 0.8 -- m2, guesses: what is asked for is found from there. INERTIA is a 7 m boat's;
                                       -- it goes with the length squared (S.inertia), a blade500 has six times that
local LAT = 9                          -- m/s2: the hardest it is turned at speed
local TURN, FOLLOW, SETTLE, TURN_MOST = 32 * RAD, 5, 0.3, 12
local DEAD = 0.15
local NOT = {airgator = true, seashark = true, kayak = true, marquis = true, inflatableflamingo = true,
  inflatabletowring = true}
for _, n in ipairs(cfg.airboat_models) do if type(n) == "string" then NOT[n:lower()] = true end end

local ACCELERATE, BRAKE, LR = vh.joaat("INPUT_VEH_ACCELERATE"), vh.joaat("INPUT_VEH_BRAKE"),
  vh.joaat("INPUT_VEH_MOVE_LR")
local AHEAD, ABOVE = {x = 0.0, y = 1.0, z = 0.0}, {x = 0.0, y = 0.0, z = 1.0}

local S = {lookedAt = -1e9}  -- the boat he drives (S.car, nil: none) and its motion

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function number(x) return type(x) == "number" and x == x and x or 0 end
local function vector(v) return type(v) == "table" and type(v.x) == "number" and type(v.z) == "number" end

local function forget()  -- (some frames were missed: its motion is taken afresh)
  S.p, S.v, S.acc, S.yaw, S.yawWas, S.F, S.odd = nil, nil, nil, 0, nil, nil, 0
  S.want, S.turnF = 0, 0
  if S.ride then S.ride:rest() end
end

-- ---- which boat ----------------------------------------------------------------------------------------------------

local boxes
local function lengthOf(car)
  boxes = boxes or {vh.buffer(16), vh.buffer(16)}
  if not C.call("ENTITY::VI_GET_ENTITY_BOUNDING_BOX", car, boxes[1], boxes[2]) then return 7 end
  local l = boxes[2]:f32(4) - boxes[1]:f32(4)
  return l > 1 and l < 200 and l or 7
end

local function out()
  if S.car and S.log then
    local g = S.log
    vh.log(string.format("%s, motorboat: drove a %s (%.1f m); fastest %.0f km/h, planed %.0f s; bow %.0f to %.0f " ..
      "degrees; pushes up to: bow %.1f, lean %.1f; on the water %.0f s, off it %.0f, ashore %.0f%s",
      C.TAG, S.name, S.long, g.top * 3.6, g.plane, g.low, g.high, g.f, g.roll, g.wet, g.dry, g.ashore,
      S.resting and "; rested" or ""))
  end
  S.car, S.log, S.ride = nil, nil, nil
end
function M.stop() out() S.lookedAt = -1e9 S.seen = nil end

local function find(now)
  S.lookedAt = now
  local ped, car, driving = C.seat()
  if not driving then car = nil end
  if car == S.seen then return end
  out()
  S.seen = car
  if not car then return end
  local v = C.vehicle(car, ped)
  if v.kind ~= "other" then return end
  local name = v.name and v.name:lower()
  local listed = name ~= nil and C.BOATS[name] == true
  -- (its name is enough. claus's first drive, a blade500, was passed over without a word: the likeliest reason is that
  -- the game's own answer here isn't what its name says, so it is only asked of a boat no list names, and logged)
  local model = try("ENTITY::GET_ENTITY_MODEL", car)
  local says = model and try("VEHICLE::IS_THIS_MODEL_A_BOAT", model)
  if v.skip or name and NOT[name] or not (listed or says == true) then
    return vh.log(string.format("%s, motorboat: a %s is left as the game has it: %s (the game's word on it: %s)", C.TAG,
      name or "?", v.skip and "skip_models has it" or name and NOT[name] and "no motorboat" or "not known as a boat",
      tostring(says)))
  end
  local long = lengthOf(car)
  if long > (listed and LONGEST or UNKNOWN) then
    return vh.log(string.format("%s, motorboat: a %s is %.0f m long: left as the game has it", C.TAG, v.name or "?",
      long))
  end
  S.car, S.name, S.long, S.lookAt, S.wet, S.dryFor = car, v.name or "boat", long, -1e9, true, 0
  S.ride, S.bumps, S.resting = hull.new(long), 0, false
  S.inertia = INERTIA * clamp(long / 7, 1, 3) ^ 2
  S.log = {top = 0, plane = 0, low = 0, high = 0, f = 0, roll = 0, wet = 0, dry = 0, ashore = 0}
  forget()
  vh.log(string.format("%s, motorboat: driving a %s, %.1f m long (%s; the game's word on it: %s)", C.TAG, S.name, long,
    listed and "by name" or "the game says so", tostring(says)))
end

-- ---- pushes (as in boatdrive.lua: scaled by its mass, so each is a change of speed) -------------------------------

local function shove(x, y)
  if x * x + y * y < 1e-8 then return end
  try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", S.car, 1, {x = x, y = y, z = 0.0}, false, false, true, false)
end
-- Two equal and opposite pushes, SIDE and UP m/s in the boat's own axes, at ARM along D (the world's axes)
local function twist(d, side, up)
  if math.abs(side) + math.abs(up) < 1e-4 then return end
  local at = {x = d.x * ARM, y = d.y * ARM, z = d.z * ARM}
  try("ENTITY::APPLY_FORCE_TO_ENTITY", S.car, 1, {x = side, y = 0.0, z = up}, at, 0, true, true, true, false, true)
  try("ENTITY::APPLY_FORCE_TO_ENTITY", S.car, 1, {x = -side, y = 0.0, z = -up}, {x = -at.x, y = -at.y, z = -at.z}, 0,
    true, true, true, false, true)
end

-- ---- what is asked of it -------------------------------------------------------------------------------------------

local I = {}
local function inputs(pad)
  local x = pad and number(pad.lx) or 0
  if math.abs(x) < DEAD then x = number(try("PAD::GET_CONTROL_NORMAL", 0, LR)) end
  I.steer = clamp((math.abs(x) - DEAD) / (1 - DEAD), 0, 1) ^ 1.3 * (x < 0 and -1 or 1)
  local throttle, brake = pad and number(pad.rt) or 0, pad and number(pad.lt) or 0
  if throttle < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, ACCELERATE) == true then throttle = 1 end
  if brake < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, BRAKE) == true then brake = 1 end
  I.throttle, I.brake = clamp(throttle, 0, 1), clamp(brake, 0, 1)
end

-- ---- each frame ----------------------------------------------------------------------------------------------------

local function timeStep()
  local ft = number(C.frameTime())
  if ft <= 0 then ft = 1 / 60 end
  local t = C.gameTime()
  if not t then return ft end
  local gone = S.clock and (t - S.clock) / 1000 or nil
  S.clock = t
  if not gone then return ft end
  if gone <= 0 then return S.runs and 0 or ft end
  S.runs = true
  return gone > 1.6 * ft and gone or ft
end

-- Is the hull on the water? Ten times a second, and a hop over a wave isn't flying yet.
local function water(now, dt)
  if now - S.lookAt >= 100 then
    S.lookAt = now
    S.inIt = try("ENTITY::IS_ENTITY_IN_WATER", S.car) == true or
      number(try("ENTITY::GET_ENTITY_SUBMERGED_LEVEL", S.car)) > 0
    S.high = S.inIt and 9 or number(try("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", S.car, false))
  end
  -- (one that planes may hardly dip in: with nothing under it and no fall it is on the water too)
  local on = S.inIt or (not S.ashore and not (S.acc and S.acc.z < -6))
  S.dryFor = on and 0 or S.dryFor + dt
  S.wet = S.dryFor < 0.12
  -- (a planing hull may be told as out of the water, close over it: ashore is only what stays so)
  S.near = not S.inIt and S.high <= 1.5 and (S.near or 0) + dt or 0
  S.ashore = S.near > 1
  local g, what = S.log, S.ashore and "ashore" or S.wet and "wet" or "dry"
  g[what] = g[what] + dt
end

-- Keeps its nose turning as fast as is steered: only ever the way that is steered, and never less than the game does
local function steer(dt, speed, share)
  local k = cfg.boat_steering / 100
  local way = clamp(math.max(speed / 7, 0.5 * I.throttle), 0, 1)
  local goal = I.steer * math.min(TURN * k * way, LAT * k / math.max(speed, 1))
  if speed < -0.5 or k == 0 then goal = 0 end
  local was = S.want
  S.want = S.want + (goal - S.want) * math.min(1, dt / 0.25)  -- (it takes a moment to come round, and to stop)
  if goal == 0 and math.abs(S.want) < 2 * RAD then S.want, S.turnF = 0, 0 return end
  local got = S.yawWas and (S.yaw - S.yawWas) / dt or 0
  local right = goal ~= 0 and goal > 0 or goal == 0 and S.want > 0
  S.turnF = clamp(S.turnF + SETTLE * ((S.want - was) / dt + FOLLOW * (S.want - S.yaw) - got),
    right and 0 or -TURN_MOST, right and TURN_MOST or 0)
  twist(S.F, clamp(S.turnF * share * dt * S.inertia / (2 * ARM), -3, 3), 0)
end

local function drive(now, dt, pad)
  local car = S.car
  local p = try("ENTITY::GET_ENTITY_COORDS", car, true)
  local a = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, AHEAD)
  local u = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, ABOVE)
  if not (vector(p) and vector(a) and vector(u)) then return forget() end
  local N = {x = a.x - p.x, y = a.y - p.y, z = a.z - p.z}      -- the nose
  local U = {x = u.x - p.x, y = u.y - p.y, z = u.z - p.z}
  local R = {x = N.y * U.z - N.z * U.y, y = N.z * U.x - N.x * U.z, z = N.x * U.y - N.y * U.x}  -- its right side
  local flat = math.sqrt(N.x * N.x + N.y * N.y)
  local old, oldF = S.p, S.F
  S.p = p
  if flat < 0.2 then return forget() end
  local F = {x = N.x / flat, y = N.y / flat, z = 0.0}
  S.F = F
  if not old or dt > 0.25 then
    forget()
    S.p, S.F = p, F
    return
  end
  local v = {x = (p.x - old.x) / dt, y = (p.y - old.y) / dt, z = (p.z - old.z) / dt}
  -- (round a pause or a hitch its way in a frame is that of none or of two: boatdrive.lua tells of it. Such a jump is
  -- let pass; it only counts if the new speed is still there two frames on)
  local jump = S.v and math.sqrt((v.x - S.v.x) ^ 2 + (v.y - S.v.y) ^ 2) or 0
  if jump >= 4 + 60 * dt then
    S.odd = S.odd + 1
    if S.odd <= 2 then return end
    if try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", car) ~= true then
      S.bumps = S.bumps + 1
      if S.bumps == 3 then
        S.resting = true
        vh.log(C.TAG .. ", motorboat: flung about with nothing hit, three times: the game's until he gets in again")
      end
    end
    forget()
    S.p, S.F = p, F
    return
  end
  S.odd = 0
  S.yawWas = S.yaw
  S.yaw = math.asin(clamp(oldF.y * F.x - oldF.x * F.y, -1, 1)) / dt    -- to the right, rad/s
  if S.v then
    local k = math.min(1, dt / 0.15)
    local A = S.acc or {x = 0, y = 0, z = 0}
    S.acc = {x = A.x + ((v.x - S.v.x) / dt - A.x) * k, y = A.y + ((v.y - S.v.y) / dt - A.y) * k,
      z = A.z + ((v.z - S.v.z) / dt - A.z) * k}
  end
  S.v = v
  water(now, dt)
  local speed = v.x * F.x + v.y * F.y
  inputs(pad)
  S.speed = speed
  if S.resting or S.ashore then return S.ride:rest() end

  I.speed, I.acc = speed, S.acc and S.acc.x * F.x + S.acc.y * F.y or 0
  I.pitch, I.roll = math.asin(clamp(N.z, -1, 1)) / RAD, math.asin(clamp(-R.z, -1, 1)) / RAD
  I.wet, I.power = S.wet, cfg.boat_power / 100
  local ride = S.ride
  local add = ride:step(dt, I)
  local g = S.log
  g.top = math.max(g.top, speed)
  g.low, g.high = math.min(g.low, ride.mean), math.max(g.high, ride.mean)
  g.f, g.roll = math.max(g.f, math.abs(ride.f)), math.max(g.roll, math.abs(ride.rollF))
  if ride.planing then g.plane = g.plane + dt end
  if not S.wet then S.want, S.turnF = S.yaw, 0 return end

  local share = clamp((U.z - 0.6) / 0.3, 0, 1) * dt  -- (none for one that has gone over)
  if share <= 0 then return end
  shove(F.x * add.ahead * share, F.y * add.ahead * share)
  twist(N, 0, add.pitch * share * S.inertia / (2 * ARM))
  twist(R, 0, -add.roll * share * ROLL_INERTIA / (2 * ARM))
  steer(dt, speed, share / dt)
end

function M.frame(now)
  if not (cfg.mod_on and cfg.boat) or C.rival or C.staging then
    if S.car or S.seen then M.stop() end
    return
  end
  if C.paused then return end
  if now - S.lookedAt >= 250 then find(now) end
  if not S.car then return end
  local dt = timeStep()
  if dt > 0 then drive(now, dt, C.pad()) end
end

-- For the tests, and the menu's line at the top
function M.inside() return S end
function M.here() return S.car ~= nil end
function M.status(v)
  if not (S.car and v.car == S.car) then return nil end
  return "Boat: " .. S.name .. (S.resting and ", resting" or ""), 0x7DF5B0FF
end

-- ---- the menu ------------------------------------------------------------------------------------------------------

function M.sum() return cfg.boat and "On" or "Off" end
M.pages = {motorboat = {title = "Motorboats", up = "boats", draw = function()
  row.switch("boat", "Realistic motorboats", "Bow up, planing, weight. Off: the game's own")
  if not cfg.boat then return end
  row.slider("boat_power", "Engine power", "What is added on the plane. 0: the game's engine")
  row.slider("boat_steering", "Steering", "How hard it turns. 0: the game's own")
end}}

return M
