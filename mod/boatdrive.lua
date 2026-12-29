-- Drives the airboat: Vice Airboat 0.1.2's flying part without its recorder. boats.lua is what joins it to the mod.
--
--   local part = require("boatdrive").start(host)
--   host.tag                   what its log lines begin with
--   host.boats                 set of model names it works on
--   host.set                   the settings by the names in cfg (settings.lua: airboat_...), changed while it runs
--   host.seat()                the player, his vehicle, whether he is at its wheel (core.lua's)
--   host.busy()                a menu is open: no spin begins
--   host.first()               he has just sat down at the wheel of an airboat
--   part.frame(now, pad)       on every frame. pad: what vh.pad() says, asked for only while part.driving()
--   part.rest()                it is switched off or has to keep out: lets go of the boat
--   part.driving()             is he at the wheel of one?
--
-- Everything is done with small impulses scaled by the boat's mass, as in Vice Wheelie and Vice Stunts. Nothing in the
-- game's handling is changed. What the boat needs to do what is asked (its own engine, the water, grass, mud) isn't
-- known beforehand, so each push goes on from the last one, changed by what was missing from what the last one gave.
--   speed    along the nose, until it gathers speed as asked. On land that makes up for the ground by itself.
--   turning  two equal and opposite pushes at the ends: they turn it and don't move it.
--   grip     sideways, against the slide.
--   spin     on water: the nose goes round once while the boat slides on along its path and loses speed.

local M = {}

local RAD = math.pi / 180

local ARM = 1.5                      -- metres from the middle that the turning pushes are made at
local INERTIA = 2.5                  -- m2: how hard it turns, a guess the control settles from
local FOLLOW, SETTLE, TURN_MOST = 6, 0.35, 30  -- (as Vice Stunts, which keeps aircraft to a turning speed with them)
local PUSH_MOST = 2                  -- m/s at each end in one frame
local LAT = 12                       -- m/s2: the hardest it turns at speed
local GRIP_MOST = 14                 -- m/s2
local GAIN = 5                       -- 1/s: how quickly the forward push finds what is needed
local MOST_REST, MOST_FAST = 14, 25  -- m/s2: the hardest forward push, standing and from 15 m/s on
local DEAD = 0.15
-- The spin. Films of a jet boat and of an airboat show the whole turn taking 6 to 7 seconds: it begins gently, is
-- quickest in the middle and dies away. This is that shape in about 4 seconds. claus's first spins (drive log of
-- 2026-12-28) took 2.5 at 170 degrees a second, and the water turned the boat's path with its nose: it resists a boat
-- that goes sideways by some 3 m/s2 for each m/s (KEEL). That is pushed back, so that it slides on straight.
local SPIN = {SPEED = 12.5, STICK = 0.7, UP = 2.5, DOWN = 1.6, COMMIT = 90 * RAD, REST_MS = 1000, SLOW = 3,
  MOST = 2.4 * math.pi, KEEL = 3, GAIN = 8, TRIM = 20, PUSH = 35}

local host, TAG, set
local AHEAD, ABOVE = {x = 0.0, y = 1.0, z = 0.0}, {x = 0.0, y = 0.0, z = 1.0}
local ACCELERATE, BRAKE, LR = vh.joaat("INPUT_VEH_ACCELERATE"), vh.joaat("INPUT_VEH_BRAKE"),
  vh.joaat("INPUT_VEH_MOVE_LR")
local HANDBRAKE = vh.joaat("INPUT_VEH_HANDBRAKE")

local S = {car = nil, name = nil, driving = false, lookedAt = -1e9, clock = nil, count = 0, bumps = 0}

-- What is known of its motion starts afresh: just got in, or some frames were missed.
local function forget()
  S.o, S.v, S.acc, S.yaw, S.yawWas = nil, nil, nil, 0, nil
  S.odd, S.news = 0, 0
  S.f, S.turnF, S.want, S.spin = 0, 0, 0, nil
  S.surface, S.lookAt, S.airFor = nil, -1e9, 0
end
forget()

-- ---- small things --------------------------------------------------------------------------------------------------

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function flat(x, y)  -- a direction along the ground, or nil when it points straight up
  local l = math.sqrt(x * x + y * y)
  if l < 0.2 or l ~= l then return nil end
  return {x = x / l, y = y / l, z = 0.0}
