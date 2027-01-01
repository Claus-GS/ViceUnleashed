-- Stunts: turns a plane or a helicopter while the stunt button is held. This is Vice Stunts 0.2.0's flying, its turning
-- and its numbers as they were; stunts.lua is its host.
--
--   local part = require("stuntfly").start(host)
--   host.tag                   what its log lines begin with
--   host.settings              the player's settings as a table (or nil)
--   host.seat()                the player, the vehicle he uses and whether he is at its controls
--   host.held(pad)             is the stunt button down?
--   host.busy()                a menu is open: no stunt begins, and one that is going on ends
--   host.least()               no stunt begins lower than this, metres above the ground (nil: at any height)
--   host.phone()               is the phone out?
--   host.note(text)            shows a notice
--   host.first(kind)           he has just taken the controls
--   host.momentum()            (may be left out) what a helicopter's stunts cost it in speed and height, 0 to 1
--   host.score()               (may be left out) false: the notice at the end of a stunt isn't wanted
--   host.feels()               (may be left out) false: nobody wants to know how hard it pulls
--   part.frame(now, pad)       on every frame. pad: C.pad()'s answer, asked for only while part.flying() isn't nil
--   part.flying()              "helicopter", "plane" or nil
--   part.load()                how hard a helicopter pulls in a stunt and for a moment after it: 0 (as in level flight)
--                              to 1 (nearly 4 g)
--   part.rest()                instead of frame(): off for now, as if he flew nothing
--   part.stop()                the mod unloads or has failed
--
-- How it turns one: two equal and opposite pushes at the ends of the aircraft, as Vice Wheelie does with a bike. They
-- turn it and don't move it. If the game takes no notice of them, the turning speed is set directly instead. In a
-- helicopter a third, soft push at its middle takes the speed and the height a stunt costs ("momentum"). Nothing
-- else in the game is set, no button is kept from it, and nothing is done while the button is up.
-- The game's own drones (dzy...) are left alone: Vice Drone flies those.

local M = {}

local KINDS = {}
for _, n in ipairs({"buzzard", "cargobob", "crake", "maverick", "polmav", "seasparrow", "supervolito", "swift",
  "valkyrie", "volatus"}) do KINDS[n] = "helicopter" end
for _, n in ipairs({"216cstreamer", "dodo", "duster", "duster2", "jet", "jet2", "lazer", "mallard", "mammatus",
  "nimbus", "shamal"}) do KINDS[n] = "plane" end
M.KINDS = KINDS

-- How much an aircraft weighs in the hand: 1 for the light ones, less for one that takes its time.
local WEIGHT = {volatus = 0.9, swift = 0.9, crake = 0.9, valkyrie = 0.75, cargobob = 0.6, mallard = 0.85, dodo = 0.9,
  mammatus = 0.9, nimbus = 0.65, shamal = 0.65, ["216cstreamer"] = 0.65, jet = 0.4, jet2 = 0.4}

-- The pushes are made ARM metres from the middle. INERTIA: how hard the lightest turns about its two axes (the square
-- of the radius its weight sits at, m2). From the first flights' log, 2026-12-28: a Mallard's roll 0.92, its nose about
-- 4; a Volatus' roll about 2.4, its nose about 11. The control below settles on what one really needs, as long as it
-- doesn't turn more than three times as easily as this says.
local ARM = {p = 2.5, r = 1.5}
local INERTIA = {plane = {p = 3, r = 0.8}, helicopter = {p = 6, r = 1.5}}
local BIG = {jet = 12, jet2 = 12, nimbus = 3, shamal = 3, ["216cstreamer"] = 3, cargobob = 3, valkyrie = 1.5}

