-- Wheelies, stoppies, the bunny hop and the kickstart: Vice Wheelie, on this mod's base (core.lua).
-- https://github.com/Claus-GS/ViceWheelie (MIT licence)
--
-- Motorbikes, quads and bicycles only (core.lua says which is one): in a car nothing here runs, but for the drag
-- wheelie, if it is switched on (the section "the drag wheelie"). What it does:
--   * Wheelies and stoppies with a balance dial, as in a skating game's manual. Once the front is up the mod holds
--     the bike at the angle the needle says; keep the needle on the green spot with the throttle, the brake and the
--     left stick. The spot goes with the speed, and the needle gets livelier the longer the wheelie lasts. Off the
--     back end the bike loops out; off the front end the front comes down. A stoppie is the same the other way round.
--   * Or wheelies that balance themselves (wheelie_auto): the stick held back keeps the front at one angle, let go it
--     comes down, and the throttle and the brake set the speed (the section "the triggers' speed"). No dial.
--   * With no controller and no lean keys, the game's own wheelie with the dial as a guide: the mod pushes nothing,
--     the needle is the bike's real angle and the green is the best angle for the speed.
--   * Steering on the back wheel (wheelie_steering): the front is up and the game's own steering has next to nothing
--     left, so while a wheelie is on the mod turns the nose, and the bike's path with it (the section "steering").
--   * A bunny hop: the left stick flicked from its bottom to its top. At a ramp's lip for more air. (On the keyboard a
--     key, and config.lua can give it a button too: hold to preload, let go to pop, from a wheelie as well.)
--   * All of it but the kickstart on the keyboard: two keys lean the rider back and forward (the section "keyboard").
--   * A kickstart: the engine of a motorbike or a quad the rider gets on is off until it is kicked over, the left
--     stick taken from its top to its bottom in one quick stroke. A bike stalled in too high a gear (gears.lua) is
--     kicked over again the same way. A car never sees any of it: a car has the key.
--
-- How it moves the bike. GTA VI has no natives for a bike's wheelie or its rider's lean that a script can set, and
-- setting an entity's speed fights the physics. What works is an impulse (APPLY_FORCE_TO_ENTITY, kind 1, scaled by the
-- vehicle's mass): two equal and opposite pushes at either end of the bike turn it without moving it. The mod measures
-- how fast the bike turns from where its nose and its top point frame by frame, and pushes it towards the angle the
-- needle asks for. A hop is one push straight up. In the air the bike is the game's.