end

-- A native that may be missing or refuse: three failures in a row stop it for this run, never the mod.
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
local function number(x) return type(x) == "number" and x == x and x or 0 end

-- Where the boat is, the way its nose points along the ground (F), its right side (R), and how upright it is.
local function orient(car)
  local p = try("ENTITY::GET_ENTITY_COORDS", car, true)
  local a = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, AHEAD)
  local u = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, ABOVE)
  if type(p) ~= "table" or type(a) ~= "table" or type(u) ~= "table" then return nil end
  local F = flat(a.x - p.x, a.y - p.y)
  if not F then return nil end
  return {p = p, F = F, R = {x = F.y, y = -F.x, z = 0.0}, up = u.z - p.z}
end

-- ---- pushes --------------------------------------------------------------------------------------------------------

-- Along the world's axes, at its middle.
local function shove(d, dv)
  if math.abs(dv) < 1e-4 then return end
  try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", S.car, 1, {x = d.x * dv, y = d.y * dv, z = 0.0}, false, false,
    true, false)
end

-- Turns it to the right with U m/s at the nose and the other way at the tail. The push is in the boat's own axes, where
-- it is made is along the world's (Vice Wheelie's recordings).
local function twist(F, u)
  if math.abs(u) < 1e-4 then return end
  local at = {x = F.x * ARM, y = F.y * ARM, z = 0.0}
  try("ENTITY::APPLY_FORCE_TO_ENTITY", S.car, 1, {x = u, y = 0.0, z = 0.0}, at, 0, true, true, true, false, true)
  try("ENTITY::APPLY_FORCE_TO_ENTITY", S.car, 1, {x = -u, y = 0.0, z = 0.0}, {x = -at.x, y = -at.y, z = 0.0}, 0, true,
    true, true, false, true)
end

-- Keeps its turning speed to S.want, which changes by QUICKENS rad/s2 now. LOW, HIGH: the push's limits.
local function turn(dt, quickens, low, high, share)
  local got = S.yawWas and (S.yaw - S.yawWas) / dt or 0
  S.turnF = clamp(S.turnF + SETTLE * (quickens + FOLLOW * (S.want - S.yaw) - got), low, high)
  twist(S.o.F, clamp(S.turnF * share * dt * INERTIA / (2 * ARM), -PUSH_MOST, PUSH_MOST))
end

-- ---- driving -------------------------------------------------------------------------------------------------------

-- Pushes along the nose until it gathers speed as asked: hard from a stand, nothing left over at the top speed.
local function speedUp(dt, i, share)
  if i.throttle < 0.05 or i.brake > 0.1 then S.f = math.max(0, S.f - 40 * dt) return end
  local top = set.airboat_speed / 3.6 * (S.surface == "land" and set.airboat_land / 100 or 1)
  local r = math.max(i.ahead, 0) / top
  local most = MOST_REST + (MOST_FAST - MOST_REST) * clamp(i.ahead / 15, 0, 1)
  S.f = clamp(S.f + GAIN * dt * (set.airboat_push * (i.throttle - r * r) - i.acc), 0, most)
  shove(S.o.F, S.f * share * dt)
end