local RAD = math.pi / 180
local G = 9.81
local DEAD = 0.25                                -- stick movement that asks for nothing
local ALOFT, ALOFT_UNSURE = 3, 15              -- m: in the air from here up, by the game's word or without it
local SETTLE = 0.35                              -- how much of what is missing is put right in one frame
local FOLLOW = 6                                 -- 1/s: how firmly it is kept to the turning speed it should have
local MOST = 90                                  -- rad/s2: the most turning acceleration asked for
local PUSH_MOST = 5                              -- m/s at each end in one frame
local EASE = 5                                   -- 1/s: how it gathers turning speed and loses it (about 0.8 s)
local SLOW = 2.6                                 -- rad/s2: how a helicopter that comes round by itself slows down
local BARREL = 0.15                              -- a roll goes round a little barrel: so much nose up for each roll
local G_MOST = 6                                 -- a plane's loop pulls no more than this many g
local PLANE_SPEED = 20                           -- m/s: below it a plane isn't turned
local FINISH_MOST, BRAKE_MOST = 6000, 900        -- ms
-- Upside down: it may gather speed downwards with this many g, up to so many m/s; how firmly and how hard it is held
local FALL, FALL_FAST, FALL_GAIN, FALL_MOST = 0.35, 12, 20, 80

-- What a helicopter's stunt costs with all of the momentum. Of the speed it went in with it may keep this much less for
-- each whole turn (but never less than IDLE, m/s), and what it has over that is taken softly: BLEED of it in a second,
-- m/s2 at most BLEED_MOST. Upside down it is drawn down by up to SINK g, to SINK_FAST m/s, and not near the ground (LOW
-- to HIGH metres). The speed it still has carries it over: with CARRY m/s it hardly sinks more than without.
local TURN_COST, IDLE, BLEED, BLEED_MOST = 0.45, 6, 2.5, 12
local SINK, SINK_FAST, CARRY, LEAST_SINK, LOW, HIGH = 0.8, 20, 32, 0.1, 20, 60
-- What is felt of it: from PULL g up, whole at PULL_FULL; how soon it comes and goes (s); how long after a stunt (ms)
local PULL, PULL_FULL, PULL_IN, PULL_OUT, TAIL = 1.5, 3.8, 0.08, 0.25, 3000

local cfg = {helicopter_flip = 100, helicopter_roll = 90, plane_loop = 75, plane_roll = 130, smoothness = 1,
  invert_pitch = false, finish_flip = true, hold_height = true}
-- (least and most of the numbers)
local RANGE = {helicopter_flip = {40, 360}, helicopter_roll = {40, 360}, plane_loop = {30, 240},
  plane_roll = {40, 400}, smoothness = {0.3, 3}}

local host, TAG
local PITCH, ROLL = 0xE67E1E57, 0x3C8AB570       -- the game's own flight sticks (AVIator's names for them)
local AHEAD, ABOVE = {x = 0.0, y = 1.0, z = 0.0}, {x = 0.0, y = 0.0, z = 1.0}

local S = {
  car = nil, kind = nil, name = nil, flying = false, lookedAt = -1e9,
  o = nil, clock = nil,                          -- the last reading of where it points, and the game's clock then
  w = {p = 0, r = 0, y = 0},                     -- turning speed: nose up, right side down, nose left (rad/s)
  st = nil,                                      -- the stunt going on
  spin = false, dead = false,                    -- pushes don't work here; neither does the other way
  wait = false,                                  -- the button has to come up first
  trail = {}, vx = 0, vy = 0, vz = 0,
  acc = nil, before = nil, load = 0, tail = -1e9,  -- its acceleration, its speed a reading ago, how hard it pulls
  leaves = false,                                -- the game has said of an aircraft that it is in the air
  toldLow = -1e9, count = 0,
}

-- ---- small things --------------------------------------------------------------------------------------------------

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function sub(a, b) return {x = a.x - b.x, y = a.y - b.y, z = a.z - b.z} end
local function cross(a, b)
  return {x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x}
end
local function norm(a)
  local l = math.sqrt(dot(a, a))
  if l < 1e-6 or l ~= l then return nil end
  return {x = a.x / l, y = a.y / l, z = a.z / l}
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

-- Where the aircraft is and points: ahead, right, up.
local function orient(car)
  local p = try("ENTITY::GET_ENTITY_COORDS", car, true)
  local a = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, AHEAD)
  local u = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, ABOVE)
  if type(p) ~= "table" or type(a) ~= "table" or type(u) ~= "table" then return nil end
  local F, U = norm(sub(a, p)), norm(sub(u, p))
  local R = F and U and norm(cross(F, U))
  if not R then return nil end
  return {p = p, F = F, R = R, U = cross(R, F)}