local C = require("core")
local SET = require("settings")
local keys = require("keys")
local BUMPER = require("bumper")  -- (the drag wheelie's alone)
local cfg, HAS, try = SET.cfg, C.HAS, C.try
local TAG = C.TAG

local M = {}  -- what main.lua and the menu use

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end

-- What each kind of bike is like. arm: how far ahead of and behind its middle a turning push is made (metres).
local KIND = {  -- (top, m/s: the speed the full throttle asks for in a wheelie that balances itself)
  motorbike = {name = "motorbike", arm = 0.75, hopKey = "hop_height", bpKey = "balance_point", top = 60},
  bicycle = {name = "bicycle", arm = 0.55, hopKey = "hop_height_bicycle", bpKey = "balance_point_bicycle",
    top = 18},
  quad = {name = "quad", arm = 0.85, hopKey = "hop_height_quad", bpKey = "balance_point_quad", top = 45},
  -- (a car, for the drag wheelie alone. Longer and heavier at its ends than a bike, it turns less for the same push:
  -- GAIN and YAW, rad/s for 1 m/s at each end, are worked out from a car's measures and not yet seen in the game)
  car = {name = "car", arm = 1.3, bpKey = "drag_angle", gain = 0.85, yaw = 1.5, yawMost = 0.25, least = 3.5,
    keep = 0.95},
}

local INPUT_ACCELERATE = vh.joaat("INPUT_VEH_ACCELERATE")
local INPUT_BRAKE = vh.joaat("INPUT_VEH_BRAKE")

-- ---- maths ---------------------------------------------------------------------------------------------------------

local function sub(a, b) return {x = a.x - b.x, y = a.y - b.y, z = (a.z or 0) - (b.z or 0)} end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return {x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x} end
local function norm(a)
  local l = math.sqrt(dot(a, a))
  if l < 1e-6 then return nil end
  return {x = a.x / l, y = a.y / l, z = a.z / l}
end
local RAD = math.pi / 180
local G = 9.81

-- ---- state ---------------------------------------------------------------------------------------------------------

local S = {
  car = nil, ready = false, skip = false, kind = nil, name = nil, me = nil,
  -- motion: where the bike is and how it is turned (its right, forward and up axes in the world), and how fast it
  -- turns about each of its own axes (rad/s): pitch (nose up +), yaw (nose left +), roll (right side down +)
  pos = nil, prevO = nil, pitch = 0, roll = 0, w = {p = 0, y = 0, r = 0},
  speed = 0, vx = 0, vy = 0, vz = 0, inAir = false, onAll = true, airSince = nil,
  -- the pitch pushes: this frame's, the one before it, and the watch on them
  pushed = nil, noRot = false, rotOff = {}, rotStrikeAt = nil, pc = nil, pcUsed = false, hag = nil, restHag = nil,
  quietUntil = 0,
  hopGain = 1.0,
  keyHop = false,
  -- the wheelie (or stoppie) and its dial, what comes after it, the hop
  wh = nil, setDown = nil, lift = nil, loopOut = nil, hop = nil, hopPush = nil, lastHopAt = -10000,
  -- the stick's flick: when it was last at its bottom, and when a wheelie or a stoppie was last ridden
  lowAt = nil, ridWhAt = nil,
  -- the keyboard: riding on it, the lean its two keys give (back 1, forward -1), its throttle and brake eased
  keys = false, keyLean = 0, keyGas = 0, keyBrake = 0,
  -- whose wheelie it is: the game's own with the dial as a guide (true), or the one the mod carries; and when a
  -- controller was last read
  guide = nil, padAt = nil,
  auto = false,  -- the wheelies balance themselves (wheelie_auto), on this bike and now
  -- the line under the dial when a wheelie is over, and the longest ones (metres, kept in store.json)
  shown = nil, best = {wheelie = 0, stoppie = 0, drag = 0, wheelie_auto = 0, stoppie_auto = 0},
  -- a car's drag wheelie: the launch it waits for, or the run that is on
  drag = nil,
  -- the kickstart: the bike that waits for its kick; seen on foot; the bike he was seen getting on
  kick = nil, onFoot = false, fresh = false,
  paused = false,
  lastNow = nil, dbgAt = 0,
}
do
  local b = vh.store.get("best", {})
  if type(b) == "table" then
    for k in pairs(S.best) do
      if type(b[k]) == "number" and b[k] == b[k] and b[k] > 0 then S.best[k] = b[k] end
    end
  end
end

-- What a ride teaches (the longest wheelies, a model's hop) goes to store.json, and that is a file written on the
-- game's own thread: so not while he rides, only once he stands still or is off the
-- bike, as the pause menu comes (the way out of the game is through it), or as the mod goes.
local SAVE = {}
function SAVE.later(key, value)
  S.unsaved = S.unsaved or {}
  S.unsaved[key] = value
end
function SAVE.now()
  local u = S.unsaved
  if not u then return end
  S.unsaved = nil
  for key, value in pairs(u) do vh.store.set(key, value) end
end

-- ---- the plugin's messages -----------------------------------------------------------------------------------------
-- ---- the hop's button ----------------------------------------------------------------------------------------------

-- the button config.lua may give the hop on this bike ("": none, as the mod comes)
local function hopButton() return S.kind == KIND.bicycle and cfg.pad_hop_bicycle or cfg.pad_hop end

-- The button kept from the game in this frame: the hop's, if it has one and there is a hop to make. (core.lua puts
-- it together with the gears' and the menu's.)
local function hideMask() return cfg.hop and C.bit(hopButton()) or 0 end

-- ---- reading the bike ----------------------------------------------------------------------------------------------

local AHEAD, ABOVE = {x = 0.0, y = 1.0, z = 0.0}, {x = 0.0, y = 0.0, z = 1.0}

-- Where the bike is and how it is turned: its forward, up and right axes in the world, from the game's own reading of
-- two points of the bike. Nil if the game didn't say.
local function orient(car)
  local p = try("ENTITY::GET_ENTITY_COORDS", car, true)
  local a = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, AHEAD)
  local u = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", car, ABOVE)
  if type(p) ~= "table" or type(a) ~= "table" or type(u) ~= "table" then return nil end
  local F = norm(sub(a, p))
  local U0 = F and norm(sub(u, p))
  if not U0 then return nil end
  local R = norm(cross(F, U0))
  if not R then return nil end
  local U = cross(R, F)
  return {x = p.x, y = p.y, z = p.z or 0}, F, R, U
end

-- How far the bike turned about its own axes between two readings (radians): for a small turn about the right axis
-- the nose moves up by as much as the top moves back, and so on for the other two.
-- where the car is and its axes, in one table
local function axes(car)
  local pos, F, R, U = orient(car)
  return pos and {pos = pos, F = F, R = R, U = U}
end

local function turned(F0, R0, U0, F, R, U)
  return {
    p = math.asin(clamp((dot(F, U0) - dot(U, F0)) / 2, -1, 1)),
    y = math.asin(clamp((dot(R, F0) - dot(F, R0)) / 2, -1, 1)),
    r = math.asin(clamp((dot(U, R0) - dot(R, U0)) / 2, -1, 1)),
  }
end

-- ---- the pitch pushes -----------------------------------------------------------------------------------------------
-- Two equal and opposite pushes, one at each end of the bike, turn it about its middle without moving it. Each is an
-- impulse in the bike's own axes, scaled by its mass. On the ground, where the bike turns about the wheel that
-- stands, a push of 1 m/s at the arm gives about GROUND_GAIN of turning speed (a quad in the game: 1.2 to 2.5, from
-- a ride's recording). Nothing about the pushes is learnt as the bike is ridden: in the game its own lean, the rider
-- and the ground turn it too, at the same moments as the pushes, and what an early version "learnt" from that turned
-- the push round and threw the bike over. The mod asks for an angle (pitchRamp): a small push each frame that takes
-- the nose to an angle and holds it there, never more than GROUND_MOST in one frame.

local GROUND_MOST = 0.4     -- m/s at each end in one frame
local ALPHA_MOST = 22       -- rad/s2: the most turning acceleration asked for
local GROUND_GAIN = 1.5     -- rad/s for a push of 1 m/s
local ROLL_MOST = 30 * RAD  -- leaning further than this no pitch push is given: on one wheel it would only twist

-- (CARRIED: pushed up by so much besides, the whole car, which the road under its tail does)
local function pitchPush(car, up, carried)
  if S.noRot then return end
  up = clamp(up, -GROUND_MOST, GROUND_MOST)
  -- Where a push is made is given along the WORLD's axes, from the bike's middle: so the game takes it, whatever the
  -- flag says (rides' recordings: with "where" in the bike's own axes the pitch push pitched the bike only when it
  -- headed north, rolled it heading east or west, and pitched it the other way heading south). So the bike's nose
  -- is given as it points in the world. The push itself is in the bike's axes.
  -- (entity, 1 = an impulse, the push, where, bone 0, push in the bike's axes, -, scaled by its mass, no sound,
  -- scaled with slow motion)
  local o = S.prevO
  if not o then return end
  local half = (carried or 0) / 2
  if math.abs(up) > 1e-4 or half > 1e-4 then
    local arm = S.kind.arm
    local at = {x = o.F.x * arm, y = o.F.y * arm, z = o.F.z * arm}
    try("ENTITY::APPLY_FORCE_TO_ENTITY", car, 1, {x = 0.0, y = 0.0, z = half + up}, at, 0, true, true, true, false,
      true)
    try("ENTITY::APPLY_FORCE_TO_ENTITY", car, 1, {x = 0.0, y = 0.0, z = half - up}, {x = -at.x, y = -at.y, z = -at.z},
      0, true, true, true, false, true)
  end
  S.pushed = (S.pushed or 0) + up
end

-- The nose taken to an angle (GOAL, radians nose up) at RATE (rad/s), and held there. The angle asked
-- for moves towards the goal at that rate and never runs more than PC.LEAD ahead of the bike, so a bike that can't
-- follow is never pushed harder for it. The push is for a turning acceleration: so much for each degree still to go,
-- less for the turning speed there is already, and a share that builds up while the bike hangs short of the angle
-- (what gravity takes: learnt in half a second, and forgotten when the wheelie is over). That holds a bike steady
-- whether the game makes two or three times more or less of a push than the mod thinks.
local PC = {KP = 30, KD = 9, KI = 55, I_MOST = 16, LEAD = 12 * RAD, LEAD_DOWN = 30 * RAD,
  AUTO = {KP = 70, KD = 15, KI = 180}, FIRM = 0.28}

-- WITH: the bike is to turn as fast as the angle asked for moves, and is slowed only for what it turns more than that
-- (the wheelie that balances itself). Without it a bike on its way up hangs some 20 degrees behind, the share that
-- builds up fills meanwhile, and carries it past the angle: a rider on the dial takes that out with the throttle.
local function pitchRamp(car, goal, rate, dt, with)
  local pc = S.pc
  local kp, kd, ki = PC.KP, PC.KD, PC.KI
  if with and dt > 0 then
    -- (held twice as firmly, but on long frames only as firmly as pushes that far apart can: past it the bike shakes)
    local f = math.min(1, PC.FIRM / (PC.AUTO.KD * dt))
    kp, kd, ki = PC.AUTO.KP * f * f, PC.AUTO.KD * f, PC.AUTO.KI * f * f
  end
  if not pc then
    pc = {i = 0, target = S.pitch}
    S.pc = pc
  end
  local tail = S.kind == KIND.car and not S.loopOut  -- (a car's tail stays out of the road, but for one going over)
  local borne = tail and BUMPER.carry(goal, dt) or 0
  if tail then goal = BUMPER.limit(goal) end
  local step = rate * dt
  pc.target = pc.target + clamp(goal - pc.target, -step, step)
  -- (a bike steeper than asked, as when the game's own wheelie runs on up, is brought back harder than one is lifted)
  local lead = math.abs(S.pitch) > math.abs(goal) and PC.LEAD_DOWN or PC.LEAD
  pc.target = clamp(pc.target, S.pitch - lead, S.pitch + lead)
  local turning = 0
  if with and dt > 0 and math.abs(goal - pc.target) > step * 0.01 then turning = goal > pc.target and rate or -rate end
  local e = pc.target - S.pitch
  -- (the share that builds up builds a third as fast while the bike is far over the angle asked for, as when the
  -- game's own wheelie carries it up: it would be wound up by the time the bike is back, and take it on down
  -- through. Back at the angle, some of it is let go.)
  local carried = math.abs(S.pitch) > math.abs(pc.target) and math.abs(e) > 10 * RAD  -- (far over the angle)
  pc.i = clamp(pc.i + ki * (carried and 0.35 or 1) * e * dt, -PC.I_MOST, PC.I_MOST)
  -- (back at the angle: some of it is let go)
  if pc.eWas and pc.eWas * e < 0 then pc.i = pc.i * (S.kind.keep or 0.6) end
  pc.eWas = e
  local alpha = clamp(kp * e - kd * (S.w.p - turning) + pc.i, -ALPHA_MOST, ALPHA_MOST)
  if math.abs(S.roll) > ROLL_MOST then return end
  -- The watch on the pushes: pushed a fair amount for a fifth of a second and the bike rolls hard, or runs fast
  -- away from the angle asked for: the pushes aren't doing what they are for (a game that takes them in some way
  -- the mod doesn't know). They rest for three seconds and the bike is the game's, and the log says so. Nothing is
  -- turned round or learnt from it.
  S.restFor = math.max(0, (S.restFor or 0) - dt)
  if S.restFor > 0 then return end
  local u = clamp(alpha * dt / (S.kind.gain or GROUND_GAIN), -GROUND_MOST, GROUND_MOST)
  if tail then u = clamp(BUMPER.ease(u, S.kind.gain, S.pitch, S.w.p, dt), -GROUND_MOST, GROUND_MOST) end
  local hard = math.abs(pc.last or 0) > 0.1
  local wrong = hard and (math.abs(S.w.r) > 1.5 or (e * S.w.p < 0 and math.abs(S.w.p) > 1.5 and math.abs(e) > 10 * RAD))
  pc.bad = wrong and (pc.bad or 0) + dt or math.max(0, (pc.bad or 0) - dt * 0.5)
  if pc.bad > 0.2 then
    S.restFor, S.pc = 3, nil
    if (S.restSaid or 0) < 20 then
      S.restSaid = (S.restSaid or 0) + 1
      vh.log(string.format("%s: the pushes aren't holding the bike (pitch %.0f, asked %.0f, turning %.1f / roll " ..
        "%.1f rad/s, heading %.0f): resting them for 3 s", TAG, S.pitch / RAD, pc.target / RAD, S.w.p, S.w.r,
        S.prevO and math.atan(S.prevO.F.x, S.prevO.F.y) / RAD or 0))
    end
    return
  end
  pc.last = u
  pitchPush(car, u, borne)
  S.pcUsed = true
end

-- The watch on last frame's push: a jump in the bike's turning far beyond any push, with nothing hit, twice in a
-- second, turns the pushes off until the mod is loaded again (a game that takes them wrongly).
local function pushCheck(car, wWas, now)
  local u = S.pushed
  S.pushed = nil
  if not u or u == 0 or not wWas then return end
  local dw = S.w.p - wWas.p
  if math.abs(dw) > 25 and try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", car) ~= true then
    if S.rotStrikeAt and now - S.rotStrikeAt <= 1000 then
      S.noRot, S.rotOff[S.kind == KIND.car] = true, true
      vh.log(string.format("%s: twice in a second a push was followed by a jump of %.0f rad/s in the bike's " ..
        "turning with nothing hit: the pushes are off until the mod is loaded again", TAG, dw))
    else
      S.rotStrikeAt = now
    end
  end
end

-- ---- the pedals --------------------------------------------------------------------------------------------------

local function pedals(pad)
  local throttle = pad and type(pad.rt) == "number" and pad.rt or 0
  local brake = pad and type(pad.lt) == "number" and pad.lt or 0
  if throttle < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, INPUT_ACCELERATE) == true then throttle = 1 end
  if brake < 0.05 and try("PAD::IS_CONTROL_PRESSED", 0, INPUT_BRAKE) == true then brake = 1 end
  return throttle, brake
end

-- ---- the keyboard --------------------------------------------------------------------------------------------------
-- A runner's keys give the game a throttle and a brake, all or nothing, and no stick to lean with. So two keys of the
-- mod's own are the rider's weight, back and forward, and eased in and out they stand in for the stick. A throttle
-- that is only on or off can't carry a needle either, so on the keys it is ridden another way: the throttle held (a
-- stoppie: the brake) holds the needle still, and the two keys take it up and down. Let go, the end that is up drops.
--
-- S.keys: is he riding on the keys? With no controller, yes. With one connected, from a press of a lean key until the
-- controller's left stick is moved up or down.
local KEYS = {IN = 8, OUT = 12, GAS = 6, UP = 0.35, DOWN = 0.9, STICK = 0.3, HINT_MS = 3000}

function KEYS.down(key)
  for _, name in ipairs(cfg.keys[key]) do if vh.key_down(name) == true then return true end end
  return false
end

-- Can the balance wheelie be ridden on the keys? (Both lean keys: with one the needle only goes one way.)
function KEYS.on() return #cfg.keys.key_lean_back > 0 and #cfg.keys.key_lean_forward > 0 end

function KEYS.tick(now, dt, pad, throttle, brake)
  if pad then S.padAt = now end
  local gone = not pad and now - (S.padAt or -1e9) >= KEYS.GONE_MS
  local back, forward = false, false
  if KEYS.on() and not C.menuOpen then back, forward = KEYS.down("key_lean_back"), KEYS.down("key_lean_forward") end
  S.keyBack, S.keyForward = back, forward
  if not KEYS.on() then S.keys = false
  elseif back or forward or gone then S.keys = true
  elseif pad and math.abs(tonumber(pad.ly) or 0) > KEYS.STICK then S.keys = false end
  local function ease(v, goal, rate) return v + clamp(goal - v, -rate * dt, rate * dt) end
  local goal = (back and 1 or 0) - (forward and 1 or 0)
  local lean = S.keyLean or 0
  S.keyLean = ease(lean, goal, goal * lean < 0 and KEYS.IN + KEYS.OUT or goal ~= 0 and KEYS.IN or KEYS.OUT)
  S.keyGas = ease(S.keyGas or 0, throttle, KEYS.GAS)
  S.keyBrake = ease(S.keyBrake or 0, brake, KEYS.GAS)
  return gone
end

-- The first time ever that he sits on a bike with no controller he is told the keys: once, kept in store.json.
function KEYS.hint(now, gone)
  if KEYS.hinted or not (gone and S.keys) then S.keysSince = nil return end
  S.keysSince = S.keysSince or now
  if now - S.keysSince < KEYS.HINT_MS or C.said or C.shy or C.faded then return end
  KEYS.hinted = true
  local h = vh.store.get("hints", {})
  if type(h) ~= "table" then h = {} end
  if h.keys == true then return end
  h.keys = true
  vh.store.set("hints", h)
  C.note(TAG .. ": " .. KEYS.says())
end

-- What the keys do, in one line.
function KEYS.says()
  local hop = cfg.hop and cfg.keys.key_hop[1]
  return cfg.keys.key_lean_back[1] .. " leans back, " .. cfg.keys.key_lean_forward[1] .. " forward" ..
    (hop and ", " .. hop .. " hops" or "")
end

-- ---- steering in a wheelie -----------------------------------------------------------------------------------------
-- With its front wheel up a bike has nothing to steer with. From rides' recordings, the full stick at 14 to 18 m/s: on
-- all wheels the bike turns some 70 degrees a second; in a wheelie a motorbike's nose turns 9 to 19 and the way it goes
-- only half of that, the back wheel sliding along behind the nose; a quad in a wheelie doesn't turn at all.
-- So while a wheelie is on two things are pushed, and nothing at any other time:
--   * the nose: a pair of equal and opposite pushes across its two ends, as the pitch pushes are, towards the
--     turning speed the stick asks for. Never against the game's own turning while the stick is held.
--   * the way it goes: a push across its path towards where the nose points. It is square to the path, so it neither
--     speeds the bike up nor slows it.
-- The turn asked for is so much sideways acceleration (LAT) at any speed: tight when slow, wide when fast. Leant far
-- into the turn, or with the nose far off the path, the nose is pushed less and then not at all: no spin, no fall.
local STEER = {
  LAT = 6.5,                  -- m/s2 to the side at the full stick and wheelie_steering = 1 (on all wheels: 10 to 18)
  RATE = 60 * RAD,            -- and never a tighter turn than this (rad/s)
  DEAD = 0.12, CURVE = 1.3,   -- the stick's middle, and how gently it begins
  IN = 0.12, IN_KEYS = 0.25, OUT = 0.25,  -- seconds the turn takes to come in (a key is all or nothing) and to go
  UP = 0.3,                   -- seconds from the wheelie's start to the whole of it
  KP = 7, KI = 12, I_MOST = 5, ALPHA = 9,  -- the nose: 1/s, 1/s2, and at most so much turning acceleration (rad/s2)
  GAIN = 3,                   -- rad/s of turning for a push of 1 m/s at each end (a guess: the measuring makes it good)
  MOST = 0.15,                -- m/s at each end in one frame
  FOLLOW = 3,                 -- how quickly the path is brought round to the nose (1/s)
  SLIP0 = 12 * RAD, SLIP1 = 24 * RAD,   -- the nose this far off the path: pushed less, and no more
  REST_MS = 3000,
}
STEER.LR = vh.joaat("INPUT_VEH_MOVE_LR")
-- leaning into the turn by so much the nose is pushed less, and no more (a quad has no business leaning)
STEER.LEAN = {motorbike = {20 * RAD, 32 * RAD}, bicycle = {20 * RAD, 32 * RAD}, quad = {10 * RAD, 20 * RAD},
  car = {10 * RAD, 20 * RAD}}

-- the stick (or the keys), -1 (left) to 1 (right), its dead middle taken out
function STEER.stick(pad)
  local x = pad and tonumber(pad.lx) or 0
  if S.keys and math.abs(x) < STEER.DEAD then x = tonumber(try("PAD::GET_CONTROL_NORMAL", 0, STEER.LR)) or 0 end
  if x ~= x then return 0 end
  local a = clamp((math.abs(x) - STEER.DEAD) / (1 - STEER.DEAD), 0, 1) ^ STEER.CURVE
  return x < 0 and -a or a
end

-- 1 up to LOW, 0 from HIGH on
local function fade(x, low, high) return clamp((high - x) / (high - low), 0, 1) end

function STEER.tick(now, dt, car, pad)
  local wh, o = S.wh, S.prevO
  local share = S.kind == KIND.car and cfg.drag_steering or cfg.wheelie_steering
  if not (wh and wh.kind == "wheelie" and o) or share <= 0 or S.guide or S.noRot
     or now < (S.steerRest or 0) or (S.restFor or 0) > 0 then
    S.steer = nil
    return
  end
  local flat = math.sqrt(o.F.x * o.F.x + o.F.y * o.F.y)
  local v = math.sqrt(S.vx * S.vx + S.vy * S.vy)
  if S.inAir or flat < 0.2 or v < 1.5 or dt <= 0 then return end
  local st = S.steer
  if not st then
    st = {want = 0, i = 0, bad = 0}
    S.steer = st
  end
  -- the turn asked for (rad/s, to the right), eased in and out
  local x = STEER.stick(pad)
  local held = x ~= 0
  local most = math.min(STEER.LAT * share / math.max(v, 3), STEER.RATE)
  local goal = x * most * math.min(1, wh.t / STEER.UP)
  local ease = not held and STEER.OUT or S.keys and STEER.IN_KEYS or STEER.IN
  st.want = st.want + (goal - st.want) * math.min(1, dt / ease)
  if not held and math.abs(st.want) < 1 * RAD then
    S.steer = nil  -- (the stick let go and the turn over: the bike is the game's)
    return
  end
  local dir = (held and x or st.want) > 0 and 1 or -1
  local turning = -S.w.y / flat                             -- how fast the nose turns to the right
  local slip = math.asin(clamp((o.F.x * S.vy - o.F.y * S.vx) / (flat * v), -1, 1))  -- the nose, right of the path
  -- the nose
  local e = st.want - turning
  if held and e * dir < 0 then e = 0 end                    -- (the game turns it more than that by itself: let it)
  st.i = held and clamp(st.i + STEER.KI * e * dt, -STEER.I_MOST, STEER.I_MOST) or 0
  if st.i * dir < 0 then st.i = 0 end
  if e == 0 then st.i = st.i * math.max(0, 1 - 4 * dt) end
  local alpha = clamp(STEER.KP * e + st.i, -STEER.ALPHA, STEER.ALPHA)
  if alpha * dir > 0 then
    local lean = STEER.LEAN[S.kind.name]
    alpha = alpha * fade(S.roll * dir, lean[1], lean[2]) * fade(slip * dir, STEER.SLIP0, STEER.SLIP1)
  end
  local most1 = S.kind.yawMost or STEER.MOST
  local u = clamp(alpha * flat * dt / (S.kind.yaw or STEER.GAIN), -most1, most1)
  -- The watch: pushed one way for half a second and turning the other, the pushes aren't doing what they are for.
  -- They rest for the moment, and the log says so.
  local wrong = u * dir > 0.005 and turning * dir < -0.35
  st.bad = wrong and st.bad + dt or math.max(0, st.bad - dt)
  if st.bad > 0.5 then
    S.steer, S.steerRest = nil, now + STEER.REST_MS
    if (S.steerSaid or 0) < 10 then
      S.steerSaid = (S.steerSaid or 0) + 1
      vh.log(string.format("%s: the steering's pushes turn the bike the wrong way (asked %.0f, turning %.0f " ..
        "degrees/s, heading %.0f): resting them for 3 s", TAG, st.want / RAD, turning / RAD,
        math.atan(o.F.x, o.F.y) / RAD))
    end
    return
  end
  if math.abs(u) > 1e-4 then
    -- (where along the world's axes, the push in the bike's: as pitchPush, which says why)
    local arm = S.kind.arm
    local at = {x = o.F.x * arm, y = o.F.y * arm, z = o.F.z * arm}
    try("ENTITY::APPLY_FORCE_TO_ENTITY", car, 1, {x = u, y = 0.0, z = 0.0}, at, 0, true, true, true, false, true)
    try("ENTITY::APPLY_FORCE_TO_ENTITY", car, 1, {x = -u, y = 0.0, z = 0.0}, {x = -at.x, y = -at.y, z = -at.z}, 0,
      true, true, true, false, true)
  end
  -- the way it goes, only ever towards the nose and only the way that is steered
  local side = 0
  if slip * dir > 0 and st.want * dir > 0 then
    side = dir * math.min(STEER.FOLLOW * math.abs(math.sin(slip)), math.abs(st.want)) * v * dt
    -- (an impulse in the world's axes at its middle, scaled by its mass, as the hop's)
    try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", car, 1, {x = side * S.vy / v, y = -side * S.vx / v, z = 0.0},
      false, false, true, false)
  end
  -- what came of it with the stick well over, for the wheelie's line in the log
  local path = math.atan(S.vx, S.vy)
  if math.abs(x) > 0.5 and st.path and st.dir == dir then
    local d = path - st.path
    if d > math.pi then d = d - 2 * math.pi elseif d < -math.pi then d = d + 2 * math.pi end
    local n = wh.steer or {t = 0, asked = 0, nose = 0, path = 0, u = 0, side = 0}
    wh.steer = n
    n.t, n.asked, n.nose, n.path = n.t + dt, n.asked + st.want * dir * dt, n.nose + turning * dir * dt, n.path + d * dir
    n.u, n.side = n.u + u * dir, n.side + side * dir
  end
  st.path, st.dir = path, dir
end

-- ", steered 2.1 s: ...", or nothing
function STEER.says(wh)
  local n = wh.steer
  if not n or n.t < 0.3 then return "" end
  return string.format(", steered %.1f s: asked %.0f, nose %.0f, path %.0f degrees/s, pushed %.1f and %.1f m/s2", n.t,
    n.asked / n.t / RAD, n.nose / n.t / RAD, n.path / n.t / RAD, n.u / n.t, n.side / n.t)
end

-- ---- the triggers' speed in a wheelie that balances itself ----------------------------------------------------------
-- claus's word, Dec 29: "hold the wheelie as long as you're pulling back on the stick. And then you can just adjust the
-- speed with the triggers." With wheelie_auto the stick has the front and the triggers have the speed. The engine alone
-- doesn't do that: a bike with its nose at 50 degrees has little drive left (from rides' logs: at 110 km/h it took
-- nearly 3 m/s2 of help to go on gaining). So where the engine falls short of what the throttle asks for, the bike is
-- pushed on along its path, and where the brake falls short, back. An engine or a brake that does as much or more by
-- itself is left alone, and with both triggers out the bike rolls as it does in the game.
-- What the throttle asks for: a speed, TOP (m/s, KIND's) times how far in it is, got to at PULL a second of what is
-- missing and never more than MOST; never more than the gear in hand reaches, nor anything with the clutch in, in
-- neutral or in the middle of a shift (gears.lua's own cap says all of it).
local DRIVE = {
  PULL = 0.1, MOST = 5,   -- 1/s, m/s2
  STOP = 7,               -- m/s2 on the full brake
  NEAR = 3,               -- 1/s: how softly it stops at the gear's own top
  DEAD = 0.05,            -- a trigger this little in is out
  KP = 4, KI = 6, OUT = 3,  -- 1/s, 1/s2, 1/s
  ON = 7, BACK = 7,       -- the most it is pushed on and back, m/s2
  LEAD = 1,               -- m/s: the speed asked for just now is never further from the bike's own than this
  STEP = 0.3,             -- m/s in one frame
}

function DRIVE.tick(dt, car, throttle, brake)
  local wh = S.wh
  if not (wh and wh.auto and wh.kind == "wheelie") or S.noRot then S.drive = nil return end
  local v = math.sqrt(S.vx * S.vx + S.vy * S.vy)
  if S.inAir or v < 1.5 or dt <= 0 then S.drive = nil return end
  local want = 0
  if brake > DRIVE.DEAD then
    want = -DRIVE.STOP * brake
  elseif throttle > DRIVE.DEAD then
    want = clamp(DRIVE.PULL * (S.kind.top * throttle - v), 0, DRIVE.MOST)
    if C.cap then want = clamp(DRIVE.NEAR * (C.cap - v), 0, want) end
  end
  if want == 0 then S.drive = nil return end
  local d = S.drive
  if not d or d.on ~= (want > 0) then
    d = {ref = v, i = 0, on = want > 0}
    S.drive = d
  end
  -- the speed asked for just now, never behind a bike that gets on (or slows down) by itself
  d.ref = d.ref + want * dt
  if d.on then d.ref = clamp(d.ref, v, v + DRIVE.LEAD) else d.ref = clamp(d.ref, v - DRIVE.LEAD, v) end
  local least, most = d.on and 0 or -DRIVE.BACK, d.on and DRIVE.ON or 0
  local e = d.ref - v
  -- (a bike that does as much by itself: what was pushed so far runs out)
  d.i = e == 0 and d.i * math.max(0, 1 - DRIVE.OUT * dt) or clamp(d.i + DRIVE.KI * e * dt, least, most)
  local a = clamp(DRIVE.KP * e + d.i, least, most)
  local dv = clamp(a * dt, -DRIVE.STEP, DRIVE.STEP)
  if math.abs(dv) > 1e-4 then
    -- (an impulse in the world's axes at its middle, scaled by its mass: it doesn't turn the bike)
    try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", car, 1, {x = dv * S.vx / v, y = dv * S.vy / v, z = 0.0},
      false, false, true, false)
  end
  -- for the wheelie's line in the log
  local n = wh.drive or {on = 0, a = 0, back = 0, b = 0}
  wh.drive = n
  if d.on then n.on, n.a = n.on + dt, n.a + a * dt else n.back, n.b = n.back + dt, n.b + a * dt end
end

-- ", throttle 4.0 s: helped +1.5 m/s2, brake ...", or nothing
function DRIVE.says(wh)
  local n = wh.drive
  if not n then return "" end
  return (n.on > 0.3 and string.format(", throttle %.1f s: helped %+.1f m/s2", n.on, n.a / n.on) or "") ..
    (n.back > 0.3 and string.format(", brake %.1f s: helped %+.1f m/s2", n.back, n.b / n.back) or "")
end

-- ---- wheelies, stoppies and the balance dial -----------------------------------------------------------------------
-- The dial's needle B runs from -1 (the front falling back down) through 0 (the dial's middle) to +1 (over the
-- top). It runs away from the green spot by itself, quicker the further out it is and the longer the wheelie lasts,
-- with a little wobble; the throttle lifts it, the brake brings it down, and the stick (back = up) trims it. For the
-- first second the needle is slow, so the pull on the stick that started the wheelie doesn't throw it over. The mod
-- holds the bike at the angle the needle says: the dial's middle angle plus its span for each whole needle.
-- Off +1 the bike loops out, off -1 the front comes down and the wheelie ends.

local WH_MIN = 7 * RAD       -- the front this far up (or the back, for a stoppie) with one end on the ground
-- How far the bike's angle moves for a whole needle: the dial is wide, from a low wheelie at its DOWN end to a
-- steep one at OVER (a motorbike: 14 to 50 degrees about the 32 in its middle), and where on it the bike rides is
-- the green spot's doing, not a setting's.
local STOPPIE_MID = 0.6      -- a stoppie's dial is about this share of the wheelie's middle angle
local function meterSpan(mid, stoppie)
  -- (a car's dial is a low one: over some 20 degrees most cars stand on their back bumper)
  if S.kind == KIND.car then return clamp(mid - 5 * RAD, 4 * RAD, 16 * RAD) end
  if stoppie then return clamp(mid - 11 * RAD, 8 * RAD, 16 * RAD) end
  return clamp(mid - 14 * RAD, 12 * RAD, 25 * RAD)
end
-- the needle a second: at full throttle, with it shut, at the full stick, on the brake
local GAS = 2.0
-- The brake in a wheelie brings the front down by how hard it is pressed (a light press hardly at all) and by how
-- far over the needle is: on the green spot or under it even a full press only eases it down, well over the spot
-- it is the save. (With one rate for any press, a touch of the brake put the bike straight down.)
-- Cross counts as most of a press. A stoppie's throttle lets the back down the same way.
local BRAKE_EASY, BRAKE_SAVE, BRAKE_CURVE, CROSS_BRAKE = 0.9, 2.0, 1.4, 0.7
-- The rider's weight, the stick. Held back it helps a little; pushed forward it pulls the front down, and fast;
-- and a move of it counts at once and then fades (a flick is the quick correction, a stick parked back is not
-- a throttle): a full flick is worth about a third of the needle's way to an end.
local LEAN_BACK, LEAN_DOWN, LEAN_KICK, LEAN_TAU = 0.35, 1.6, 0.75, 0.4
-- The throttle that keeps the needle still on the green spot: what the bike keeps its speed on, and a little
-- over. From a sanchez's recorded rides (throttle on and off, the stick held back): shut, the bike loses 2 m/s2 at
-- any speed; wide open it gains 6 to 7 up to 12 m/s and only 2.3 from there to 16. So its speed holds on a
-- quarter of the throttle when slow and on a half from 12 m/s. The stick held back is worth 0.175 of throttle to
-- the needle (LEAN_BACK / GAS), and nearly everyone holds it back, so the needle stands still on that much more:
-- 0.46 up to 8 m/s, 0.72 from 15. (On less than that a wheelie kept in the green lost speed all the way down to
-- a crawl.)
-- The throttle always moves the needle, whatever the difficulty. Wide open lifts it by no less than UP_FULL a
-- second at any speed, and under the spot the needle's running away is never more than a share of that (RUN_MOST,
-- RUN_HARD more at the top difficulty): more gas is more nose, always. (Without that, at the hard difficulties
-- the needle a third of the dial under the spot ran away faster than the full throttle could lift it, and the
-- controls felt further and further from the bike the harder it was set.)
-- And the spot doesn't run ahead of the bike: it starts within SPOT_NEAR of the needle and moves at SPOT_RATE.
-- A stoppie is the wheelie the other way round, by the same rules: the brake carries it as the throttle carries
-- a wheelie (the needle stands still on ST_HOLD of it: half, a third with the stick held forward), the throttle
-- lets it down as the brake does a wheelie, and its green spot goes with the speed too: high while the bike is
-- fast, and down the dial as it slows (ST_SLOW at ST_V0 m/s and under to ST_FAST at ST_V1 and over), so the
-- back comes down as the bike comes to a stop.
local WH = {HOLD_SLOW = 0.46, HOLD_FAST = 0.72, UP_FULL = 0.85, RUN_MOST = 0.5, RUN_HARD = 0.25, SPOT_NEAR = 0.15,
  ST_HOLD = 0.5, ST_SLOW = -0.3, ST_FAST = 0.3, ST_V0 = 4, ST_V1 = 20,
  HOLD_TAU = 1.0, HOLD_AFTER = 1.0, HOLD_MIN = 0.3, HOLD_MAX = 0.95, DOWN = 1.44, ST_DOWN = 1.0,
  SPOT_TOP = 0.55, SPOT_VTOP = 40}
WH.ALL_MS = 200  -- a car on all its wheels for this long is in no wheelie
WH.LOOK_BEHIND = vh.joaat("INPUT_VEH_LOOK_BEHIND")
local INST0, INST_GROW = 0.5, 0.1  -- the needle's drift away from the middle (1/s), and its growth each second
local ASSIST_PULL = 3.0      -- the wheelie assist's pull to the green spot at 100 % (1/s)
-- The green spot, where the bike balances, isn't in one place: nobody rides a wheelie at one height. It goes with
-- the speed, like a gauge: the faster the wheelie, the further up the dial it is and the higher the nose rides;
-- slow down and it comes back down. It wanders a little too, more at a higher difficulty. The needle runs away
-- from the spot, so the rider follows it along the dial and the bike's nose goes with it.
-- (Over SPOT_V1 it goes on up, slower, to WH.SPOT_TOP at WH.SPOT_VTOP: a fast bike's wheelie, 130 km/h in a ride's
-- recording, still has a spot that goes with the speed.)
local SPOT_SLOW, SPOT_FAST = -0.4, 0.4    -- where the spot is at SPOT_V0 and under, and at SPOT_V1
local SPOT_V0, SPOT_V1 = 6, 26            -- m/s
local SPOT_ACC = 0.02                     -- and so much further for each m/s2 the bike gains (or back, losing)
local SPOT_MOST = 0.6                     -- never nearer the dial's ends than this
local SPOT_RATE = 0.35                    -- and never faster than this (needles a second)
local GREEN_HALF = 0.2                    -- the green is this far each side of the spot (less when it is harder)
-- A mistake costs more the harder the difficulty: the further the needle is from the spot the faster it runs
-- (at the top difficulty three and a half times as fast a whole needle away), the needle gets lively sooner as the
-- wheelie goes on, and the green is narrower. Nothing of it at the easy difficulties (1 to 3).
local RUNAWAY, GROW_MORE, GREEN_LESS = 2.5, 0.5, 0.08
local EASE_IN = 1.0          -- seconds over which the needle comes alive (half that at the top difficulty)
local SET_DOWN_RATE = 130 * RAD  -- the front on its way back down after a wheelie: no hanging about
local LIFT_RATE = 75 * RAD
local STOPPIE_RATE = 65 * RAD
local HOLD_RATE = 120 * RAD  -- how fast the bike follows the needle
local LOOP_RATE = 90 * RAD   -- looping out: the nose goes on up this fast until the bike is past its own balance
local LOOP_PAST = 9 * RAD    -- (this far past the dial's OVER end), then the mod lets go
local LOOP_MS = 700
local BLIP_MS = 250          -- a wheelie lasts through this long off the ground (a bump)
local QUIET_MS = 1500        -- after a loop-out the mod pushes nothing for this long

local function stickY(pad)
  -- (ViceHook's pad.ly is under zero with the stick pulled back: in a ride's recording the game's own wheelie came
  -- up with ly at -1.)
  local ly = pad and type(pad.ly) == "number" and -pad.ly or 0
  if cfg.invert_stick then ly = -ly end
  if math.abs(ly) < 0.15 then return 0 end
  return ly  -- > 0: pulled back
end

local function balancePoint()
  local mid = cfg[S.kind.bpKey] * RAD
  return S.kind == KIND.car and BUMPER.middle(mid, meterSpan) or mid
end

local function wobble(t, seed)
  return 0.55 * math.sin(t * 1.7 + seed) + 0.3 * math.sin(t * 3.1 + seed * 2.3) + 0.15 * math.sin(t * 5.3 + seed * 0.7)
end

-- How lively the needle is, and how much of the balancing the mod does (%): the bikes' or the drag car's
local function lively() return S.kind == KIND.car and SET.LEVELS[cfg.drag_difficulty][2] or cfg.balance_difficulty end
local function helped() return S.kind == KIND.car and SET.LEVELS[cfg.drag_difficulty][1] or cfg.balance_assist end

-- 0 at the easy difficulties (1 to 3) to 1 at the top one
local function hardness() return clamp((lively() - 0.3) / 2.2, 0, 1) end

-- This end so far up is a wheelie
local function least() return S.kind.least and S.kind.least * RAD or WH_MIN end

local function greenHalf() return GREEN_HALF - GREEN_LESS * hardness() end

-- (with no wheelie given: only where the speed has the spot)
local function spotGoal(wh, stoppie)
  local hard = hardness()
  local bySpeed = stoppie and
    WH.ST_SLOW + (WH.ST_FAST - WH.ST_SLOW) * clamp((S.speed - WH.ST_V0) / (WH.ST_V1 - WH.ST_V0), 0, 1) or
    SPOT_SLOW + (SPOT_FAST - SPOT_SLOW) * clamp((S.speed - SPOT_V0) / (SPOT_V1 - SPOT_V0), 0, 1) +
    (WH.SPOT_TOP - SPOT_FAST) * clamp((S.speed - SPOT_V1) / (WH.SPOT_VTOP - SPOT_V1), 0, 1)
  if not wh then return bySpeed end
  -- (gaining speed takes a wheelie's spot up; a stoppie's goes up with how hard the bike is slowing)
  local acc = SPOT_ACC * clamp(wh.acc or 0, -4, 4) * (stoppie and -1 or 1)
  local wander = (0.03 + 0.09 * hard) *
    (0.6 * math.sin(wh.tm * 1.1 + wh.seed * 1.9) + 0.4 * math.sin(wh.tm * 2.7 + wh.seed * 0.6))
  return clamp(bySpeed + acc + wander, -SPOT_MOST, SPOT_MOST)
end

-- How far up the mod's help brings the front when a wheelie is asked for: a little under where the green spot is
-- at this speed, and further under it the harder the difficulty. From there it is the rider's throttle that
-- carries it up to the spot, or it falls back.
local function liftNeedle(stoppie) return clamp(spotGoal(nil, stoppie) - 0.05 - 0.3 * hardness(), -0.85, 0.3) end

local function wheelieStart(kind, now)
  S.wh = {kind = kind, since = now, b = nil, t = 0, tm = 0, dist = 0, seed = (now % 997) / 97, airMs = 0, top = 0}
  S.lift, S.setDown, S.shown = nil, nil, nil
end

-- When a wheelie is over its length stands for a moment under where the dial was, with the longest one so far (kept
-- in store.json), or NEW BEST. A wheelie counts once it has lasted WH.COUNT_S, and only when it is ridden out: one
-- that loops out, or goes over on its side, is lost.
WH.SHOW_MS, WH.LOST_MS, WH.COUNT_S = 2600, 1600, 0.8
KEYS.GONE_MS = 1000  -- no controller for this long: there is none
function WH.bests()
  local t = {}
  for k, v in pairs(S.best) do t[k] = v end
  return t
end
function WH.result(wh, now, how)
  if wh.t < WH.COUNT_S or how == "over" then return end
  local stoppie = wh.kind == "stoppie"
  if how == "loop" then
    S.shown = {car = S.kind == KIND.car, lost = stoppie and "ENDO" or "LOOPED OUT", untilAt = now + WH.LOST_MS}
    return
  end
  local m = math.floor(wh.dist + 0.5)
  if m < 1 then return end
  -- (one that balanced itself has a best of its own: the ones the rider balanced are worth more)
  local key = S.kind == KIND.car and "drag" or wh.auto and wh.kind .. "_auto" or wh.kind
  local was = S.best[key]
  if m > was then
    S.best[key] = m
    SAVE.later("best", WH.bests())
  end
  S.shown = {m = m, stoppie = stoppie, car = S.kind == KIND.car, best = m > was, was = was, untilAt = now + WH.SHOW_MS}
end

local function wheelieEnd(now, how)
  local wh = S.wh
  S.wh = nil
  if not wh then return end
  -- (one that balances itself is up for as long as the stick is back: after a jump, a knock or a stop it comes up
  -- again without the stick having to be let go first, and after the first two without the throttle)
  local lost = wh.auto and wh.kind == "wheelie" and (how == "air" or how == "down")
  S.comingDown, S.repull = not (lost or wh.auto and how == "slow"), false
  S.again = lost or nil
  local sign = wh.kind == "wheelie" and 1 or -1
  if (S.whSaid or 0) < 40 then
    S.whSaid = (S.whSaid or 0) + 1
    local n = wh.auto
    vh.log(string.format("%s: %s %.1f s, %.0f m, highest %.0f degrees, ended: %s (%s)%s%s", TAG, wh.kind, wh.t,
      wh.dist, wh.top / RAD, how, n and string.format("by itself: asked for %.0f degrees, %s", n.asked / RAD,
        n.t > 0 and string.format("%.0f to %.0f", n.least / RAD, n.most / RAD) or "not there yet") or
        "needle " .. (wh.b and string.format("%+.2f", wh.b) or "not yet"),
      STEER.says(wh), DRIVE.says(wh)))
  end
  WH.result(wh, now, how)
  if how == "loop" then
    local flips = cfg.loop_out
    if S.kind == KIND.car then flips = cfg.drag_flip end
    if flips then
      S.loopOut = {untilAt = now + LOOP_MS, sign = sign}
      S.quietUntil = now + LOOP_MS + QUIET_MS
    elseif cfg.soft_set_down then
      S.setDown = {untilAt = now + 900, sign = sign}
    end
    return
  end
  if cfg.soft_set_down and not S.guide and how ~= "air" and how ~= "over" then
    S.setDown = {untilAt = now + 900, sign = sign}
  end
end

-- A wheelie that balances itself (wheelie_auto). claus's word, Dec 29: "make it auto so that it auto balances perfectly
-- at the perfect angle point, and then you just correct speed and hold it up, I guess, with just pulling back. But like
-- there's no balancing made by player." So the stick held back is all there is to it: the front comes up to the menu's
-- Wheelie angle and stays there, whatever the throttle and the brake do, and those are left to the bike's speed. The
-- stick let go, or pushed forward, sets it down. There is no needle, so no dial, and nothing to loop out from. A
-- stoppie likewise: the brake with the stick held forward.
-- GAS: on this much throttle the stick back lifts the front (off it, a rider leans back for other things), after
-- PULL_MS on less than the full throttle, so a flick of the stick for a hop lifts nothing. LET_MS: the stick may pass
-- through its middle (or a little under it: FORWARD) for so long, on its way round from one side to the other.
WH.AUTO = {GAS = 0.2, PULL = 0.4, PULL_MS = 200, LET_MS = 120, FORWARD = -0.3, NEAR = 4 * RAD}
-- The angle asked for slows as it nears the one to hold (EASE, 1/s), so the bike doesn't swing past it.
WH.AUTO.EASE, WH.AUTO.SLOW = 5, 6 * RAD
function WH.autoRate(goal, most)
  local a = WH.AUTO
  return clamp(a.EASE * math.abs(goal - (S.pc and S.pc.target or S.pitch)), a.SLOW, most)
end
-- is the front asked for?
function WH.pulled(now, throttle, brake, sy)
  local a = WH.AUTO
  if sy <= 0 then S.again = nil end
  if sy < a.PULL or (throttle < a.GAS and not S.again) or brake > 0.3 then S.pulledAt = nil return false end
  S.pulledAt = S.pulledAt or now
  return throttle > 0.8 or now - S.pulledAt >= a.PULL_MS
end
function WH.hold(now, dt, car, brake, sy, mid)
  local wh, a = S.wh, WH.AUTO
  local stoppie = wh.kind == "stoppie"
  local lean, up = stoppie and -sy or sy, S.pitch * (stoppie and -1 or 1)
  wh.b, wh.c, wh.upB, wh.upC, wh.hold = nil, nil, nil, nil, nil
  local n = wh.auto or {t = 0, least = 0, most = 0, let = 0}
  wh.auto, n.asked = n, mid
  n.let = lean > 0 and 0 or n.let + dt * 1000
  if lean < a.FORWARD or n.let > a.LET_MS or (stoppie and brake < 0.1) then wheelieEnd(now, "let go") return end
  -- (from once it is there: how well it was held, for its line in the log)
  if n.t > 0 or math.abs(up - mid) < a.NEAR then
    n.least, n.most = n.t > 0 and math.min(n.least, up) or up, n.t > 0 and math.max(n.most, up) or up
    n.t = n.t + dt
  end
  local goal = stoppie and -mid or mid
  pitchRamp(car, goal, WH.autoRate(goal, stoppie and STOPPIE_RATE or LIFT_RATE), dt, true)
end

-- The guide (for a rider with no controller and no lean keys): the wheelie and the stoppie are the game's own,
-- and the mod pushes nothing while one is up: no help up, no holding, no loop-out, no setting down. The dial shows
-- where in that wheelie the bike is: its needle is the bike's real angle, from GUIDE.LOW degrees at DOWN to
-- GUIDE.HIGH at OVER, and the green spot is where the wheelie is at its best: as high as the nose goes while the
-- engine still drives the bike, and that is a different angle at every speed. From rides' recordings (a sanchez,
-- wide open, m/s2 gained by speed and nose angle): at 5 to 10 m/s 9 to 13 all the way up to 55 degrees; at 10 to
-- 15, 6 up to 48 degrees and 2.7 over it; at 15 to 20, 4 up to 48; at 20 to 25, 5 under 24 degrees, 2.7 at 24
-- to 40 and 2 over it; at 25 to 30, 1 to 2. The faster the bike the less the engine has left, and the lower the
-- nose has to ride for it to go on pulling. So the green's middle (GUIDE.BY_SPEED, m/s and degrees, a straight
-- line between) is 44 degrees at 8 m/s and under, 37 at 15, 30 at 22 and 24 from 28, 7 each way: under it the
-- front is on its way down, over it the bike only loses speed. A stoppie's is a first guess (the game's own
-- reaches some 17 degrees on the full brake).
WH.GUIDE = {LOW = 6, HIGH = 62, BY_SPEED = {{8, 44}, {15, 37}, {22, 30}, {28, 24}}, HALF = 7, SHOW = 0.25,
  ST_LOW = 3, ST_HIGH = 31, ST_MID = 14, ST_HALF = 4}