local function steer(dt, i, share)
  local held = i.x ~= 0
  -- a fan turns a boat only with way on it or with the throttle down; at speed it turns no harder than LAT
  local way = clamp(math.max(math.abs(i.ahead) / 8, 0.6 * i.throttle), 0, 1)
  local goal = i.x * math.min(set.airboat_steering * RAD * way, LAT / math.max(i.speed, 1))
  if i.ahead < -1 then goal, held = 0, false end   -- (backwards it is the game's)
  local was = S.want
  S.want = S.want + (goal - S.want) * math.min(1, dt / 0.15)
  if not held and math.abs(S.want) < 2 * RAD then
    S.want, S.turnF = 0, 0  -- (the stick let go and the turn over: the game's again)
  elseif held then
    -- (only ever the way that is steered: where the game turns it more than that by itself, let it)
    turn(dt, (S.want - was) / dt, i.x > 0 and 0 or -TURN_MOST, i.x > 0 and TURN_MOST or 0, share)
  else
    turn(dt, (S.want - was) / dt, -TURN_MOST, TURN_MOST, share)
  end
  if i.speed > 3 then shove(S.o.R, clamp(-set.airboat_grip * i.side, -GRIP_MOST, GRIP_MOST) * share * dt) end
end

-- ---- the spin ------------------------------------------------------------------------------------------------------

local function endSpin(now, why)
  local s = S.spin
  S.spin, S.f, S.spinRest = nil, 0, now + SPIN.REST_MS
  vh.log(string.format("%s: spin %d to the %s, %s: %.0f degrees in %.1f s (the nose %.0f), %.0f km/h before and " ..
    "%.0f after, pushed at most %.0f m/s2", TAG, s.n, s.dir > 0 and "right" or "left", why, s.turned / RAD, s.t,
    s.round / RAD, s.v0 * 3.6, s.speed * 3.6, s.most))
end

-- The handbrake pressed with the stick hard over, at speed, on water. The button has to come up between two.
local function maySpin(now, i)
  local pressed = i.button and not S.buttonWas
  S.buttonWas = i.button
  if not (pressed and set.airboat_spins and math.abs(i.x) >= SPIN.STICK) then return end
  if S.surface ~= "water" or i.ahead < SPIN.SPEED or now < (S.spinRest or 0) or S.o.up < 0.85 or host.busy() then
    return
  end
  S.count = S.count + 1
  local rate = set.airboat_spin_speed * RAD
  S.spin = {n = S.count, dir = i.x > 0 and 1 or -1, turned = 0, round = 0, t = 0, v0 = i.speed, speed = i.speed,
    along = 0, aside = 0, most = 0, d = flat(S.v.x, S.v.y), rate = rate,
    lasts = 2 * math.pi / rate + rate / (2 * SPIN.UP) + rate / (2 * SPIN.DOWN)}
  S.turnF = 0
end

local function spinFrame(now, dt, i, share)
  local s = S.spin
  local slow = i.speed < SPIN.SLOW
  local d = not slow and flat(S.v.x, S.v.y) or s.d
  -- how far the nose has come round, reckoned from the way the boat goes: it ends pointing there. (Nearly at rest that
  -- way means nothing, and only the nose counts.)
  local bend = math.asin(clamp(s.d.y * d.x - s.d.x * d.y, -1, 1))  -- (to the right)
  s.turned, s.round = s.turned + s.dir * (S.yaw * dt - bend), s.round + s.dir * S.yaw * dt
  s.t, s.speed, s.d = s.t + dt, i.speed, d
  local left = math.min(2 * math.pi - s.turned, SPIN.MOST - s.round)
  if left < 0.12 then return endSpin(now, "done") end
  if S.surface == "land" or S.airFor > 0.3 then return endSpin(now, "off the water") end
  if S.o.up < 0.7 then return endSpin(now, "leaning too far") end
  if s.t > 1.8 * s.lasts then return endSpin(now, "too long") end
  -- (let go in the first quarter it is only a slide)
  if s.turned < SPIN.COMMIT and (not i.button or i.x * s.dir < 0.3) then return endSpin(now, "let go") end
  local goal = s.dir * math.min(s.rate, math.sqrt(2 * SPIN.DOWN * left))
  local step = clamp(goal - S.want, -SPIN.UP * dt, SPIN.UP * dt)
  S.want = S.want + step
  turn(dt, step / dt, -TURN_MOST, TURN_MOST, share)
  -- it slides on the way it went and loses speed evenly: what the water does to a boat that is sideways is pushed
  -- back, and what is still missing is put right along its path (d) and across it (q)
  local q = {x = d.y, y = -d.x, z = 0.0}
  local loss = s.v0 * set.airboat_spin_cost / 100 / s.lasts
  local least = s.v0 * (1 - set.airboat_spin_cost / 100)
  if i.speed < 0.9 * least then loss = 0 end   -- (no slower than it is to come out)
  local g = SPIN.GAIN * dt
  s.along = clamp(s.along + g * (-loss - (S.acc and dot(S.acc, d) or 0)), -SPIN.TRIM, SPIN.TRIM)
  s.aside = slow and 0 or clamp(s.aside + g * (0 - (S.acc and dot(S.acc, q) or 0)), -SPIN.TRIM, SPIN.TRIM)
  -- (less of the keel's share while it goes faster than it should by now: a boat the water holds less than claus's)
  local due = math.max(least, s.v0 - s.v0 * set.airboat_spin_cost / 100 / s.lasts * s.t)
  local k = SPIN.KEEL * i.side * clamp(1 - (i.speed - due - 1) / 2, 0, 1)
  local px = S.o.R.x * k + d.x * s.along + q.x * s.aside
  local py = S.o.R.y * k + d.y * s.along + q.y * s.aside
  local size = math.sqrt(px * px + py * py)
  local most = math.min(1, SPIN.PUSH / math.max(size, 1e-6))
  s.most = math.max(s.most, math.min(size, SPIN.PUSH))
  shove({x = px * most, y = py * most}, share * dt)
end

-- ---- the frame -----------------------------------------------------------------------------------------------------

local function endDrive()
  if not S.driving then return end
  if S.spin then endSpin(vh.ticks(), "out of the boat") end
  local b = S.best
  vh.log(string.format("%s: drove a %s; fastest on water %.0f km/h, on land %.0f", TAG, S.name or "?", b.water * 3.6,
    b.land * 3.6))
  S.driving, S.clock = false, nil
  forget()
end

-- Four times a second: which vehicle, and is he at its wheel?
local function findBoat(now)
  S.lookedAt = now
  local _, car, driving = host.seat()
  if car ~= S.car then
    endDrive()
    S.car, S.name = car, nil
    if car then
      local good, name = pcall(vh.model_name, vh.model_key(car))
      S.name = good and type(name) == "string" and name:lower() or nil
    end
  end
  local mine = driving and S.name ~= nil and host.boats[S.name] == true and
    try("ENTITY::IS_ENTITY_DEAD", car) ~= true
  if mine and not S.driving then
    S.driving, S.bumps, S.resting, S.buttonWas = true, 0, false, true
    S.best = {water = 0, land = 0}
    forget()
    vh.log(TAG .. ": driving a " .. S.name)
    host.first()
  elseif not mine then
    endDrive()
  end
end

-- The time the game's world went on by since the last reading, seconds. Scripts miss some of the game's frames.
local function timeStep()
  local ft = number(try("MISC::GET_FRAME_TIME"))
  if ft <= 0 then ft = 1 / 60 end
  if not vh.has("game_time") then return ft end
  local t = vh.game_time()
  local gone = S.clock and (t - S.clock) / 1000 or nil
  S.clock = t
  if not gone then return ft end
  if gone <= 0 then return S.runs and 0 or ft end  -- (a clock that has never moved isn't gone by)
  S.runs = true
  return gone > 1.6 * ft and gone or ft
end

-- What it is on: "water", "land" or "air". Ten times a second, and a hop over a wave isn't air yet.
local function lookDown(now, dt)
  if now - S.lookAt >= 100 then
    S.lookAt = now
    S.submerged = number(try("ENTITY::GET_ENTITY_SUBMERGED_LEVEL", S.car))
    S.inWater = try("ENTITY::IS_ENTITY_IN_WATER", S.car) == true
    S.height = number(try("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", S.car, false))
  end
  local falls = S.acc ~= nil and S.acc.z < -6
  local on
  if S.submerged > 0 or S.inWater then on = "water"
  elseif S.height < 1.5 then on = "land"
  elseif not falls then on = "water" end    -- (nothing under it and it doesn't fall: a hull that hardly dips in)
  S.airFor = on and 0 or S.airFor + dt
  if on then S.surface = on elseif S.airFor > 0.15 or not S.surface then S.surface = "air" end
end

local function inputs(pad)
  local x = pad and number(pad.lx) or 0
  if math.abs(x) < DEAD then x = number(try("PAD::GET_CONTROL_NORMAL", 0, LR)) end
  x = clamp((math.abs(x) - DEAD) / (1 - DEAD), 0, 1) ^ 1.3 * (x < 0 and -1 or 1)
  local throttle, brake = pad and number(pad.rt) or 0, pad and number(pad.lt) or 0
  if throttle < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, ACCELERATE) == true then throttle = 1 end
  if brake < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, BRAKE) == true then brake = 1 end
  return {x = x, throttle = clamp(throttle, 0, 1), brake = clamp(brake, 0, 1),
    button = pad ~= nil and pad.a == true or try("PAD::IS_CONTROL_PRESSED", 0, HANDBRAKE) == true}
end

-- The pushes checked: the boat flung about, three times in a drive, and they rest until he gets in again.
local function flung(jump)
  if try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", S.car) == true then return end
  S.bumps = S.bumps + 1
  vh.log(string.format("%s: its speed changed by %.1f m/s at once with nothing hit (push %.1f)", TAG, jump, S.f))
  S.f, S.turnF = 0, 0
  if S.bumps >= 3 then
    S.resting, S.spin = true, nil
    vh.log(TAG .. ": the pushes rest until he gets in again")
  end
end

local function driveFrame(now, dt, pad)
  local o, was = orient(S.car), S.o
  if not o then return forget() end
  if not was or dt > 0.25 then forget() S.o = o return end
  S.o = o
  local v = {x = (o.p.x - was.p.x) / dt, y = (o.p.y - was.p.y) / dt, z = (o.p.z - was.p.z) / dt}
  if dot(v, v) > 120 * 120 then forget() return end  -- (put somewhere else)
  -- Its way in a frame over the frame's time is its speed, and round a pause or a hitch the two are a frame apart: it
  -- stands for one, or goes two frames' way in one. That is over by the next frame, a real blow isn't: so a jump is
  -- let pass, with no push, and only counts if the new speed is still there two frames on. (Nor is there one to count
  -- just after a pause, when the first speed seen may be such a one.)
  local jump = S.v and math.sqrt((v.x - S.v.x) ^ 2 + (v.y - S.v.y) ^ 2) or 0
  S.news = S.news + 1
  if jump >= 4 + 60 * dt then
    S.odd = S.odd + 1
    if S.odd <= 2 then return end
    if S.news > 6 then flung(jump) end
    S.v, S.acc = v, nil
  end
  S.odd = 0
  S.yawWas = S.yaw
  S.yaw = math.asin(clamp(was.F.y * o.F.x - was.F.x * o.F.y, -1, 1)) / dt   -- to the right, rad/s
  if S.v then
    local a = {x = (v.x - S.v.x) / dt, y = (v.y - S.v.y) / dt, z = (v.z - S.v.z) / dt}
    local k = math.min(1, dt / 0.08)
    local A = S.acc or {x = 0, y = 0, z = 0}
    S.acc = {x = A.x + (a.x - A.x) * k, y = A.y + (a.y - A.y) * k, z = A.z + (a.z - A.z) * k}
  end
  S.v = v
  lookDown(now, dt)

  local i = inputs(pad)
  i.speed, i.ahead, i.side = math.sqrt(v.x * v.x + v.y * v.y), dot(v, o.F), dot(v, o.R)
  i.acc = S.acc and dot(S.acc, o.F) or 0
  local b = S.best
  if b[S.surface] then b[S.surface] = math.max(b[S.surface], i.speed) end
  if not S.resting then
    local share = clamp((o.up - 0.6) / 0.3, 0, 1)  -- (none for one that leans over)
    if not S.spin then maySpin(now, i) end
    if S.spin then
      spinFrame(now, dt, i, share)
    elseif S.surface == "air" then
      S.turnF, S.want = 0, S.yaw
    else
      speedUp(dt, i, share)
      steer(dt, i, share)
    end
  else
    S.spin, S.f, S.turnF, S.want = nil, 0, 0, 0
  end
end

local P = {}
function P.driving() return S.driving end
function P.frame(now, pad)
  if now - S.lookedAt >= 250 then findBoat(now) end
  if not S.driving then return end
  local dt = timeStep()
  if dt > 0 then driveFrame(now, dt, pad) end
end
function P.rest()
  endDrive()
  S.car, S.lookedAt = nil, -1e9
end
function P.inside() return S end

function M.start(h)
  host, TAG, set = h, h.tag, h.set
  return P
end

return M