end

-- How fast it turned about its own axes between two readings.
local function turnRate(a, b, dt)
  local function part(x) return math.asin(clamp(x / 2, -1, 1)) / dt end
  return {p = part(dot(b.F, a.U) - dot(b.U, a.F)), y = part(dot(b.R, a.F) - dot(b.F, a.R)),
    r = part(dot(b.U, a.R) - dot(b.R, a.U))}
end

local function height(o)
  local h = try("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", S.car, false)
  return type(h) == "number" and h or o.p.z
end

-- ---- turning -------------------------------------------------------------------------------------------------------

local PUSH, CENTRE, SPIN = "ENTITY::APPLY_FORCE_TO_ENTITY", "ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS",
  "ENTITY::SET_ENTITY_ANGULAR_VELOCITY"

-- Two pushes of DV m/s, up at the end the arrow D (one of its axes, in the world) points at, down at the other. The
-- push is in the aircraft's own axes, where it is made is along the world's (Vice Wheelie's recordings).
local function pair(d, arm, dv)
  if math.abs(dv) < 1e-4 then return end
  local at = {x = d.x * arm, y = d.y * arm, z = d.z * arm}
  local back = {x = -at.x, y = -at.y, z = -at.z}
  try(PUSH, S.car, 1, {x = 0.0, y = 0.0, z = dv}, at, 0, true, true, true, false, true)
  try(PUSH, S.car, 1, {x = 0.0, y = 0.0, z = -dv}, back, 0, true, true, true, false, true)
end

-- The turning speed it is to have moves to WANT as a heavy thing would: gently at first, and gently to a stop.
local function ease(axis, want, dt)
  local s, k = S.st, EASE * (WEIGHT[S.name] or 1) / cfg.smoothness
  s.speedUp[axis] = s.speedUp[axis] + (k * k * (want - s.ref[axis]) - 2 * k * s.speedUp[axis]) * dt
  s.ref[axis] = s.ref[axis] + s.speedUp[axis] * dt
end
-- The same in a straight line, for a helicopter that has to be upright at a given place.
local function glide(axis, want, dt)
  local s, most = S.st, 1.3 * SLOW * dt
  s.speedUp[axis] = clamp(want - s.ref[axis], -most, most) / dt
  s.ref[axis] = s.ref[axis] + s.speedUp[axis] * dt
end

-- Keeps the aircraft to s.ref. How strongly it takes a push, how hard it pulls itself level and what the air takes
-- isn't known beforehand and differs between aircraft: the push of the last frame is changed by what is missing from
-- the turning it gave.
local function turn(o, dt)
  local s = S.st
  if S.spin then
    local p, r, y = s.ref.p, s.ref.r, S.w.y
    try(SPIN, S.car, {x = o.R.x * p + o.F.x * r + o.U.x * y, y = o.R.y * p + o.F.y * r + o.U.y * y,
      z = o.R.z * p + o.F.z * r + o.U.z * y})
    return
  end
  for _, a in ipairs({"p", "r"}) do
    local got = s.was and (S.w[a] - s.was[a]) / dt or 0
    local should = s.speedUp[a] + FOLLOW * (s.ref[a] - S.w[a])
    s.f[a] = clamp(s.f[a] + SETTLE * (should - got), -MOST, MOST)
  end
  s.was = {p = S.w.p, r = S.w.r}
  local big, inertia = BIG[S.name] or 1, INERTIA[S.kind]
  pair(o.F, ARM.p, clamp(s.f.p * dt * inertia.p * big / (2 * ARM.p), -PUSH_MOST, PUSH_MOST))
  pair(o.R, ARM.r, clamp(-s.f.r * dt * inertia.r * big / (2 * ARM.r), -PUSH_MOST, PUSH_MOST))
end

-- Upside down a helicopter falls, and its rotor pushes it at the ground with about 2 g (a Volatus' log). How fast it
-- may fall is reckoned from when it went over, as a loop that is flown well sinks; what goes beyond is pushed back.
-- It never lifts.
local function holdHeight(o, dt)
  local s = S.st
  if S.kind ~= "helicopter" or not cfg.hold_height or o.U.z > 0.5 then s.fall = nil return end
  s.fall = s.fall or math.min(S.vz, 0)
  s.fall = math.max(s.fall - FALL * G * dt, math.min(s.fall, -FALL_FAST))
  local over = s.fall - 1 - S.vz
  if over <= 0 then return end
  local dv = math.min(over * FALL_GAIN, FALL_MOST) * dt
  s.lift, s.lifted = dv, s.lifted + dv
  try(CENTRE, S.car, 1, {x = 0.0, y = 0.0, z = dv}, false, false, true, false)
end

-- What a helicopter's stunt costs: speed for every degree it turns, and height while its rotor points at the ground.
-- The turning stays as it is: both pushes are made at its middle, along the world's axes.
local function spend(o, dt)
  local much = S.kind == "helicopter" and host.momentum and host.momentum() or 0
  if much <= 0 then return end
  local s, fast = S.st, math.sqrt(S.vx * S.vx + S.vy * S.vy)
  local rate = math.min(math.sqrt(S.w.p * S.w.p + S.w.r * S.w.r), 2 * math.pi)
  s.keep = math.max((s.keep or fast) * (1 - TURN_COST * much) ^ (rate * dt / (2 * math.pi)), IDLE)
  -- (only on the way out of a turn: on the way over the rotor pushes it back and then ahead by as much, and holding one
  -- of the two would leave it the other)
  local round = math.max(math.abs(s.turned.p), math.abs(s.turned.r)) > math.pi
  local out = round and clamp(o.U.z / 0.5, 0, 1) or 0
  local off = clamp((fast - s.keep) * BLEED, 0, BLEED_MOST) * out * much * dt
  s.spent = s.spent + off
  local down = 0
  if o.U.z < 0 and S.vz > -SINK_FAST then
    local room = clamp((s.h - LOW) / (HIGH - LOW), 0, 1)
    local carried = 1 - (1 - LEAST_SINK) * clamp(s.keep / CARRY, 0, 1)
    down = SINK * much * G * -o.U.z * room * carried * clamp((S.vz + SINK_FAST) / 5, 0, 1) * dt
    if s.fall then s.fall = s.fall - down end  -- (or holdHeight would take it back)
  end
  if off < 1e-4 and down < 1e-4 then return end
  off = off / math.max(fast, 1)
  try(CENTRE, S.car, 1, {x = -S.vx * off, y = -S.vy * off, z = -down}, false, false, true, false)
end

-- ---- a stunt -------------------------------------------------------------------------------------------------------

local function begin(now, o)
  S.count = S.count + 1
  S.st = {n = S.count, at = now, phase = "turn", axis = nil, ref = {p = S.w.p, r = S.w.r}, speedUp = {p = 0, r = 0},
    f = {p = 0, r = 0}, lift = 0, lifted = 0, sx = 0, sy = 0, h = height(o), speed = 0, z0 = o.p.z, low = o.p.z,
    spent = 0, hardest = 0, turned = {p = 0, r = 0}, most = {p = 0, r = 0}, tried = 0, got = 0}
  local s = S.st
  -- (a "has hit something" that is already there before the stunt says nothing about the stunt)
  s.hitBefore = try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", S.car) == true
end

local function finished(why)
  local s = S.st
  S.st = nil
  local p, r = s.turned.p / (2 * math.pi), s.turned.r / (2 * math.pi)
  local n, name
  if math.abs(p) >= math.abs(r) then
    n = math.floor(math.abs(p) + 0.2)
    name = S.kind == "plane" and (p > 0 and "Loop" or "Outside loop") or p > 0 and "Backflip" or "Frontflip"
  else
    n = math.floor(math.abs(r) + 0.2)
    name = r > 0 and "Roll to the right" or "Roll to the left"
  end
  local secs, lost = (vh.ticks() - s.at) / 1000, s.z0 - s.low
  vh.log(string.format("%s: stunt %d in a %s, %s: %.0f degrees of pitch, %.0f of roll in %.1f s; fastest %.0f and " ..
    "%.0f degrees a second; %.0f m lost at the lowest; %s; rotor held off by %.0f m/s; " ..
    "momentum took %.0f m/s; pulled %.1f g at the most", TAG, s.n,
    S.name or "?", why,
    s.turned.p / RAD, s.turned.r / RAD, secs, s.most.p / RAD, s.most.r / RAD, lost,
    S.spin and "turning speed set" or "pushes", s.lifted, s.spent, s.hardest))
  if n > 0 and not (host.score and not host.score()) then
    host.note(string.format("%s%s, %.1f s, %.0f m lost", name, n > 1 and " x" .. n or "", secs, math.max(lost, 0)))
  end
end

-- What the player asks for: -1 to 1, nose up and right side down.
local function stick(pad)
  local x, up = pad and pad.lx or 0, -(pad and pad.ly or 0)
  if math.abs(x) < DEAD and math.abs(up) < DEAD then  -- (the keyboard, or a pad the game alone reads)
    local r, p = try("PAD::GET_CONTROL_NORMAL", 0, ROLL), try("PAD::GET_CONTROL_NORMAL", 0, PITCH)
    x, up = type(r) == "number" and r or 0, type(p) == "number" and p or 0
  end
  if cfg.invert_pitch then up = -up end
  local function out(v)
    v = clamp(v, -1, 1)
    local a = math.abs(v)
    if a < DEAD then return 0 end
    a = (a - DEAD) / (1 - DEAD)
    return a * (0.5 + 0.5 * a) * (v < 0 and -1 or 1)  -- (a little stick is a slow roll)
  end
  return out(x), out(up)
end

-- How far a helicopter is from upright about the axis it flips on, -pi to pi, positive on the way over.
local function over(o, axis)
  if axis == "p" then return math.atan(o.F.z, o.U.z) end
  return math.atan(-o.R.z, o.U.z)
end

-- Still well over to some side when it should be done: a flip and a roll one after the other leave it so.
local function tilted(o) return cfg.finish_flip and o.U.z < 0.6 end

-- The button came up (or the stick went back to the middle).
local function letGo(now, o, clean)
  local s = S.st
  s.phaseAt = now
  if S.kind == "plane" or not s.axis then s.phase = "brake" return end
  local w = S.w[s.axis]
  local here = over(o, s.axis)
  local at = here + w * 0.4
  -- (on its back or about to be, or past that and on the way up again)
  if clean and cfg.finish_flip and (math.abs(at) > 90 * RAD or o.U.z < 0 or
      here * w < 0 and math.abs(w) > 1 and math.abs(here) > 12 * RAD) then
    s.phase, s.dir = "finish", w >= 0 and 1 or -1
    if math.abs(w) < 0.5 then s.dir = here >= 0 and 1 or -1 end
  else
    s.phase = clean and tilted(o) and "level" or "brake"
  end
end

-- Neither the pushes nor (then) the turning speed turn it: the other way is tried, and then none.
local function watch(axis, dt)
  local s = S.st
  local want, w = s.ref[axis], S.w[axis]
  if math.abs(want) < 0.5 then return end
  s.tried = s.tried + dt
  s.got = math.max(s.got, w * want / math.abs(want))
  if s.tried < 1 or s.got > 0.15 * math.abs(want) + 0.1 then return end
  s.tried, s.got = 0, 0
  if not S.spin then
    S.spin = true
    vh.log(TAG .. ": the pushes don't turn a " .. (S.name or "?") .. ": its turning speed is set instead")
  else
    S.dead = true
    vh.log(TAG .. ": nothing turns a " .. (S.name or "?") .. ": no stunts in this one")
    host.note(TAG .. ": this aircraft can't be turned, see ViceHook.log")
  end
end

-- How fast it may turn now, rad/s. A loop is slow over the top and quick at the bottom, as it is when the aircraft
-- has lost speed on the way up and gains it on the way down. One that flies fast needs more room for it; the speed that
-- momentum took counts as well, so that it turns as it does without.
local function flipRate(o)
  local heavy = 0.6 + 0.4 * (WEIGHT[S.name] or 1)
  if S.kind == "helicopter" then
    local quick = clamp((S.st.speed + S.st.spent) / 50, 0, 1)
    return cfg.helicopter_flip * RAD * heavy * (0.82 + 0.18 * o.U.z) * (1 - 0.3 * quick)
  end
  local most = G_MOST * G / math.max(S.st.speed, PLANE_SPEED)
  return math.min(cfg.plane_loop * RAD * heavy, most) * (0.8 + 0.2 * o.U.z)
end
local function rollRate()
  local heavy = 0.6 + 0.4 * (WEIGHT[S.name] or 1)
  return (S.kind == "helicopter" and cfg.helicopter_roll or cfg.plane_roll) * RAD * heavy
end

local function stuntFrame(now, dt, o, pad, held)
  local s = S.st
  local sx, sy = stick(pad)
  s.sx, s.sy, s.lift = sx, sy, 0
  s.low = math.min(s.low, o.p.z)
  for _, a in ipairs({"p", "r"}) do
    s.turned[a] = s.turned[a] + S.w[a] * dt
    s.most[a] = math.max(s.most[a], math.abs(S.w[a]))
  end
  if now - (s.slowAt or -1e9) >= 100 then
    s.slowAt, s.h = now, height(o)
    local v = try("ENTITY::GET_ENTITY_SPEED", S.car)
    s.speed = type(v) == "number" and v or 0
  end
  local hit = try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", S.car) == true
  if hit and not s.hitBefore then
    S.wait, S.tail, S.load = true, -1e9, 0
    return finished("it hit something")
  end
  s.hitBefore = hit  -- (one from before the stunt is over: the next one counts)
  local heli = S.kind == "helicopter"
  local on = held and (sx ~= 0 or sy ~= 0) and not S.wait
  if on and s.phase ~= "turn" then s.phase = "turn" end
  if not on and s.phase == "turn" then
    letGo(now, o, true)
  end

  local want = {p = 0, r = 0}
  if s.phase == "turn" then
    local ax, ay = math.abs(sx), math.abs(sy)
    -- a helicopter does one thing at a time, or a flip ends up sideways: the axis the stick is furthest along
    if heli then
      if not s.axis or s.axis == "p" and ax > ay + 0.2 or s.axis == "r" and ay > ax + 0.2 then
        s.axis = ay >= ax and "p" or "r"
        s.tried, s.got = 0, 0
      end
      if s.axis == "p" then sx = 0 else sy = 0 end
    else
      s.axis = ay >= ax and "p" or "r"
    end
    want.p, want.r = sy * flipRate(o), sx * rollRate()
    if not heli and s.speed < PLANE_SPEED then want.p, want.r = 0, 0 end
    watch(s.axis, dt)
    if S.dead then return finished("it doesn't turn") end
  elseif s.phase == "finish" then
    -- on round to upright, slowing down in time
    local left = (-over(o, s.axis) * s.dir) % (2 * math.pi)
    if left < 6 * RAD or left > 300 * RAD or now - s.phaseAt > FINISH_MOST then
      s.phase, s.phaseAt = tilted(o) and "level" or "brake", now
    else
      want[s.axis] = s.dir * math.min(s.axis == "p" and flipRate(o) or rollRate(), math.sqrt(2 * SLOW * left))
    end
  end
  if s.phase == "level" then
    -- the shortest way to upright, whichever way that is
    local n, angle = cross(o.U, {x = 0, y = 0, z = 1}), math.acos(clamp(o.U.z, -1, 1))
    n = norm(n) or o.F
    if angle < 20 * RAD or now - s.phaseAt > 3000 then
      s.phase, s.phaseAt = "brake", now
    else
      local rate = math.min(rollRate(), math.sqrt(2 * SLOW * angle))
      want.p, want.r = dot(n, o.R) * rate, dot(n, o.F) * rate
    end
  end
  if s.phase == "brake" and (now - s.phaseAt > BRAKE_MOST or not heli and held or
      math.abs(s.ref.p) < 0.2 and math.abs(s.ref.r) < 0.2 and now - s.phaseAt > 100) then
    return finished("done")
  end
  -- (a plane whose stick is still over after the button came up is flown on with it: no slowing down)
  if s.phase == "brake" and not heli and (sx ~= 0 or sy ~= 0) then return finished("flown on") end

  -- a roll goes round a little barrel, nose up first, as they are flown; after a whole one the nose is where it was
  if (s.phase == "turn" or s.phase == "finish") and want.p == 0 then want.p = BARREL * math.abs(s.ref.r) end
  if s.phase == "finish" then
    glide(s.axis, want[s.axis], dt)
    local other = s.axis == "p" and "r" or "p"
    ease(other, want[other], dt)
  else
    ease("p", want.p, dt)
    ease("r", want.r, dt)
  end
  turn(o, dt)
  holdHeight(o, dt)
  spend(o, dt)
end

-- In the air, and not standing or rolling along? The game's own word for it, and a few metres of height with it, as a
-- wheel off the ground over a bump is no flight. While the game has never said it of anything, height alone counts.
local function aloft(h)
  local says = try("ENTITY::IS_ENTITY_IN_AIR", S.car) == true
  S.leaves = S.leaves or says
  return says and h >= ALOFT or not S.leaves and h >= ALOFT_UNSURE
end

-- Is there anything against a stunt beginning now?
local function against(now, o)
  if S.dead or S.wait or host.busy() then return true end
  local why = host.phone() and "the phone is out"
    or try("ENTITY::IS_ENTITY_DEAD", S.car) == true and "it is a wreck"
    or try("CAM::IS_GAMEPLAY_CAM_RENDERING") == false and "another camera shows (a cutscene, or another mod's)"
  if why then
    if why ~= S.toldWhy then vh.log(TAG .. ": no stunt now: " .. why) end
    S.toldWhy = why
    return true
  end
  local h, least = height(o), host.least()
  if least and h < least then
    if now - S.toldLow > 6000 then
      S.toldLow = now
      host.note(string.format("Too low for a stunt: %.0f m up at least", least))
    end
    S.wait = true  -- (climbing with the button down doesn't start one by surprise)
    return true
  end
  if not aloft(h) then return true end
  return false
end

-- ---- flying --------------------------------------------------------------------------------------------------------

local function endFlight()
  if not S.flying then return end
  if S.st then finished("out of the aircraft") end
  S.flying, S.o, S.trail, S.before, S.load, S.tail = false, nil, {}, nil, 0, -1e9
end

local function startFlight()
  S.flying, S.o, S.trail, S.vz, S.dead, S.spin, S.wait = true, nil, {}, 0, false, false, true
  host.first(S.kind)
end

-- Four times a second: which vehicle, and is he at its controls?
local function findCraft(now)
  S.lookedAt = now
  local _, car, drives = host.seat()
  if car ~= S.car then
    endFlight()
    S.car, S.kind, S.name = car, nil, nil
    if car then
      local good, name = pcall(vh.model_name, vh.model_key(car))
      S.name = good and type(name) == "string" and name:lower() or nil
      S.kind = S.name and KINDS[S.name] or nil
    end
  end
  local flies = S.kind ~= nil and drives == true
  if flies and not S.flying then startFlight() elseif not flies then endFlight() end
  if S.flying and not S.leaves then S.leaves = try("ENTITY::IS_ENTITY_IN_AIR", car) == true end
end

-- The time the game's world went on by since the last reading, seconds. Scripts miss some of the game's frames.
local function timeStep()
  local ft = try("MISC::GET_FRAME_TIME")
  ft = type(ft) == "number" and ft > 0 and ft or 1 / 60
  if not vh.has("game_time") then return ft end
  local t = vh.game_time()
  local gone = S.clock and (t - S.clock) / 1000 or nil
  S.clock = t
  if not gone then return nil end
  if gone <= 0 then return S.runs and 0 or ft end  -- (a clock that has never moved isn't gone by)
  S.runs = true
  return gone > 1.6 * ft and gone or ft
end

-- How fast it goes and climbs, from where it was over the last tenth of a second.
local function climbRate(o, dt)
  local t = S.trail
  S.time = (S.time or 0) + dt
  t[#t + 1] = {t = S.time, x = o.p.x, y = o.p.y, z = o.p.z}
  while #t > 2 and S.time - t[2].t >= 0.08 do table.remove(t, 1) end
  local span = S.time - t[1].t
  if #t < 2 or span <= 0 then return end
  S.vx, S.vy, S.vz = (o.p.x - t[1].x) / span, (o.p.y - t[1].y) / span, (o.p.z - t[1].z) / span
end

-- How hard it pulls: what those aboard weigh, in g, from how its speed changes. 0 to 1, soft on the way in and out.
local function feel(now, dt)
  local t, was = S.trail, S.before
  local full = #t > 1 and S.time - t[1].t >= 0.06  -- (from less the speed isn't known well enough)
  S.before = full and {x = S.vx, y = S.vy, z = S.vz} or nil
  local pull = 1
  if full and was and dt > 0 then
    local k, a = 1 - math.exp(-dt / 0.07), S.acc or {x = 0, y = 0, z = 0}
    a.x, a.y = a.x + ((S.vx - was.x) / dt - a.x) * k, a.y + ((S.vy - was.y) / dt - a.y) * k
    a.z = a.z + ((S.vz - was.z) / dt - a.z) * k
    S.acc = a
    pull = math.sqrt(a.x * a.x + a.y * a.y + (a.z + G) * (a.z + G)) / G
  else
    S.acc = nil
  end
  if S.st then
    S.tail = now + TAIL
    S.st.hardest = math.max(S.st.hardest, pull)
  end
  local to = now < S.tail and clamp((pull - PULL) / (PULL_FULL - PULL), 0, 1) or 0
  S.load = S.load + (to - S.load) * (1 - math.exp(-dt / (to > S.load and PULL_IN or PULL_OUT)))
  if to == 0 and S.load < 0.01 then S.load = 0 end
end

local P = {}
-- (a stunt's last pull comes after it, as the helicopter catches itself: it is watched for a moment longer)
local function feels() return S.kind == "helicopter" and host.feels ~= nil and host.feels() == true end
function P.load() return S.flying and feels() and S.load or 0 end
function P.flying() return S.flying and S.kind or nil end

function P.frame(now, pad)
  if not S.st and now - S.lookedAt >= 250 or S.st and now - S.lookedAt >= 500 then
    findCraft(now)
  end
  if not S.flying then return end
  local held = host.held(pad) == true
  if not held then S.wait = false end
  if held and host.busy() then held = false S.wait = true end
  local after = not S.st and now < S.tail and feels()
  if not held and not S.st and not after then
    S.o, S.clock, S.before, S.load = nil, nil, nil, 0
    return
  end

  local dt = timeStep()
  local o = dt ~= 0 and orient(S.car) or nil
  if not o then return end
  local was = S.o
  S.o = o
  if not dt or not was or dt > 0.25 then
    S.trail, S.w, S.before = {}, {p = 0, r = 0, y = 0}, nil
    climbRate(o, 0)
    return
  end
  S.w = turnRate(was, o, dt)
  climbRate(o, dt)
  if feels() then feel(now, dt) end
  if not S.st then
    if not held then return end
    local sx, sy = stick(pad)
    if sx == 0 and sy == 0 or against(now, o) then return end
    begin(now, o)
  end
  stuntFrame(now, dt, o, pad, held)
end

function P.stop()
  if S.st then finished("the mod stops") end
  endFlight()
end
function P.rest()
  if not S.car then return end
  P.stop()
  S.car, S.kind, S.name, S.lookedAt = nil, nil, nil, -1e9
end
function P.stunting() return S.st ~= nil end  -- one is on, up to its last turn
function P.inside() return S, cfg end  -- (for the tests)

function M.start(h)
  host, TAG = h, h.tag
  local t = h.settings
  for k, v in pairs(cfg) do
    local n = t and t[k]
    if type(n) == type(v) and n == n then
      cfg[k] = RANGE[k] and clamp(n, RANGE[k][1], RANGE[k][2]) or n
    elseif n ~= nil then
      vh.log(TAG .. ": config.lua, stunts: " .. k .. " should be a " .. type(v) .. " (ignored)")
    end
  end
  for k, kind in pairs({extra_helicopters = "helicopter", extra_planes = "plane"}) do
    for _, n in ipairs(t and type(t[k]) == "table" and t[k] or {}) do
      if type(n) == "string" and not n:lower():find("^dzy") then KINDS[n:lower()] = kind end
    end
  end
  return P
end

return M