-- the best nose angle at this speed, degrees
function WH.ideal(v)
  local t = WH.GUIDE.BY_SPEED
  if v <= t[1][1] then return t[1][2] end
  for i = 2, #t do
    if v <= t[i][1] then
      return t[i - 1][2] + (t[i][2] - t[i - 1][2]) * (v - t[i - 1][1]) / (t[i][1] - t[i - 1][1])
    end
  end
  return t[#t][2]
end
function WH.guide(now, dt, brake)
  local g = WH.GUIDE
  local pitch = S.pitch
  S.lift, S.setDown, S.loopOut = nil, nil, nil
  if not S.wh then
    if S.inAir then return end
    if S.onAll or math.abs(pitch) < 3 * RAD then S.comingDown = nil end
    if not S.onAll and S.speed > 1.5 and math.abs(S.roll) < 40 * RAD then
      if pitch > WH_MIN then wheelieStart("wheelie", now)
      elseif pitch < -WH_MIN and S.speed > 3 and brake > 0.15 then wheelieStart("stoppie", now) end
    end
    if not S.wh then return end
  end
  local wh = S.wh
  local stoppie = wh.kind == "stoppie"
  local a = pitch * (stoppie and -1 or 1)
  if S.inAir then
    wh.airMs = wh.airMs + dt * 1000
    if wh.airMs > BLIP_MS then wheelieEnd(now, "air") end
    return
  end
  wh.airMs = 0
  if S.onAll and a < WH_MIN * 0.6 then wheelieEnd(now, "down") return end
  if S.speed < (stoppie and 1.2 or 0.8) then wheelieEnd(now, "slow") return end
  if math.abs(S.roll) > 45 * RAD then wheelieEnd(now, "over") return end
  wh.t = wh.t + dt
  wh.dist = wh.dist + S.speed * dt
  wh.top = math.max(wh.top, a)
  -- (a nose that is up for a moment over a bump is no wheelie to show a dial for)
  if wh.t < g.SHOW then return end
  wh.tm = wh.tm + dt
  local low, high, mid, half = g.LOW, g.HIGH, WH.ideal(S.speed), g.HALF
  if stoppie then low, high, mid, half = g.ST_LOW, g.ST_HIGH, g.ST_MID, g.ST_HALF end
  -- (the spot doesn't jump with the speed's jitter: it gets to its place at a few degrees a second)
  wh.mid = wh.mid and wh.mid + clamp(mid - wh.mid, -12 * dt, 12 * dt) or mid
  mid = wh.mid
  local middle, span = (low + high) / 2 * RAD, (high - low) / 2 * RAD
  wh.b = clamp((a - middle) / span, -1, 1)
  wh.c = (mid * RAD - middle) / span
  wh.half = half * RAD / span
end

local function wheelieTick(now, dt, car, pad, throttle, brake)
  if S.guide then return WH.guide(now, dt, brake) end
  local sy = S.keys and S.keyLean or stickY(pad)
  local bp = balancePoint()
  local pitch = S.pitch
  local auto = S.auto and S.kind ~= KIND.car
  -- a wheelie (front up) or a stoppie (back up), one end on the ground and rolling
  if not S.wh then
    if S.inAir or now < (S.quietUntil or 0) then
      S.lift = nil
      return
    end
    -- A wheelie is the rider's doing: it starts with the stick pulled back, not because a jump or a bump has the
    -- front in the air. And one that has just ended isn't caught again on its way down while the stick is still
    -- held back from it: only once the front has been down, or the stick let go and pulled afresh.
    if S.onAll or math.abs(pitch) < 3 * RAD then S.comingDown = nil end
    if S.comingDown and sy < 0.15 then S.repull = true end
    if not S.onAll and S.speed > 1.5 and math.abs(S.roll) < 40 * RAD then
      if pitch > WH_MIN and sy > 0.3 and (not S.comingDown or S.repull) then wheelieStart("wheelie", now)
      elseif pitch < -WH_MIN and S.speed > 3 and brake > 0.15 and sy < -0.3 and not S.comingDown then
        -- (a stoppie is asked for too: the brake with the stick forward, not a hard stop that tips the bike)
        wheelieStart("stoppie", now)
      end
    end
    if not S.wh then
      -- the assists: they bring an end up until the wheelie is there
      if S.speed > 2 then
        local up = auto and bp or bp + liftNeedle() * meterSpan(bp)
        -- (on the keys always: with no stick the game has no wheelie of its own to be got up into)
        local asked
        if auto then asked = WH.pulled(now, throttle, brake, sy)
        else asked = (cfg.wheelie_assist or S.keys) and throttle > 0.8 and sy > 0.5 and S.speed < 30 end
        if asked and pitch < up - 2 * RAD and (not S.comingDown or S.repull) then
          S.lift = {untilAt = now + 80, goal = up,
            rate = auto and WH.autoRate(up, LIFT_RATE) or LIFT_RATE * (1 - 0.35 * hardness()) * (0.6 + 0.4 * sy)}
        elseif (cfg.stoppie_assist or S.keys) and brake > 0.7 and sy < -0.5 and S.speed > 5 and not S.comingDown then
          local mid = bp * STOPPIE_MID
          local back = auto and mid or mid + liftNeedle(true) * meterSpan(mid, true)
          if pitch > -(back - 2 * RAD) then
            local rate = STOPPIE_RATE * (1 - 0.35 * hardness()) * (0.6 - 0.4 * sy)
            S.lift = {untilAt = now + 80, goal = -back, rate = rate}
          end
        end
      end
      local l = S.lift
      if l then
        if now >= l.untilAt or math.abs(l.goal - pitch) < 1.5 * RAD then S.lift = nil
        else pitchRamp(car, l.goal, l.rate, dt, auto) end
      end
      return
    end
  end
  local wh = S.wh
  local stoppie = wh.kind == "stoppie"
  local sign = stoppie and -1 or 1
  local bpk = stoppie and bp * STOPPIE_MID or bp
  local span = meterSpan(bpk, stoppie)
  -- (where the mod's help ends and the dial's needle begins: a little under the green spot at this speed)
  local from = bpk + liftNeedle(stoppie) * span
  local a = pitch * sign  -- how far up this end is
  if S.inAir then
    -- off the ground for a moment (a bump): nothing is pushed and the needle waits. Longer: it was a jump
    wh.airMs = wh.airMs + dt * 1000
    if wh.airMs > BLIP_MS then wheelieEnd(now, "air") end
    return
  end
  wh.airMs = 0
  if S.onAll and a < least() * 0.6 then wheelieEnd(now, "down") return end
  -- (a car's front is down once it has been on all its wheels for a moment, whatever its angle: up a slope, or sat on
  -- its springs under the throttle, its nose is higher than that with nothing in the air)
  wh.allMs = S.onAll and (wh.allMs or 0) + dt * 1000 or 0
  if S.kind == KIND.car and wh.allMs > WH.ALL_MS then wheelieEnd(now, "down") return end
  if S.speed < (stoppie and 1.2 or 0.8) then wheelieEnd(now, "slow") return end
  if math.abs(S.roll) > 45 * RAD then wheelieEnd(now, "over") return end
  wh.t = wh.t + dt
  wh.dist = wh.dist + S.speed * dt
  wh.top = math.max(wh.top, a)
  if auto then return WH.hold(now, dt, car, brake, sy, bpk) end
  -- the needle takes over once the end is nearly up there (or after a moment, whichever is first)
  if not wh.b then
    if a >= from - 3 * RAD or wh.t > 0.6 then
      wh.b = clamp((a - bpk) / span, -0.85, 0.3)
      -- the green spot starts where the speed has it, but near the bike: it doesn't begin out of the needle's reach
      wh.c = clamp(spotGoal(wh, stoppie), wh.b - WH.SPOT_NEAR, wh.b + WH.SPOT_NEAR)
    else
      -- still coming up: on the throttle (a stoppie: on the brake) the mod helps it up to where the needle begins
      local going = stoppie and brake > 0.3 or (not stoppie and throttle > 0.3)
      if going then pitchRamp(car, sign * from, LIFT_RATE * 0.8, dt) end
      -- The dial is there from the first moment, with the end on its way up as its needle: a stoppie on a short
      -- press of the brake, down again before the back was up there, still gets its dial.
      wh.upB = clamp((a - bpk) / span, -1, 1)
      wh.upC = clamp(spotGoal(nil, stoppie), wh.upB - WH.SPOT_NEAR, wh.upB + WH.SPOT_NEAR)
      return
    end
  end
  -- the needle
  wh.tm = wh.tm + dt
  local ease = clamp(wh.tm / (EASE_IN * (1 - 0.5 * hardness())), 0.25, 1)
  local diff = lively()
  -- the green spot on its way (how fast the bike is gaining or losing speed, smoothed over a third of a second)
  if wh.vWas and dt > 0 then
    wh.acc = (wh.acc or 0) + ((S.speed - wh.vWas) / dt - (wh.acc or 0)) * math.min(1, dt / 0.33)
  end
  wh.vWas = S.speed
  local goal = spotGoal(wh, stoppie)
  wh.c = wh.c + clamp(goal - wh.c, -SPOT_RATE * ease * dt, SPOT_RATE * ease * dt)
  local off = wh.b - wh.c  -- the needle from the spot
  local hard = hardness()
  local inst = (INST0 + INST_GROW * (1 + GROW_MORE * hard) * math.min(wh.tm, 14)) * (0.5 + 0.5 * diff) * ease *
    (1 + RUNAWAY * hard * off * off)
  -- What moves the needle is what moves a real wheelie. The engine carries it: the throttle lifts the front, and
  -- shut it drops. The brake
  -- brings it down, and fast: the save when it is going over (Cross counts as the brake too). The rider's weight,
  -- the stick, trims it and takes it down. A stoppie the other way round: the brake carries it, the throttle lets
  -- it down.
  local stop = math.max(brake, pad and pad.a and CROSS_BRAKE or 0)
  local gas, lean, slow = throttle, sy, stop
  if stoppie then gas, lean, slow = stop, -sy, throttle end
  -- The throttle that holds the needle still is about the one the bike keeps its speed on with the stick held
  -- back (a little over it, so a wheelie in the green gathers speed gently, the spot climbs and the nose with
  -- it): less of it and the bike slows, the spot comes down and the needle with it; more and both go up.
  -- That is where it begins. From there the holding throttle goes to the rider's own: the mean of what they have
  -- been giving for the last second or so (WH.HOLD_TAU), the stick held back counted as the throttle it is worth
  -- to the needle, between WH.HOLD_MIN and WH.HOLD_MAX. Ride the wheelie on more throttle and after a moment that
  -- is what holds the needle, and the bike gains speed; on less, and it slows down. The speed is the rider's to
  -- choose and the balance is kept about it, with a little more or less throttle than they have been giving.
  -- (With one holding throttle for everyone, a needle kept up was a bike gaining speed, 1 to 3 m/s2 in the rides'
  -- recordings: a wheelie could only get faster.) The full throttle still lifts the nose whatever came before
  -- it, and shut it still drops. A stoppie's brake the same way.
  local hold = wh.hold or (stoppie and WH.ST_HOLD or
    (WH.HOLD_SLOW + (WH.HOLD_FAST - WH.HOLD_SLOW) * clamp((S.speed - 8) / (15 - 8), 0, 1)))
  -- on the keys: held, the throttle is the holding one, and the key that lifts this end takes it on up to the full one
  if S.keys then
    gas = (stoppie and S.keyBrake or S.keyGas) * (hold + (1 - hold) * clamp(lean, 0, 1))
  end
  local down = stoppie and WH.ST_DOWN or WH.DOWN
  local given = gas + LEAN_BACK * math.max(lean, 0) / math.max(GAS, down / hold)
  -- (not in the wheelie's first second: the full throttle that brought the front up isn't what the rider rides on)
  if wh.tm > WH.HOLD_AFTER and not S.keys then
    hold = hold + (clamp(given, WH.HOLD_MIN, WH.HOLD_MAX) - hold) * math.min(1, dt / WH.HOLD_TAU)
  end
  wh.hold = hold
  wh.leanAvg = wh.leanAvg or lean
  wh.leanAvg = wh.leanAvg + (lean - wh.leanAvg) * math.min(1, dt / LEAN_TAU)
  wh.weight = (lean >= 0 and LEAN_BACK or LEAN_DOWN) * lean + LEAN_KICK * (lean - wh.leanAvg)
  -- (a key is always the whole way over: it weighs less than a stick at its end)
  if S.keys then wh.weight = (lean >= 0 and KEYS.UP or KEYS.DOWN) * lean end
  local braking = (BRAKE_EASY + BRAKE_SAVE * clamp(off, 0, 1)) * clamp(slow, 0, 1) ^ BRAKE_CURVE
  -- what the full throttle (a stoppie: the full brake) gives, what shut gives (never less than it did on the
  -- holding throttle of old, however little the rider has been riding on), and what this much of it does
  local full = math.max(GAS * (1 - hold), WH.UP_FULL)
  local shut = math.max(GAS * hold, down)
  local push = gas > hold and full * (gas - hold) / (1 - hold) or -shut * (hold - gas) / hold
  local input = push + wh.weight - braking
  -- the wheelie assist: so much of the needle's running away is taken off and a pull to the green spot put in its
  -- place, the wobble and the stick count for less. On the throttle (a stoppie: the brake) the wheelie then holds
  -- by itself; let go and the assist is off and the needle is on its way down.
  local help = helped() / 100
  if gas <= 0.15 and lean <= 0.2 then help = 0 end
  -- (on the keys the throttle is held all along, so the key that takes this end down is what says "down")
  if S.keys then help = help * (1 - clamp(-lean, 0, 1)) end
  local heard = ease * (1 - 0.5 * help)  -- how much of the rider's hand the needle hears
  -- running away from the spot; under it never more than a share of what the full throttle gives
  local run = inst * (1 - help) * off
  if off < 0 then run = math.max(run, -(WH.RUN_MOST + WH.RUN_HARD * hard) * heard * full) end
  local drift = run - ASSIST_PULL * help * off + 0.28 * diff * ease * (1 - help) * wobble(wh.t, wh.seed)
  wh.b = wh.b + (drift + heard * input) * dt
  if wh.b >= 1 then wheelieEnd(now, "loop") return end
  if wh.b <= -1 then wheelieEnd(now, "fall") return end
  -- hold the bike where the needle says
  pitchRamp(car, sign * (bpk + wh.b * span), HOLD_RATE, dt)
end

-- What goes on after a wheelie's end, each frame on the ground: a loop-out carries the nose on up, gently, until the
-- bike is past its own balance and goes over by itself; otherwise the end that was up is set down, not dropped.
local function afterWheelie(now, dt, car)
  local lo = S.loopOut
  if lo then
    local a = S.pitch * lo.sign
    local mid = balancePoint() * (lo.sign < 0 and STOPPIE_MID or 1)
    -- (a wheelie: on up to where the bike really goes over, whatever the dial's OVER end is)
    local past = math.max(mid + meterSpan(mid, lo.sign < 0) + LOOP_PAST, lo.sign > 0 and 76 * RAD or 0)
    if now >= lo.untilAt or S.inAir or a > past then
      S.loopOut = nil
      S.quietUntil = now + QUIET_MS
    else
      pitchRamp(car, lo.sign * 85 * RAD, LOOP_RATE, dt)
    end
    return true
  end
  local sd = S.setDown
  if sd and not S.wh then
    local a = S.pitch * sd.sign
    if now >= sd.untilAt or S.onAll or S.inAir or a < 2 * RAD then S.setDown = nil
    else pitchRamp(car, 0, SET_DOWN_RATE, dt) end
  end
  return false
end

-- ---- the hop -------------------------------------------------------------------------------------------------------
-- One push straight up at the bike's middle, over two frames. (No turning push with it: the bike stays as it is,
-- and in the air it is the game's.) Held, the button preloads the hop; let go, it pops. How much the game makes of
-- the push is learnt for each model from its hops on flat ground, and kept in store.json.

local HOP_CHARGE = 0.35   -- seconds of preload for the full hop
local HOP_MIN = 0.3       -- share of the full hop's height from a tap
local COYOTE = 0.18       -- seconds after leaving the ground that a hop still pops
local HOP_FRAMES = 2
-- m/s up or down: the hop's push is learnt only from a hop on flatter ground than this. On a ramp the ramp's own lift
-- was taken for the push (recorded: "asked for 5.2 m/s up and got 8.7", climbing at 10), and the next hops were low.
local HOP_FLAT = 1

-- The hop's other way in: the left stick flicked from its bottom to its top, a full hop at once. The stick has other
-- jobs, so it only counts when it is none of them:
--   * quick: from the last moment at the bottom to the first at the top in STROKE_MS, and straight through the middle
--     (a sweep round the rim is steering);
--   * not in a wheelie or a stoppie, nor just out of one: there forward brings the front down. (One younger than
--     YOUNG_MS is only what the flick's own pull at the bottom started on the throttle, and doesn't count);
--   * not on the brake (forward is a stoppie), not in the air, and not in the kickstart or straight after it.
local FLICK = {FAR = 0.7, SIDE = 0.6, STROKE_MS = 180, YOUNG_MS = 250, AFTER_MS = 400}

-- True on the frame the flick is made.
function FLICK.tick(now, pad, brake)
  if S.wh and now - S.wh.since > FLICK.YOUNG_MS then S.ridWhAt = now end
  local inAir = S.inAir and not (S.airSince and (now - S.airSince) / 1000 <= COYOTE)
  if not (cfg.hop and cfg.hop_flick and pad) or S.kick or S.hop or inAir or brake > 0.15
     or now - (S.ridWhAt or -1e9) < FLICK.AFTER_MS or math.abs(tonumber(pad.lx) or 0) > FLICK.SIDE then
    S.lowAt = nil
    return false
  end
  local y = stickY(pad)  -- (over zero: pulled back, the bottom)
  if y >= FLICK.FAR then
    S.lowAt = now
  elseif y <= -FLICK.FAR and S.lowAt then
    local quick = now - S.lowAt <= FLICK.STROKE_MS
    S.lowAt = nil
    return quick
  end
  return false
end

-- The hop itself, asked for: CHARGE is how much of its preload it has, 0 to 1.
function FLICK.pop(now, charge)
  local justLeft = S.airSince and (now - S.airSince) / 1000 <= COYOTE
  if (not S.inAir or justLeft) and now - S.lastHopAt > 350 and now >= (S.quietUntil or 0) then
    local h = cfg[S.kind.hopKey] * (HOP_MIN + (1 - HOP_MIN) * charge)
    local vz = math.sqrt(2 * G * h)
    local add = justLeft and vz * 0.75 or vz  -- off a lip: on top of what the ramp gave
    S.hopPush = {left = HOP_FRAMES, each = add * S.hopGain / HOP_FRAMES, want = add, fromVz = S.vz, at = now,
      h = h, frames = 0, best = S.vz, flat = not justLeft and math.abs(S.vz) < HOP_FLAT}
    S.lastHopAt = now
  end
end

local function hopTick(now, car, downNow, wasDown, flicked)
  if downNow and not wasDown then S.hop = {since = now} end
  if S.hop and downNow then S.hop.charge = clamp((now - S.hop.since) / 1000 / HOP_CHARGE, 0, 1) end
  if S.hop and not downNow and wasDown then
    local charge = S.hop.charge or 0
    S.hop = nil
    FLICK.pop(now, charge)
  end
  if flicked then
    S.lift = nil  -- (the front the flick's pull began to bring up)
    FLICK.pop(now, 1)
  end
  local hp = S.hopPush
  if hp then
    if hp.left > 0 then
      -- (entity, an impulse, straight up in the world's axes, component 0, not in the bike's axes, scaled by its mass)
      try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", car, 1, {x = 0.0, y = 0.0, z = hp.each}, false, false,
        true, false)
      hp.left = hp.left - 1
    else
      -- what the hop gave, against what it asked for: learnt for this bike
      hp.frames = hp.frames + 1
      hp.best = math.max(hp.best, S.vz + G * (now - hp.at) / 1000)
      if hp.frames >= 3 then
        local got = hp.best - hp.fromVz
        if hp.flat and got > 0.2 and hp.want > 0.5 then
          local ratio = got / hp.want
          if math.abs(ratio - 1) > 0.08 then
            S.hopGain = clamp(S.hopGain / (1 + (ratio - 1) * 0.7), 0.25, 4)
            if (S.hopSaid or 0) < 3 then
              S.hopSaid = (S.hopSaid or 0) + 1
              vh.log(string.format("%s: a hop asked for %.1f m/s up and got %.1f: the next asks %.2f times as much",
                TAG, hp.want, got, S.hopGain))
            end
            if S.name then
              local g = S.unsaved and S.unsaved.hop or vh.store.get("hop", {})
              if type(g) ~= "table" then g = {} end
              g[S.name] = math.floor(S.hopGain * 100 + 0.5) / 100
              SAVE.later("hop", g)
            end
          end
        end
        S.hopPush = nil
      end
    end
  end
end

-- ---- the ride recorder ---------------------------------------------------------------------------------------------
-- With record = true in config.lua, every tick of a wheelie or a hop (and half a second before and after) goes to
-- bikelog-<model>.csv beside config.lua: what the bike did, what the pad asked and what the mod pushed. That is
-- what shows how the game takes the pushes, and what a bike's numbers are tuned from. The newest thousand rows are
-- kept; the file is written when the bike is back to plain riding, at most every minute, and on leaving the bike.
-- Off as the mod comes, and not in the menu: it is for tuning a bike, not for riding one.

local REC = {rows = {}, ring = {}, hot = -1, dirty = false, wroteAt = -1e9,
  MOST = 1000, RING = 12, EVERY_MS = 30, SAVE_MS = 60000}
-- (how long a save takes is timed with os.clock where the mod has it, to the millisecond; vh.ticks moves in steps of
-- some 16 ms on Windows, so with it only a save of two steps is called slow)
if type(os) == "table" and type(os.clock) == "function" then
  REC.clock, REC.SLOW = function() return os.clock() * 1000 end, 4
else
  REC.clock, REC.SLOW = vh.ticks, 20
end
-- (kept light: a row every 30 ms at most, the last thousand rows, and the file, some 170 KB, saved no more than
-- every minute and only while just riding, so that no save is felt as a hitch as the dial goes away)
local REC_HEAD = "t_ms,dt_ms,mode,z,hag,speed,vz,pitch,roll,wp,wy,wr,air,all,thr,brk,ly,lx,needle,target,up,hdg," ..
  "x,y,held,spot"

local function recMode()
  if S.loopOut then return "loop" end
  if S.wh then return S.wh.kind .. (S.wh.b and "" or "-up") end
  if S.hopPush then return "hop" end
  if S.lift then return "lift" end
  if S.setDown then return "setdown" end
  if S.inAir then return "air" end
  return "ride"
end

local function recWrite(now)
  if not (REC.dirty and S.name) then return end
  REC.dirty, REC.wroteAt = false, now
  local name = "bikelog-" .. S.name:gsub("[^%w_%-]", "") .. ".csv"
  local t0 = REC.clock()
  local good, err = pcall(vh.write_file, name, REC_HEAD .. "\n" .. table.concat(REC.rows, "\n") .. "\n")
  local took = REC.clock() - t0
  if took >= REC.SLOW and (REC.slowSaid or 0) < 5 then
    REC.slowSaid = (REC.slowSaid or 0) + 1
    vh.log(string.format("%s: saving the ride recording took %.0f ms (%d rows): record = false in config.lua " ..
      "turns it off", TAG, took, #REC.rows))
  end
  if not good and not REC.failed then
    REC.failed = true
    vh.log(TAG .. ": can't write " .. name .. ": " .. tostring(err))
  end
end

local function recTick(now, dt, pad, throttle, brake)
  if not cfg.record or REC.failed then return end
  if now - (REC.rowAt or -1000) < REC.EVERY_MS then return end
  REC.rowAt = now
  local mode = recMode()
  local row = string.format("%.0f,%.1f,%s,%.2f,%.2f,%.1f,%.2f,%.1f,%.1f,%.2f,%.2f,%.2f,%d,%d,%.2f,%.2f,%.2f,%.2f," ..
    "%s,%s,%.3f,%.1f,%.1f,%.1f,%.1f,%s", now, dt * 1000, mode, S.pos and S.pos.z or 0, S.hag or -1,
    S.speed, S.vz, S.pitch / RAD, S.roll / RAD, S.w.p, S.w.y, S.w.r, S.inAir and 1 or 0, S.onAll and 1 or 0,
    throttle, brake, S.keys and -(S.keyLean or 0) or pad and tonumber(pad.ly) or 0, pad and tonumber(pad.lx) or 0,
    S.wh and S.wh.b and string.format("%.2f", S.wh.b) or "", S.pc and string.format("%.1f", S.pc.target / RAD) or "",
    S.pushed or 0, S.prevO and math.atan(S.prevO.F.x, S.prevO.F.y) / RAD or 0, S.pos and S.pos.x or 0,
    S.pos and S.pos.y or 0, S.pc and S.pc.i or 0, S.wh and S.wh.c and string.format("%.2f", S.wh.c) or "")
  if mode ~= "ride" then REC.hot = now + 500 end
  if now <= REC.hot then
    for _, r in ipairs(REC.ring) do REC.rows[#REC.rows + 1] = r end
    REC.ring = {}
    REC.rows[#REC.rows + 1] = row
    REC.dirty = true
    if #REC.rows > REC.MOST + 200 then
      local keepFrom, rows = #REC.rows - REC.MOST, {}
      for i = keepFrom + 1, #REC.rows do rows[#rows + 1] = REC.rows[i] end
      REC.rows = rows
    end
  else
    REC.ring[#REC.ring + 1] = row
    if #REC.ring > REC.RING then table.remove(REC.ring, 1) end
    if REC.dirty and now - REC.wroteAt >= REC.SAVE_MS then recWrite(now) end
  end
end

-- ---- the HUD -------------------------------------------------------------------------------------------------------

local WHITE, DIM, AMBER, GREEN, RED = 0xFFFFFFFF, 0xFFFFFFA0, 0xFFB300FF, 0x6CF08AFF, 0xFF3B30FF
local DIAL = {R = 30, SWEEP = 135 * RAD, styles = {}, made = 0}

-- The lettering: Impact (ViceHook's font 1) with a thin outline in deep sea green, so it reads over the sky and
-- the road with no box behind it. A style is made once for each size, colour and alignment and kept (ViceHook keeps
-- no more than 256 for the whole mod: past 120 here the text is plain).
DIAL.OUTLINE = 0x06201CFF
function DIAL.write(text, x, y, size, color, align)
  align = align or 0
  if HAS.styled then
    local key = string.format("%.5f %d %d", size, color, align)
    local st = DIAL.styles[key]
    if st == nil and DIAL.made < 120 then
      DIAL.made = DIAL.made + 1
      st = vh.text_style({size = size, font = 1, color = color, align = align, outline = size * 0.07,
        outline_color = DIAL.OUTLINE}) or false
      DIAL.styles[key] = st
    end
    if st then return vh.draw.text_styled(text, x, y, 0, 0, st) end
  end
  vh.draw.text(text, x, y, size, color, align, 1)
end

local function geometry()
  local sw, sh = 1920, 1080
  if HAS.screen then
    local w, h = C.screen()
    if w and h and h > 0 then sw, sh = w, h end
  end
  local ar, k = sw / sh, cfg.dial_scale
  local g = {}
  function g.W(px) return px / 1080 * k / ar end
  function g.H(px) return px / 1080 * k end
  return g
end

-- The balance dial: small and round, beside the bike (to its right, so the eyes stay on the wheelie): a dotted
-- track round a circle (on a dark disc with a faint rim with dial_back), from DOWN at the lower left over the top
-- to OVER at the lower right, red at both ends. On the track sit the green spot (where the bike balances just now)
-- and the needle, a small bright dot: keep the dot in the green. In its middle, the metres ridden.
-- It is kept light: the track (and the disc) is drawn once into a layer, so a frame is that layer, two dots and
-- the metres.
function DIAL.dot(g, x, y, d, c)
  if HAS.gradient then
    vh.draw.gradient(x - g.W(d / 2), y - g.H(d / 2), g.W(d), g.H(d), c, c, false, g.H(d / 2))
  else
    vh.draw.rect(x - g.W(d / 2), y - g.H(d / 2), g.W(d), g.H(d), c)
  end
end
function DIAL.at(g, cx, cy, b)
  local a = b * DIAL.SWEEP
  return cx + g.W(DIAL.R) * math.sin(a), cy - g.H(DIAL.R) * math.cos(a)
end
function DIAL.back(g, cx, cy)
  local d = (DIAL.R + 16) * 2
  local x, y = cx - g.W(d / 2), cy - g.H(d / 2)
  -- (the dark disc only with dial_back: without it the track's dots stand on the game's picture, brighter)
  if not cfg.dial_back then d = 0
  elseif HAS.gradient then
    vh.draw.gradient(x, y, g.W(d), g.H(d), 0x0A0A0ED8, 0x0A0A0E80, false, g.H(d / 2))
    vh.draw.gradient(x, y, g.W(d), g.H(d), 0xFFFFFF30, 0xFFFFFF10, false, g.H(d / 2), g.H(1.5))
  else
    vh.draw.rect(x, y, g.W(d), g.H(d), 0x0A0A0EB0)
  end
  for i = -12, 12 do
    local b = i / 12
    local tx, ty = DIAL.at(g, cx, cy, b)
    DIAL.dot(g, tx, ty, 4, math.abs(b) >= 0.64 and (d > 0 and 0xFF3B30D0 or 0xFF3B30FF) or
      (d > 0 and 0xFFFFFF40 or 0xFFFFFFB0))
  end
end

-- (a car is wider on the screen than a bike: its dial stands further out)
function DIAL.x(car) return car and math.min(cfg.dial_x + 0.07, 0.95) or cfg.dial_x end

local function drawBalance(g, now)
  local wh = S.wh
  local cx, cy = DIAL.x(S.kind == KIND.car), cfg.dial_y
  if HAS.layers then
    local w1, h1 = g.W(1), g.H(1)
    if not DIAL.layer or DIAL.w1 ~= w1 or DIAL.h1 ~= h1 or DIAL.atX ~= cx or DIAL.atY ~= cy or
       DIAL.backed ~= cfg.dial_back then
      DIAL.backed = cfg.dial_back
      local layer = vh.layer_begin(DIAL.layer)
      if layer then
        DIAL.back(g, cx, cy)
        vh.layer_end()
        DIAL.layer, DIAL.w1, DIAL.h1, DIAL.atX, DIAL.atY = layer, w1, h1, cx, cy
      else
        HAS.layers = false
      end
    end
  end
  if HAS.layers then vh.draw.layer(DIAL.layer, 0, 0) else DIAL.back(g, cx, cy) end
  local spot, half = clamp(wh.c or wh.upC or 0, -0.9, 0.9), wh.half or greenHalf()
  local x, y = DIAL.at(g, cx, cy, spot)
  DIAL.dot(g, x, y, 2 * DIAL.R * math.sin(half * DIAL.SWEEP), cfg.dial_back and 0x6CF08A90 or 0x6CF08AB0)
  local b = clamp(wh.b or wh.upB, -1, 1)
  local c = math.abs(b - spot) < half and WHITE or (math.abs(b) < 0.64 and AMBER or RED)
  if math.abs(b) >= 0.64 and (now // 90) % 2 == 0 then c = WHITE end
  x, y = DIAL.at(g, cx, cy, b)
  DIAL.dot(g, x, y, 10, c)
  local m = math.floor(wh.dist + 0.5)
  if DIAL.m ~= m then DIAL.m, DIAL.text = m, m .. " m" end
  DIAL.write(DIAL.text, cx, cy - g.H(9), g.H(18), WHITE, 1)
end

-- ---- the kickstart -------------------------------------------------------------------------------------------------
-- Getting on a motorbike or a quad, its engine is off and stays off whatever is pressed. The throttle brings up the
-- kick's display where the balance dial is, and the left stick is the kick lever: taken to its top and then to its
-- bottom in one quick stroke is a kick (the way back up is only the lever coming up again). How many kicks it takes
-- isn't shown: every time the rider gets on, one kick on a bike he has already been on this run, and one to three,
-- at random, on one he hasn't. A slow stroke is no kick. Each kick dips the bike.
-- The engine: the game is asked to keep it off on every frame (it starts it again by itself otherwise). Kicked
-- over, the game is asked for a second and a half more to keep it running: the throttle, held all the while, has
-- asked the game for a start of its own, and that one otherwise runs on after the kick and takes the engine through
-- its starter once more. The mod only asks, so it checks: a bike that drives off on the throttle all the same is
-- given up on, twice and the kickstart is off for the run (and the log says so).
-- Only a bike the rider is seen getting on: never the one he is riding when the mod loads, nor one already rolling.
-- With no controller in his hands as he gets on, the two lean keys are the lever: forward, then back (the top, then the
-- bottom), within KEYS_MS, for that is two fingers and not one thumb. (config.lua without lean keys: the engine is the
-- game's, a lever needs one or the other.) Whether a bike was left running the game
-- doesn't say, so that is never guessed at.
local KICK = {FAR = 0.6, STROKE_MS = 320, MOST = 3, SHOW_MS = 5000, DONE_MS = 900, HOLD_MS = 1500, PAD_MS = 15000,
  HINT_MS = 2500, WORD_MS = 700, BOB = 0.5, strikes = 0, said = 0, seen = {}, seens = 0,
  HOW = "LEFT STICK UP, THEN DOWN", KEYS_MS = 450, LEVER_X = 21, LEVER_Y = 2.5}

-- Asks the game for the engine on or off, through core.lua's gate: only a motorbike's or a quad's is ever turned off
-- here. True if the game took the call, false if it didn't, nil if the bike is gone.
function KICK.engine(car, on, auto) return C.engine("kick", car, on, auto) end

-- The first time ever that a rider sits on the throttle with the display up and nothing happens, he is told whose
-- doing it is and where it is switched off: once, kept in store.json. (A bike that doesn't start is the last thing
-- he expects of a wheelie mod. What the lever wants, the display says itself. Short: a note is one line.)
function KICK.hint()
  KICK.hinted = true
  local h = vh.store.get("hints", {})
  if type(h) ~= "table" then h = {} end
  if h.kick == true then return end
  h.kick = true
  vh.store.set("hints", h)
  local with = C.opener()
  C.note(TAG .. " kickstart: " .. (with and "the " .. with .. " menu" or "config.lua") .. " turns it off")
end

function KICK.say(text)
  if KICK.said < 80 then
    KICK.said = KICK.said + 1
    vh.log(TAG .. ": kickstart: " .. text)
  end
end

function KICK.arm(car, now, pad)
  S.kick = nil
  if not cfg.kickstart or KICK.off or not S.kind or S.kind == KIND.bicycle then return end
  local onPad = pad and now - (C.padUsedAt or -1e9) <= KICK.PAD_MS
  if not onPad and not KEYS.on() then return end
  if S.speed > 3 then return end
  if not onPad then S.keys = true end
  -- one kick on a bike already been on this run, one to three at random on a new one
  local known = KICK.seen[car] == true
  if KICK.seens > 24 then KICK.seen, KICK.seens = {}, 0 end
  if not known then KICK.seen[car], KICK.seens = true, KICK.seens + 1 end
  local roll = math.random and math.random() or (now % 997) / 997
  local need = known and 1 or clamp(1 + math.floor(roll * KICK.MOST), 1, KICK.MOST)
  S.kick = {car = car, need = need, done = 0, v0 = S.speed, gasMs = 0, fails = 0}
  KICK.say(string.format("%s takes %d kick%s (%s)", S.name or "the bike", need, need == 1 and "" or "s",
    known and "been on it before" or "a new bike"))
end

-- A bike the gears stalled (too high a gear for its speed): one kick and it runs again. True if the lever has it now;
-- false and the gears start it their own way (the kickstart off, a bicycle, no controller, still rolling).
C.kickWaiting = function(car)
  local k = S.kick
  return k ~= nil and k.car == car and not k.startedAt
end
C.kickAgain = function(car, now)
  if C.kickWaiting(car) then return true end
  if not cfg.kickstart or KICK.off then return false end
  if car ~= S.car or not S.ready or S.skip or S.kind == KIND.bicycle then return false end
  if not C.pad() or now - (C.padUsedAt or -1e9) > KICK.PAD_MS or S.speed > 3 then return false end
  S.wh, S.lift, S.hop = nil, nil, nil
  S.kick = {car = car, need = 1, done = 0, v0 = S.speed, gasMs = 0, fails = 0,
    showUntil = now + KICK.SHOW_MS}
  KICK.engine(car, false, false)
  KICK.say((S.name or "the bike") .. " stalled: one kick starts it again")
  return true
end

-- the kickstart is given up on for this bike (and after the second time for the run): the engine is the game's
function KICK.give(why)
  local k = S.kick
  S.kick = nil
  if k then KICK.engine(k.car, true, true) end
  KICK.strikes = KICK.strikes + 1
  if KICK.strikes >= 2 then KICK.off = true end
  KICK.said = math.min(KICK.said, 79)
  KICK.say(why .. (KICK.off and ": no kickstart again this run" or ": none on this bike"))
end

-- Off the bike, or the mod or the kickstart turned off: nothing of the engine is left held. Still in the seat of
-- a bike that wasn't started (the mod or the kickstart turned off under him), it runs, the game as it comes; out
-- of the seat, getting off included, it stays off and is free to start by itself.
function KICK.leave()
  local k = S.kick
  S.kick = nil
  if k and not k.startedAt then
    KICK.engine(k.car, S.me ~= nil and try("VEHICLE::GET_PED_IN_VEHICLE_SEAT", k.car, -1) == S.me, true)
  end
end

function KICK.kicked(now, car, ms)
  local k = S.kick
  k.done = k.done + 1
  if not S.inAir and S.speed < 3 then
    try("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", car, 1, {x = 0.0, y = 0.0, z = -KICK.BOB}, false, false,
      true, false)
  end
  local started = k.done >= k.need
  KICK.say(string.format("kick %d of %d (a stroke of %d ms)%s", k.done, k.need, ms, started and ": started" or ""))
  if started then
    KICK.engine(car, true, true)
    k.startedAt = now
  else
    k.word, k.wordUntil = "AGAIN", now + KICK.WORD_MS
  end
end

-- Walking the bike back before its kick: the brake at a standstill, as on a bike that runs. The rider's feet pushing it
-- back are the game's own reverse, and the game only does that with the engine on (a push by the mod moved nothing: the
-- brake holds the wheels, seen in a ride's log). So for as long as the brake is held the game has its engine, on at
-- once with no starter, and it is off again the moment the brake is let go or the throttle is touched. No kick is
-- spent. Rolling forward the brake is a brake. True while he walks it.
function KICK.walk(throttle, brake)
  local k, o = S.kick, S.prevO
  local was = k.walkPos
  k.walkPos = o.pos
  k.along = 0  -- (how fast it goes forward: the game's speed has no direction, where the bike went has)
  if was then
    local d = (o.pos.x - was.x) * o.F.x + (o.pos.y - was.y) * o.F.y + (o.pos.z - was.z) * o.F.z
    k.along = d < 0 and -S.speed or S.speed
  end
  local on = brake > 0.15 and throttle < 0.2 and not S.inAir and (k.walkFrom ~= nil or k.along < 0.5)
  if on then
    if not k.walkFrom then k.walkFrom, k.walkFast = o.pos, 0 end
    k.walkFast = math.max(k.walkFast, -k.along)
  elseif k.walkFrom then
    local a, b = k.walkFrom, o.pos
    KICK.say(string.format("walked back %.1f m, up to %.1f m/s, the engine off again",
      math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2), k.walkFast))
    k.walkFrom = nil
  end
  return on
end

-- each frame on the bike; true while the engine is kept off
function KICK.tick(now, dt, car, pad, throttle, brake)
  local k = S.kick
  if not k then return false end
  if k.startedAt then
    -- kicked over: kept running for a moment, then the engine is the game's
    if now - k.startedAt > KICK.HOLD_MS then S.kick = nil else KICK.engine(car, true, true) end
    return false
  end
  -- (turned off in the menu, or nothing left to kick with: the game's own start)
  if not cfg.kickstart or not (pad or KEYS.on()) then
    KICK.leave()
    return false
  end
  local walking = KICK.walk(throttle, brake)
  local held = KICK.engine(car, walking, walking)
  if held == nil then  -- (the bike is gone from under him)
    S.kick = nil
    return false
  end
  if not held then
    k.fails = k.fails + 1
    if k.fails >= 3 then KICK.give("the game didn't take the engine being turned off") end
    return S.kick ~= nil
  end
  if throttle > 0.5 then k.gasMs = k.gasMs + dt * 1000 end
  if k.gasMs > 800 and k.along > k.v0 + 4 then
    KICK.give(string.format("the engine didn't stay off (%.0f m/s on the throttle)", S.speed))
    return false
  end
  if throttle > 0.2 then
    k.showUntil = now + KICK.SHOW_MS
    if k.done == 0 and not KICK.hinted then
      k.waitMs = (k.waitMs or 0) + dt * 1000
      if k.waitMs > KICK.HINT_MS then KICK.hint() end
    end
  end
  -- whose lever it is: the keys' from a press of one, the stick's from a touch of the controller
  local y  -- (over zero: up)
  if S.keyBack or S.keyForward then
    S.keys, y = true, S.keyBack and -1 or 1
  else
    if pad and C.touched(pad) then S.keys = false end
    y = -stickY(pad)
  end
  k.y = y
  local side = y >= KICK.FAR and 1 or (y <= -KICK.FAR and -1 or 0)
  if (k.showUntil or 0) <= now then
    k.side = nil  -- (where the stick was before the display came up is nothing to it)
  elseif side ~= 0 then
    -- from the top to the bottom: how long since it was last seen at the top
    if side == -1 and k.side == 1 then
      local ms = now - k.leftAt
      if ms <= (S.keys and KICK.KEYS_MS or KICK.STROKE_MS) then
        KICK.kicked(now, car, ms)
      else
        k.word, k.wordUntil = S.keys and "FASTER" or "HARDER", now + KICK.WORD_MS
      end
    end
    k.showUntil = now + KICK.SHOW_MS
    k.side, k.leftAt = side, now
  end
  return not k.startedAt
end

-- What the display says under the lever just now: what to do; for a moment AGAIN after a kick that didn't start
-- it, or HARDER after a stroke that was too slow to be one; and STARTED as the engine fires.
function KICK.says(k, now)
  if k.startedAt then return "STARTED" end
  return (k.wordUntil or 0) > now and k.word or S.keys and KICK.keysHow() or KICK.HOW
end
function KICK.keysHow()
  KICK.keysText = KICK.keysText or "PRESS " .. cfg.keys.key_lean_forward[1] .. ", THEN " .. cfg.keys.key_lean_back[1]
  return KICK.keysText
end

-- The kick's display, where the balance dial sits. The word KICK and, right of it, the lever's way: a straight row
-- of dots from top to bottom with the lever on it, a bright dot that goes where the left stick goes (up at the top,
-- at rest in the middle, level with the word, down at the bottom). Under them, small, what KICK.says: HARDER in
-- red, and as the engine fires all of it green, the lever at the bottom. The lettering is Bahnschrift (ViceHook's
-- fonts 2 and 3), plain, as when the kickstart first came.
-- (LEVER_X, LEVER_Y: where the row's middle is from the dial's, in the dial's pixels. The word's letters stand a
-- little under the middle of their line, and the row is level with the letters.)
function KICK.draw(g, now)
  local k = S.kick
  if not k then return end
  local done = k.startedAt ~= nil
  if done and now - k.startedAt > KICK.DONE_MS then return end
  if not done and (k.showUntil or 0) <= now then return end
  C.drew = true
  local cx, cy = cfg.dial_x, cfg.dial_y
  local x, y, half = cx + g.W(KICK.LEVER_X), cy + g.H(KICK.LEVER_Y), g.H(DIAL.R)
  for i = -4, 4 do DIAL.dot(g, x, y + half * i / 4, 4, 0xFFFFFFB0) end
  DIAL.dot(g, x, y - half * (done and -1 or clamp(k.y or 0, -1, 1)), 11, done and GREEN or WHITE)
  vh.draw.text("KICK", cx - g.W(8), cy - g.H(9), g.H(18), done and GREEN or WHITE, 1, 2)
  local word = KICK.says(k, now)
  local slow = word == "HARDER" or word == "FASTER"
  vh.draw.text(word, cx, cy + g.H(DIAL.R + 20), g.H(14), done and GREEN or (slow and RED or DIM), 1, 3)
end

local function drawHopCharge(g)
  C.drew = true
  local w, h = 160, 6
  local x, y = 0.5 - g.W(w) / 2, 0.86
  vh.draw.rect(x, y, g.W(w), g.H(h), 0x0A0A0EB0)
  vh.draw.rect(x, y, g.W(w * (S.hop.charge or 0)), g.H(h), (S.hop.charge or 0) >= 1 and GREEN or WHITE)
end

-- A wheelie's result, under where its dial was: its length in white and under that, small, the longest so far (in
-- green when this one is it); or, in red, that it was lost. Drawn from the frame and not from the bike's tick: a
-- rider thrown off by a loop-out still reads it.
local function drawResult(now)
  local sh = S.shown
  if not sh then return end
  if now >= sh.untilAt then S.shown = nil return end
  if C.paused or C.faded or C.shy or not (cfg.wheelie_length and HAS.draw) then return end
  C.drew = true
  local g = geometry()
  local cx, y = DIAL.x(sh.car), cfg.dial_y + g.H(DIAL.R + 24)
  if sh.lost then return DIAL.write(sh.lost, cx, y + g.H(8), g.H(24), RED, 1) end
  if not sh.big then
    local what = sh.stoppie and "STOPPIE" or sh.car and "DRAG WHEELIE" or "WHEELIE"
    sh.big = sh.m .. " m"
    sh.small = sh.best and what .. "  NEW BEST" or what .. "  BEST " .. sh.was .. " m"
  end
  DIAL.write(sh.big, cx, y + g.H(7), g.H(26), WHITE, 1)
  DIAL.write(sh.small, cx, y + g.H(45), g.H(14), sh.best and GREEN or DIM, 1)
end

-- (Nothing over a screen faded to black or one of the game's own menus: C.shy; and the game paused, the bike's tick
-- doesn't get here.)
local function hud(now)
  if not HAS.draw or C.faded or C.shy or not (S.wh or S.hop or S.kick) then return end
  local g = geometry()
  if cfg.balance_dial and S.wh and (S.wh.b or S.wh.upB) then
    C.drew = true
    drawBalance(g, now)
  end
  if cfg.balance_dial and S.hop and (S.hop.charge or 0) > 0.05 then drawHopCharge(g) end
  if S.kick and not S.wh then KICK.draw(g, now) end
end

-- ---- the bike: setting up, and each frame -------------------------------------------------------------------------

local function setUp(car, me)
  SAVE.now()
  BUMPER.reset()
  local v = C.vehicle(car, me)
  local kind, name = KIND[v.kind], v.name
  S.name, S.kind = name, kind
  S.look, S.mayBe = nil, v.look and not v.skip
  S.skip = kind == nil or v.skip or kind == KIND.car
  -- (a car the mod is sure of can do drag wheelies, and nothing else here)
  S.dragCan, S.drag = kind == KIND.car and v.sure and not v.skip, nil
  S.wh, S.lift, S.setDown, S.hop, S.hopPush, S.loopOut = nil, nil, nil, nil, nil, nil
  S.prevO, S.w, S.vz, S.airSince = nil, {p = 0, y = 0, r = 0}, 0, nil
  S.vx, S.vy, S.steer, S.steerRest, S.drive, S.again = 0, 0, nil, nil, nil, nil
  S.pc, S.pcUsed, S.hag, S.restHag, S.quietUntil = nil, false, nil, nil, 0
  -- (pushes that went wrong in a car say nothing about a bike's, nor the other way round)
  S.noRot, S.rotStrikeAt, S.restFor = S.rotOff[kind == KIND.car] == true, nil, 0
  local hg = vh.store.get("hop", {})
  S.hopGain = type(hg) == "table" and name and type(hg[name]) == "number" and clamp(hg[name], 0.6, 1.6) or 1.0
  S.ready = true
end

-- A vehicle no list names, and that may be a motorbike (C.vehicle's "look"), is looked at again as it is ridden. The
-- game may say "bike" once the rider is seated. And a two-wheeler leans into its turns with both wheels down: leant
-- over 20 degrees both ways, a third of a second each, while it turns as hard as that lean means and always the way
-- it leans, it is a motorbike from then on (kept in store.json). A car is none of that: it has doors, and when it
-- stands at such an angle it is on a slope, where it turns any way or not at all. (Asked only for the lean, a car
-- driven over slopes was taken for a motorbike.)
local function lookAgain(car, me, now, dt)
  local l = S.look
  if not l then
    l = {at = now, left = 0, right = 0, same = 0, other = 0}
    local model = try("ENTITY::GET_ENTITY_MODEL", car)
    local seats = model and try("VEHICLE::GET_VEHICLE_MODEL_NUMBER_OF_SEATS", model)
    local doors = try("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS", car)
    l.never = (type(seats) == "number" and seats > 2) or (type(doors) == "number" and doors > 0)
    S.look = l
  end
  if l.never then return false end
  if now - l.at >= 500 then
    l.at = now
    if try("PED::IS_PED_ON_ANY_BIKE", me) == true then
      C.learn(car, S.name, false)
      return true
    end
  end
  local _, F, R = orient(car)
  if not F then return false end
  local roll, pitch = math.asin(clamp(-R.z, -1, 1)), math.asin(clamp(F.z, -1, 1))
  local hdg = math.atan(F.x, F.y)
  local turn = 0
  if l.hdg and dt > 0 then
    local d = hdg - l.hdg
    if d > math.pi then d = d - 2 * math.pi elseif d < -math.pi then d = d + 2 * math.pi end
    turn = d / dt
  end
  l.hdg = hdg
  local speed = try("ENTITY::GET_ENTITY_SPEED", car) or 0
  local down = try("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", car) == true and try("ENTITY::IS_ENTITY_IN_AIR", car) ~= true
  if down and speed > 5 and math.abs(pitch) < 20 * RAD and math.abs(roll) > 20 * RAD and math.abs(roll) < 55 * RAD then
    if speed * math.abs(turn) >= 0.4 * G * math.tan(math.abs(roll)) then
      if roll > 0 then l.right = l.right + dt else l.left = l.left + dt end
      if roll * turn > 0 then l.same = l.same + dt else l.other = l.other + dt end
    else
      l.flat = (l.flat or 0) + dt  -- at that angle and not turning for it: a slope
    end
  end
  -- two seconds on a slope, or turning now with the lean and now against it: no bike
  if (l.flat or 0) > 2 or math.min(l.same, l.other) > 0.3 then
    l.never = true
    return false
  end
  if l.left < 0.33 or l.right < 0.33 then return false end
  C.learn(car, S.name, true)
  vh.log(string.format("%s: %s leans into its turns like a motorbike: taken for one from now on (skip_models in " ..
    "config.lua if it isn't)", TAG, S.name or "this vehicle"))
  return true
end

local function debugLine(now)
  if not cfg.debug or now - S.dbgAt < 100 then return end
  S.dbgAt = now
  vh.log(string.format("%s debug: v %.1f vz %.1f pitch %.1f roll %.1f w %.2f/%.2f/%.2f air %s all %s wh %s b %s",
    TAG, S.speed, S.vz, S.pitch / RAD, S.roll / RAD, S.w.p, S.w.y, S.w.r, tostring(S.inAir), tostring(S.onAll),
    S.wh and S.wh.kind or "-", S.wh and S.wh.b and string.format("%.2f", S.wh.b) or "-"))
end

local function motion(car, now, dt)
  local pos, F, R, U = orient(car)
  if not pos then return false end
  local speed = try("ENTITY::GET_ENTITY_SPEED", car) or 0
  if speed ~= speed or speed < 0 then speed = 0 end
  S.speed = speed
  local wWas = S.w
  if S.prevO and dt > 0 then
    local o = S.prevO
    local d = turned(o.F, o.R, o.U, F, R, U)
    S.w = {p = d.p / dt, y = d.y / dt, r = d.r / dt}
    local mx, my, mz = pos.x - o.pos.x, pos.y - o.pos.y, pos.z - o.pos.z
    local near = math.min(1, dt * 25)
    S.vz = S.vz + (mz / dt - S.vz) * near
    S.vx, S.vy = S.vx + (mx / dt - S.vx) * near, S.vy + (my / dt - S.vy) * near
    -- a jump in place far beyond the bike's speed: a respawn or a teleport, nothing to measure from
    if math.sqrt(mx * mx + my * my + mz * mz) > 6 + 2 * speed * dt then
      S.w, S.vz, wWas = {p = 0, y = 0, r = 0}, 0, nil
      S.vx, S.vy = 0, 0
      S.wh = nil
    end
  else
    S.w, wWas = {p = 0, y = 0, r = 0}, nil
  end
  S.prevO = {pos = pos, F = F, R = R, U = U}
  S.pos = pos
  S.pitch = math.asin(clamp(F.z, -1, 1))
  S.roll = math.asin(clamp(-R.z, -1, 1))
  local air = try("ENTITY::IS_ENTITY_IN_AIR", car)
  local hag = try("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", car, false)
  S.hag = type(hag) == "number" and hag == hag and hag > -50 and hag < 2000 and hag or nil
  if air == nil then air = S.hag ~= nil and S.hag > (S.restHag or 0.6) + 1.0 end
  S.onAll = try("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", car) ~= false
  -- the height the game gives for the bike standing on its wheels: heights in the air are over this
  if S.hag and S.onAll and not air and math.abs(S.pitch) < 5 * RAD and math.abs(S.vz) < 0.5 then
    S.restHag = S.restHag and S.restHag + (S.hag - S.restHag) * 0.1 or S.hag
  end
  if air and not S.inAir then S.airSince = now end
  S.inAir = air == true
  pushCheck(car, wWas, now)
  return true
end

-- The time since the last tick. The game draws frames the mod isn't run on (one in twenty in rides' recordings, one
-- in three at times), and the game's frame time is only the last frame's: so the frames since the last tick are
-- counted by the game's timer, and the tick is that many frame times long. Turning speeds are worked out over this.
local function frameDt(now)
  local step = clamp(((S.lastNow and now - S.lastNow) or 16) / 1000, 0.001, 0.1)
  S.lastNow = now
  local ft = C.frameTime()
  ft = type(ft) == "number" and ft == ft and ft > 0.002 and ft < 0.25 and ft or nil
  local gt = C.gameTime()
  local gms = type(gt) == "number" and type(S.lastGt) == "number" and gt - S.lastGt or nil
  S.lastGt = gt
  if gms and (gms <= 2 or gms >= 250) then gms = nil end
  if ft and gms then
    local frames = math.max(1, math.floor(gms / (ft * 1000) + 0.5))
    if frames <= 6 then return ft * frames end
    return step
  end
  return ft or (gms and gms / 1000) or step
end

-- ---- the drag wheelie ----------------------------------------------------------------------------------------------
-- Cars, with "Drag wheelies" on (cfg.drag). A launch from a standstill brings the front up, and from there it is the
-- bikes' balance wheelie: the same needle, green spot, throttle, brake and stick, at a car's angles. The launch is the
-- brake (or the clutch) and the throttle held standing, then the brake let go: the way launch control is worked
-- (gears.lua), looked at here by itself, so it is the same with the game's automatic.
-- One launch, one wheelie: once the front is down the car is the game's until the next launch. Not in a rally stage.
-- S.drag: since (the pedals held since), armed, goAt (launched), up (the front came up), afterAt (it is down again).
-- C.drag tells gears.lua's wheelie camera: "run" from the launch on, "after" for a moment as the view goes back.
-- C.dragSet: standing on both pedals before it.
-- Waiting, a frame costs the pedals and no more: the car itself is only looked at with both of them held.
local DRAG = {GAS = 0.8, BRAKE = 0.5, LET = 0.2, ARM_MS = 400, STILL = 2,  -- (as launch control has them)
  CREEP = 5, FROM = 1.5, RATE = 50 * RAD, WEIGHT = 3.5, GIVE_MS = 3000, AFTER_MS = 1300}

-- standing on both pedals, and then letting go: true as the car is launched
function DRAG.launched(now, car, throttle, brake)
  local d = S.drag
  local held = brake > DRAG.BRAKE or C.clutchIn == true
  if d and d.armed and throttle >= 0.5 then
    if brake < DRAG.LET and not C.clutchIn then return true end
    -- (a strong car creeps on the full brake, and is off before a trigger let go slowly is all the way out: rolling
    -- with the brake on its way out it is launched too)
    local v = try("ENTITY::GET_ENTITY_SPEED", car) or 0
    if v > DRAG.STILL and brake < DRAG.BRAKE and not C.clutchIn then return true end
    if v > DRAG.CREEP then S.drag = nil end
    return false
  end
  if throttle <= DRAG.GAS or not held or (try("ENTITY::GET_ENTITY_SPEED", car) or 0) > DRAG.STILL then
    S.drag = nil
    return false
  end
  if not d then
    S.drag = {since = now}
    BUMPER.again()
  elseif now - d.since >= DRAG.ARM_MS then
    d.armed = true
  end
  return false
end

function DRAG.say(text, ...)
  if (DRAG.said or 0) >= 40 then return end
  DRAG.said = (DRAG.said or 0) + 1
  vh.log(TAG .. ": drag: " .. string.format(text, ...))
end

-- the front on its way up after the launch, until it is a wheelie
function DRAG.lift(now, dt, car, throttle, brake)
  local d = S.drag
  d.top = math.max(d.top or 0, S.pitch)
  local late = now - d.goAt > DRAG.GIVE_MS
  if throttle < 0.3 or brake > DRAG.BRAKE or late then
    d.afterAt = now
    DRAG.say("%s: the front didn't come up (%s; highest %.1f degrees, %.0f km/h, pushes %s)", S.name or "this car",
      late and "3 s gone" or "the throttle let go", d.top / RAD, S.speed * 3.6, S.noRot and "off" or "on")
    return
  end
  if S.inAir or S.speed < DRAG.FROM then return end
  if S.pitch > least() and not S.onAll then
    d.up = true
    DRAG.say("%s: launched, the front up after %.1f s at %.0f km/h", S.name or "this car", (now - d.goAt) / 1000,
      S.speed * 3.6)
    wheelieStart("wheelie", now)
    return
  end
  local mid = balancePoint()
  -- (about what a car's own weight takes to hold: a launch is over before that share has built up from nothing)
  S.pc = S.pc or {i = DRAG.WEIGHT, target = S.pitch}
  pitchRamp(car, mid + liftNeedle() * meterSpan(mid), DRAG.RATE, dt)
end

function DRAG.tick(now, car)
  if not (cfg.drag and S.dragCan) or C.locked then
    if S.drag then S.drag, S.wh, S.setDown, S.loopOut, S.pc = nil, nil, nil, nil, nil end
    return
  end
  local pad = C.pad()
  local throttle, brake = pedals(pad)
  if not (S.drag and S.drag.goAt) then
    if not DRAG.launched(now, car, throttle, brake) then
      C.dragSet = S.drag ~= nil
      if S.unsaved and S.drag then SAVE.now() end  -- (standing on both pedals: a write isn't felt)
      if S.drag and cfg.drag_bumper then BUMPER.measure(car, axes(car), S.name) end
      return
    end
    S.drag = {goAt = now}
    S.wh, S.setDown, S.loopOut, S.pc, S.pushed, S.steer, S.steerRest = nil, nil, nil, nil, nil, nil, nil
    S.prevO, S.vx, S.vy, S.vz, S.inAir, S.airSince = nil, 0, 0, 0, false, nil
    S.comingDown, S.quietUntil, S.restFor, S.guide, S.lastNow, S.lastGt = nil, 0, 0, false, nil, nil
  end
  local d = S.drag
  if d.afterAt then
    BUMPER.finish()
    if now - d.afterAt >= DRAG.AFTER_MS then S.drag = nil else C.drag = "after" end
    return
  end
  local dt = frameDt(now)
  if not motion(car, now, dt) then return end
  C.drag = "run"
  BUMPER.look(now, dt, car, S.prevO, S.pitch, S.w.p)
  local knock = BUMPER.knocked()
  if knock and SET.rumble() > 0 then  -- (the one Rumble slider, under Options)
    try("PAD::SET_CONTROL_SHAKE", 0, 120, math.floor(180 * SET.rumble() * clamp(knock, 0.3, 1)))
  end
  KEYS.tick(now, dt, pad, throttle, brake)
  S.pcUsed = false
  -- (up, the wheelie has it in the same frame: a frame without a push would forget what holds the front)
  if not d.up then DRAG.lift(now, dt, car, throttle, brake) end
  if d.up and not afterWheelie(now, dt, car) then
    if S.wh then wheelieTick(now, dt, car, pad, throttle, brake)
    elseif not S.setDown then d.afterAt = now end
  end
  STEER.tick(now, dt, car, pad)
  C.wheelie = S.wh ~= nil
  if not S.pcUsed then S.pc = nil end
  hud(now)
  debugLine(now)
  recTick(now, dt, pad, throttle, brake)
end

local function leave(now)
  -- (first of all: with no bike no engine is held off here)
  KICK.leave()
  S.ready = false
  C.wheelie, C.hide.bikes = false, nil
  C.drag, S.drag = nil, nil
  S.wh, S.lift, S.setDown, S.hop, S.hopPush, S.loopOut = nil, nil, nil, nil, nil, nil
  S.pc, S.pushed = nil, nil
  SAVE.now()
  recWrite(now)
end

local function tick(now)
  if C.paused then return end
  if not cfg.mod_on or C.rival then
    if S.ready then leave(now) end
    S.shown = nil
    S.onFoot = false  -- (what he gets on meanwhile isn't seen: no kickstart on it)
    return
  end
  if C.faded then S.shown = nil end  -- (a wheelie's result from before the fade doesn't come back after it)
  local me, car, driving = C.seat()
  S.me = me
  if car ~= S.car then
    leave(now)
    S.car = car
    S.fresh = car ~= nil and S.onFoot == true  -- (seen getting on it: the kickstart's bike)
    S.onFoot = false
  end
  if not car then
    S.onFoot = true
    return
  end
  if not driving then
    if S.ready then leave(now) end
    return
  end
  if not S.ready then setUp(car, me) end
  if S.dragCan then S.fresh = false return DRAG.tick(now, car) end
  local dt = frameDt(now)  -- (only for a vehicle he drives: nothing else asks)
  if S.skip then
    S.fresh = false
    if S.mayBe and lookAgain(car, me, now, dt) then S.ready = false end
    return
  end
  if not motion(car, now, dt) then return end
  if S.unsaved and S.speed < 0.5 and not S.inAir then SAVE.now() end

  local pad = C.pad()
  local throttle, brake = pedals(pad)
  -- The wheelie the mod carries is balanced with the stick or the lean keys: with no controller and no such keys the
  -- wheelie is the game's own with the dial as its guide. (A controller not read for a moment is still there.)
  local gone = KEYS.tick(now, dt, pad, throttle, brake)
  KEYS.hint(now, gone)
  -- The kickstart: until the engine is kicked into life there are no wheelies and no hops, and no button of the
  -- hop's is kept from the game: only the kick's display.
  if S.fresh then
    S.fresh = false
    KICK.arm(car, now, pad)
  end
  if KICK.tick(now, dt, car, pad, throttle, brake) then
    S.wh, S.lift, S.hop = nil, nil, nil
    hud(now)
    return
  end
  local guide = gone and not S.keys
  S.auto = cfg.wheelie_auto and not guide
  if guide ~= S.guide then
    -- the wheelie changes hands: one that is up counts as far as it got, and nothing of the old kind is left to do
    if S.wh then wheelieEnd(now, "handed over") end
    S.lift, S.setDown, S.loopOut = nil, nil, nil
    S.guide = guide
  end
  local hopBtn = hopButton()
  -- R3, if config.lua puts the hop there, is the game's look-back camera too. The plugin keeps the button from
  -- the game; the game is also asked not to look back while the hop is on (it doesn't always listen: that is what
  -- the plugin is for).
  if cfg.hop and hopBtn == "rs" then
    try("PAD::DISABLE_CONTROL_ACTION", 0, WH.LOOK_BEHIND, true)
  end
  local hopDown = cfg.hop and ((hopBtn ~= "" and pad and pad[hopBtn] == true) or S.keyHop) or false
  local hopWas = S.hopWas or false
  S.hopWas = hopDown

  C.hide.bikes = hideMask()

  S.pcUsed = false
  hopTick(now, car, hopDown, hopWas, FLICK.tick(now, pad, brake))
  -- (in the air the bike is the game's: only a wheelie that is on is looked at, for how long it has been off the
  -- ground)
  if not afterWheelie(now, dt, car) and (not S.inAir or S.wh) then
    if cfg.wheelies then wheelieTick(now, dt, car, pad, throttle, brake) else S.wh, S.lift = nil, nil end
  end
  STEER.tick(now, dt, car, pad)
  DRIVE.tick(dt, car, throttle, brake)
  C.wheelie = S.wh ~= nil
  if not S.pcUsed then S.pc = nil end

  hud(now)
  debugLine(now)
  recTick(now, dt, pad, throttle, brake)
end

-- ---- keys, events, the frame ---------------------------------------------------------------------------------------

function M.frame(now)
  S.keyHop = S.ready and not C.menuOpen and KEYS.down("key_hop")
  C.wheelie, C.drag, C.dragSet = false, nil, nil
  if C.shy and S.unsaved then SAVE.now() end  -- (the pause menu coming: the way out of the game is through it)
  tick(now)
  drawResult(now)
end

-- Everything back to the game (the mod reloaded, or stopped after an error): an engine held off for its kick runs.
function M.stop()
  pcall(KICK.leave)
  pcall(SAVE.now)
  C.wheelie, C.drag, C.dragSet, C.hide.bikes = false, nil, nil, nil
end
M.unload = M.stop
function M.reset() S.ready = false end  -- (every setting back to config.lua's)

local function ridesOn() return cfg.wheelies or cfg.kickstart or cfg.drag end
keys.on("key_lean_back", "lean back", nil, ridesOn)
keys.on("key_lean_forward", "lean forward", nil, ridesOn)
keys.on("key_hop", "hop", nil, function() return cfg.hop end)

-- The setting that is the wheelie's angle on this bike (a motorbike's with none, and in a car: that has its own page)
function M.angleKey() return (S.kind and S.kind ~= KIND.car and S.kind or KIND.motorbike).bpKey end

M.S, M.hopButton, M.keysSay = S, hopButton, KEYS.says

-- What it is doing, for the menu, other mods and the offline tests: a copy, so nothing can change it from outside.
function M.state()
  local sh = S.shown
  return {
    kind = S.kind and (cfg.drag or S.kind ~= KIND.car) and S.kind.name or nil,
    wheelie = S.wh and S.wh.kind, needle = S.wh and S.wh.b, distance = S.wh and S.wh.dist,
    spot = S.wh and S.wh.c, hold = S.wh and S.wh.hold, weight = S.wh and S.wh.weight,
    dial = S.wh and (S.wh.b or S.wh.upB), ideal = S.wh and S.wh.mid, target = S.pc and S.pc.target,
    keys = S.keys == true, lean = S.keyLean, steering = S.steer and S.steer.want,
    guide = S.guide == true, auto = S.auto == true, level = cfg.wheelie_difficulty, assist = cfg.balance_assist,
    difficulty = cfg.balance_difficulty,
    hop = S.hop and S.hop.charge, hopGain = S.hopGain, groundGain = GROUND_GAIN,
    shown = sh and {metres = sh.m, lost = sh.lost, best = sh.best == true},
    best = WH.bests(),
    bumper = BUMPER.stop, bumperGap = BUMPER.gap, scraping = BUMPER.touching,
    drag = C.drag or S.drag and S.drag.armed and "armed" or nil,
    kick = S.kick and {need = S.kick.need, done = S.kick.done, started = S.kick.startedAt ~= nil,
      shown = (S.kick.showUntil or 0) > vh.ticks(), word = KICK.says(S.kick, vh.ticks()), lever = S.kick.y},
  }
end

return M
