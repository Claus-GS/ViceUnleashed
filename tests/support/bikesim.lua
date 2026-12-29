-- The stand-in world for ViceUnleashed's offline tests (tests/*.lua load it with dofile).
--
-- A small rigid-body bike stands in for the game's. It knows its place, its velocity and its three axes in the world
-- (x right, y ahead, z up), and its turning speed about each of its own axes. On the ground it rolls along its nose
-- and can pitch up about its back wheel (a wheelie) or its front (a stoppie), where gravity pulls it back down until
-- its middle is over the wheel (NATURAL_BP); in the air it flies and turns freely. It lands by its lean: within 60
-- degrees of upright it rides on, otherwise the rider comes off (the player is out of the vehicle).
--
-- The pushes are taken as the mod means them: an impulse (kind 1) scaled by mass is a change of velocity, at the
-- middle (APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS) or, off the middle (APPLY_FORCE_TO_ENTITY), a turn: the turning
-- impulse (where x push) over the bike's inertia about each axis. opts.turnGain / opts.hopGain make each stronger or
-- weaker, a game that reads the numbers another way (opts.yawGain: only those across the bike). A stand-in for ViceUnleashed.asi answers the mod's hello and
-- notes which buttons it is asked to keep from the game (w.st.hide).

dofile("tests/support/notes.lua")

local H = {}

local function readFile(p)
  local f = io.open(p, "rb")
  if not f then return nil end
  local t = f:read("a")
  f:close()
  return t
end
-- H.CONFIG, what a sim gets unless told, is config.lua as it comes (the balance wheelie the mod carries); H.GUIDE
-- is the same with the game's own wheelie and the dial as a guide
H.CONFIG = assert(readFile("mod/config.lua"), "run the tests from the repository's root")
H.DT = 1 / 60
local RAD = math.pi / 180
local G = 9.81
local KEY = 0xB1

function H.joaat(s)
  local h = 0
  for c in s:lower():gmatch(".") do
    h = (h + c:byte()) & 0xFFFFFFFF
    h = (h + (h << 10)) & 0xFFFFFFFF
    h = h ~ (h >> 6)
  end
  h = (h + (h << 3)) & 0xFFFFFFFF
  h = h ~ (h >> 11)
  return (h + (h << 15)) & 0xFFFFFFFF
end

-- A config.lua with some lines changed: H.with({loop_out = false, units = '"mph"'})
function H.with(changes, base)
  local text = base or H.CONFIG
  for k, v in pairs(changes) do
    local n
    text, n = text:gsub("(\n%s*" .. k .. " = )[^,\n]+", "%1" .. tostring(v))
    if n == 0 and (k == "balance_assist" or k == "balance_difficulty") then
      -- the two under wheelie_difficulty have no line of their own: written in
      text, n = text:gsub("(\n%s*)(wheelie_difficulty = )", "%1" .. k .. " = " .. tostring(v) .. ",%1%2")
    end
    assert(n == 1, "config.lua has no line for " .. k)
  end
  return text
end

local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return {x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x} end
local function scale(a, k) return {x = a.x * k, y = a.y * k, z = a.z * k} end
local function add(a, b) return {x = a.x + b.x, y = a.y + b.y, z = a.z + b.z} end
local function norm(a) local l = math.sqrt(dot(a, a)) return scale(a, 1 / l) end
local function turn(a, b, ang)  -- a turned towards b by ang (both unit and square to each other)
  return add(scale(a, math.cos(ang)), scale(b, math.sin(ang))), add(scale(b, math.cos(ang)), scale(a, -math.sin(ang)))
end

local KINDS = {
  motorbike = {name = "akuma", bike = true, ride = 0.6, inertia = {p = 0.35, y = 0.35, r = 0.12}, natural = 52},
  bicycle = {name = "bmx", bike = true, ride = 0.5, inertia = {p = 0.25, y = 0.25, r = 0.08}, natural = 48},
  quad = {name = "blazer4", bike = false, ride = 0.7, inertia = {p = 0.5, y = 0.6, r = 0.35}, natural = 40},
  -- a car, for its drag wheelie: heavy at its ends, turning about its back axle 1.3 m behind its middle
  car = {name = "banshee", bike = false, ride = 0.45, inertia = {p = 3.04, y = 1.9, r = 0.35}, natural = 68,
    fall = 2.4, doors = 2},
}

-- The tests named test_bike_* look at the bikes' half by itself, with the gears left to the game (manual_bikes =
-- false): what is on the screen and which buttons are kept is then all its own. GEARED (tests/test_bike_geared.lua
-- sets it) runs the same rides with the gears on; tests/test_both.lua is about the two together.
H.BOTH = H.CONFIG
H.CONFIG = H.with({pad_menu = '"rb+right"'})  -- (what the ported tests press; it comes with R1 + D-pad down)
if not GEARED then H.CONFIG = H.with({manual_bikes = false}) end
-- the game's own wheelie with the dial as a guide: no controller (H.guided) and no lean keys
H.GUIDE = H.with({key_lean_back = '""'})
function H.guided(opts)
  opts = opts or {}
  opts.config = opts.config or H.GUIDE
  local w = H.sim(opts)
  w.st.noPad = true
  w.step(90)
  return w
end
-- For the tests of a hop on a button (none as the mod comes): from here on every sim's hop is on R3 as well.
function H.onR3()
  H.CONFIG = H.with({pad_hop = '"rs"', pad_hop_bicycle = '"rs"'})
  H.GUIDE = H.with({key_lean_back = '""'})
end

function H.sim(opts)
  opts = opts or {}
  fake.frame_ms = 16
  fake.files["config.lua"] = opts.config or H.CONFIG
  if opts.store then fake.files["store.json"] = opts.store end
  local kind = KINDS[opts.kind or "motorbike"]
  fake.models[KEY] = {name = opts.name or kind.name, kind = "vehicle"}
  local bike = fake.vehicle(KEY, {x = 0, y = 0, z = kind.ride}, 0)
  local hdg = (opts.heading or 217) * RAD  -- the way it faces, degrees from north (south-west unless told)
  local st = {
    kind = kind, v = {x = 0, y = 0, z = 0}, F = {x = math.sin(hdg), y = math.cos(hdg), z = 0},
    R = {x = math.cos(hdg), y = -math.sin(hdg), z = 0},
    U = {x = 0, y = 0, z = 1}, w = {p = 0, y = 0, r = 0}, air = false, pitch = 0, hide = 0,
    states = 0, plugin = opts.plugin ~= false, driver = true, crashed = false, accel = opts.accel or 7, vmax = 75,
    turnPushes = 0, airPushes = 0, hops = 0, hopped = 0, landings = 0, natural = kind.natural * RAD,
    yawPushes = 0, sidePushes = 0, mostSide = 0, alongPath = 0, gameLift = opts.gameLift or 0, gt = 0, blip = 0, mostPush = 0, airFrames = 0, others = {},
  }
  local N = fake.natives
  N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, seat)
    if v == bike and seat == -1 and st.driver and fake.player_vehicle == bike then return fake.player end
  end
  N["PED::IS_PED_SITTING_IN_ANY_VEHICLE"] = function() return fake.player_vehicle ~= nil end
  -- (opts.gameSaysBike = false: the game's own word is "no", as it was for a Manchez)
  N["PED::IS_PED_ON_ANY_BIKE"] = function()
    return opts.gameSaysBike ~= false and kind.bike and fake.player_vehicle == bike
  end
  N["VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS"] = function() return opts.doors or kind.doors or 0 end
  N["ENTITY::GET_ENTITY_COORDS"] = function(e) return {x = e.pos.x, y = e.pos.y, z = e.pos.z} end
  N["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function(e, o)
    local p = e.pos
    return add(p, add(scale(st.R, o.x), add(scale(st.F, o.y), scale(st.U, o.z))))
  end
  N["ENTITY::GET_ENTITY_SPEED"] = function() return math.sqrt(dot(st.v, st.v)) end
  if opts.kind == "car" then
    N["ENTITY::GET_ENTITY_FORWARD_VECTOR"] = function() return {x = st.F.x, y = st.F.y, z = st.F.z} end
    N["CAM::IS_GAMEPLAY_CAM_RENDERING"] = function() return true end
  end
  -- st.blip: frames for which the game says "in the air" though the bike stands on a wheel (a bump)
  N["ENTITY::IS_ENTITY_IN_AIR"] = function() return st.air or st.blip > 0 end
  N["VEHICLE::IS_VEHICLE_ON_ALL_WHEELS"] = function() return not st.air and math.abs(st.pitch) < 0.5 * RAD end
  N["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function(e) return e.pos.z end
  N["ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING"] = function() return false end
  N["MISC::GET_FRAME_TIME"] = function() return H.DT end
  -- the game's own controls, as the keys press them for a rider with no controller
  N["PAD::IS_CONTROL_PRESSED"] = function(_, control)
    if not st.noPad then return false end
    local joaat = fake.mod_vh.joaat
    return (control == joaat("INPUT_VEH_ACCELERATE") and st.keyGas)
      or (control == joaat("INPUT_VEH_BRAKE") and st.keyBrake) or false
  end
  -- the engine: running unless turned off (opts.engineStuck: the game takes the call and does nothing).
  -- st.engineCalls counts the calls, st.engineAuto is whether the game may start it by itself
  st.engine, st.engineCalls, st.engineAuto = true, 0, true
  N["VEHICLE::SET_VEHICLE_ENGINE_ON"] = function(v, on, _, noAuto)
    if v ~= bike then return end
    st.engineCalls = st.engineCalls + 1
    st.engineAuto = not noAuto
    if not opts.engineStuck then st.engine = on end
  end
  -- what the mod has no business with: the rider's seat, the game's speed (st.others counts each call)
  for _, name in ipairs({"PED::SET_PED_CAN_BE_KNOCKED_OFF_VEHICLE",
      "MISC::SET_TIME_SCALE", "VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", "VEHICLE::SET_VEHICLE_FORWARD_SPEED"}) do
    N[name] = function() st.others[name] = (st.others[name] or 0) + 1 end
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] = function(e, k, v, _, rel, byMass)
    if e ~= bike or k ~= 1 or not byMass then st.badPush = true return end
    local dv = rel and add(scale(st.R, v.x), add(scale(st.F, v.y), scale(st.U, v.z))) or v
    -- (level, in the world's axes: the wheelie's steering, a push across the bike's path)
    if v.z == 0 and not rel then
      st.sidePushes = st.sidePushes + 1
      st.mostSide = math.max(st.mostSide, math.sqrt(v.x ^ 2 + v.y ^ 2))
      st.alongPath = math.max(st.alongPath, math.abs(v.x * st.v.x + v.y * st.v.y))
      -- (and the triggers', along it: DRIVE in wheelie.lua)
      local sp = math.sqrt(dot(st.v, st.v))
      local along = sp > 0.1 and (v.x * st.v.x + v.y * st.v.y) / sp or 0
      if math.abs(along) > 0.02 then
        st.pacePushes, st.mostPace = (st.pacePushes or 0) + 1, math.max(st.mostPace or 0, math.abs(along))
      end
      if not st.air then st.s = st.s + along end
      if st.course then st.course = st.course + (st.v.x * v.y - st.v.y * v.x) / math.max(dot(st.v, st.v), 1) end
      return
    end
    -- (a push down is the kickstart's dip: the ground takes it)
    if v.z < 0 then st.dips = (st.dips or 0) + 1 return end
    dv = scale(dv, opts.hopGain or 1)
    st.v = add(st.v, dv)
    -- (the gears' engine braking is a push along the bike, and no hop)
    if v.z > 0 then st.hops, st.hopped = st.hops + 1, st.hopped + v.z end
    if st.v.z > 0.5 then st.air = true end
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY"] = function(e, k, v, at, _, rel, relAt, byMass)
    if e ~= bike or k ~= 1 or not rel or not relAt or not byMass then st.badPush = true return end
    if v.x ~= 0 then
      -- the wheelie's steering, a push across the bike: only by itself, and only with the front up
      st.yawPushes = st.yawPushes + 1
      if v.z ~= 0 or st.air or st.pitch <= 0 then st.badPush = true end
    end
    st.turnPushes = st.turnPushes + 1
    if st.air then st.airPushes = st.airPushes + 1 end
    st.mostPush = math.max(st.mostPush, math.abs(v.x), math.abs(v.z))
    if math.abs(v.y) > 1e-9 then st.badPush = true end  -- never one along the bike
    -- where the push is made is along the world's axes, as the game takes it (rides' recordings); the push itself
    -- is in the bike's
    local atBody = opts.bodyOffsets and at or {x = dot(at, st.R), y = dot(at, st.F), z = dot(at, st.U)}
    local t = cross(atBody, v)  -- the turning impulse about the bike's right (x), forward (y) and up (z) axes
    local gain = (opts.turnGain or 1) * (opts.flip and -1 or 1)  -- opts.flip: a game that turns it the other way
    -- on the ground the bike turns about the wheel that stands, 0.6 m from its middle: more to turn
    local ip = st.air and kind.inertia.p or kind.inertia.p + 0.36
    st.w.p = st.w.p + t.x / ip * gain
    st.w.r = st.w.r + t.y / kind.inertia.r * gain
    st.w.y = st.w.y + t.z / kind.inertia.y * gain * (opts.yawGain or 1)
  end

  fake.load(opts.dir or "mod")
  fake.enter(bike)
  if st.plugin then
    fake.event("viceunleashed:plugin", opts.pluginJson or '{"version":2,"build":"0.1.0","hooked":true}')
  end

  local seen = 0
  local function plugin()
    for i = seen + 1, #fake.emitted do
      local e = fake.emitted[i]
      if e.name == "viceunleashed:state" and st.plugin then
        st.hide = tonumber(e.json:match('"hide":(%d+)')) or 0
        st.states = st.states + 1
      end
    end
    seen = #fake.emitted
  end

  local function heading() return math.atan(st.F.y, st.F.x) end
  st.s = 0  -- on the ground: the speed along the way the bike points
  local function speedAlong()
    if st.air then
      local fl = math.sqrt(st.F.x ^ 2 + st.F.y ^ 2)
      return fl > 0.1 and (st.v.x * st.F.x + st.v.y * st.F.y) / fl or 0
    end
    return st.s
  end

  -- the bike's axes from its heading and pitch, level across (on the ground)
  local function groundAxes(h, p)
    local fwd = {x = math.cos(h), y = math.sin(h), z = 0}
    st.R = {x = math.sin(h), y = -math.cos(h), z = 0}
    -- st.lean: the bike leant over to its right by so much (radians), as a rider leans it into a turn
    if (st.lean or 0) ~= 0 then st.R = add(scale(st.R, math.cos(st.lean)), {x = 0, y = 0, z = -math.sin(st.lean)}) end
    st.F = add(scale(fwd, math.cos(p)), {x = 0, y = 0, z = math.sin(p)})
    st.U = cross(st.R, st.F)
  end

  local function land()
    st.air = false
    st.landings = st.landings + 1
    local tilt = math.acos(math.max(-1, math.min(1, st.U.z)))
    local hv = math.sqrt(st.v.x ^ 2 + st.v.y ^ 2)
    local yawErr = 0
    if hv > 2 then
      local d = math.atan(st.v.y, st.v.x) - heading()
      yawErr = math.abs((d + math.pi) % (2 * math.pi) - math.pi)
    end
    st.lastTilt, st.lastYawErr = tilt, yawErr
    local back = yawErr > 110 * RAD  -- wheels first and backwards: it rolls on backwards
    if tilt > 60 * RAD or (yawErr > 70 * RAD and not back) then
      st.crashed, st.driver = true, false
      fake.enter(nil)
      st.v = {x = 0, y = 0, z = 0}
      return
    end
    local h = math.atan(st.F.y, st.F.x)
    st.pitch = 0
    groundAxes(h, 0)
    local s = hv * math.cos(yawErr)
    st.v, st.s = {x = st.F.x * s, y = st.F.y * s, z = 0}, s
    st.w = {p = 0, y = 0, r = 0}
  end

  local w = {bike = bike, st = st}
  -- One frame: the pad as given (throttle, brake: 0 to 1; stick: lx, ly, ly > 0 is pulled back), the physics, then
  -- the mod.
  function w.step(n, throttle, brake, lx, ly)
    for _ = 1, n or 1 do
      local pad = fake.pad_state or {}
      pad.rt, pad.lt = throttle or 0, brake or 0
      if lx then pad.lx = lx end
      if ly then pad.ly = -ly end  -- (the game's pad: pulled back is under zero, as a ride's recording showed)
      fake.pad_state = pad
      local dt = H.DT
      local t, b = throttle or 0, brake or 0
      st.gt = st.gt + dt * 1000
      fake.game_time = math.floor(st.gt)
      if st.blip > 0 then st.blip = st.blip - 1 end
      if st.air then st.airFrames = st.airFrames + 1 end
      if st.driver then
        if st.air then
          st.v.z = st.v.z - G * dt
          local d = math.sqrt(st.w.p ^ 2 + st.w.y ^ 2 + st.w.r ^ 2) * dt
          if d > 0 then
            st.F, st.U = turn(st.F, st.U, st.w.p * dt)
            st.F, st.R = turn(st.F, st.R, -st.w.y * dt)
            st.R, st.U = turn(st.R, st.U, -st.w.r * dt)
            st.F = norm(st.F)
            st.R = norm(cross(st.F, st.U))
            st.U = cross(st.R, st.F)
          end
          bike.pos = add(bike.pos, scale(st.v, dt))
          if bike.pos.z <= kind.ride and st.v.z <= 0 then bike.pos.z = kind.ride land() end
        else
          -- rolling along the nose
          local s = st.s
          local drive = st.engine and t or 0  -- (the engine off: the throttle does nothing)
          -- (opts.steep: with the nose up the engine has little left, as in rides' recordings: the share of it from 15
          -- m/s on, over 45 degrees. opts.brakeUp: m/s2 of the full brake with the front up)
          local pull, stop = st.accel, 9
          if opts.steep and st.pitch > 45 * RAD and s > 8 then
            pull = pull * (1 + (opts.steep - 1) * math.min(1, (s - 8) / 7))
          end
          if opts.brakeUp and st.pitch > 5 * RAD then stop = opts.brakeUp end
          local a = drive * pull * math.max(0, 1 - (math.max(s, 0) / st.vmax) ^ 2) - b * stop * (s > 0 and 1 or 0)
          a = a - math.min(0.25 + 0.003 * s * s, math.abs(s) / dt) * (s >= 0 and 1 or -1)
          s = s + a * dt
          if b > 0 and s < 0 then s = 0 end
          -- st.reverse: the game's own reverse, the rider's feet: the brake at a standstill, the engine on. Off, the
          -- brake holds the wheels
          if st.reverse and st.engine and b > 0.1 and s <= 0.05 then s = math.max(st.s - 3 * dt, -2) end
          local h = heading() - (pad.lx or 0) * math.min(1, math.abs(s) / 8) * 0.9 * dt
          -- opts.oneWheel: with the front up the bike steers as rides' recordings have it. Its nose turns a little
          -- with the stick (a quad's not at all), and the way it goes comes round to the nose only slowly
          local course, wy = h, 0
          if opts.oneWheel and st.pitch > 5 * RAD then
            course = st.course or heading()
            local own = kind.name == "blazer4" and 0 or -(pad.lx or 0) * math.min(0.3, 5 / math.max(s, 1))
            wy = st.w.y + (own - st.w.y) * math.min(1, dt / 0.3)
            h = heading() + wy / math.cos(st.pitch) * dt
            local slip = (h - course + math.pi) % (2 * math.pi) - math.pi
            course = course + math.max(-3, math.min(3, 19 * slip)) / math.max(s, 3) * dt
            st.course, st.slip = course, slip
          else
            st.course = nil
          end
          -- leant over, a two-wheeler turns that way, as hard as the lean means (st.slope: it only stands on a slope)
          if (st.lean or 0) ~= 0 and not st.slope then h = h - G * math.tan(st.lean) / math.max(s, 3) * dt end
          -- the pitch: gravity brings it back down until the middle is over the wheel (then on over), the brake
          -- throws a stoppie forward, the game's own lift with the throttle and the stick
          local pitch = st.pitch
          local wp = st.w.p
          if pitch > 0 or wp > 0 then
            local alpha = -G / (kind.fall or 1.1) * math.sin(st.natural - pitch) + st.gameLift * t * (-(pad.ly or 0) + 0.3)
            if b > 0 then alpha = alpha - 9 * b * 0.6 end
            wp = wp + alpha * dt
          elseif pitch < 0 or wp < 0 then
            local alpha = G / 1.1 * math.sin(st.natural - math.abs(pitch)) - 9 * b * 0.8 * (s > 1 and 1 or 0)
            wp = wp + alpha * dt
          end
          pitch = pitch + wp * dt
          if (pitch < 0 and st.pitch > 0) or (pitch > 0 and st.pitch < 0) then
            pitch, wp = 0, 0  -- the other wheel comes down
          end
          if math.abs(pitch) > 100 * RAD then  -- looped out: off the back (or the front)
            st.crashed, st.driver, st.looped = true, false, true
            fake.enter(nil)
          end
          st.pitch, st.w = pitch, {p = wp, y = wy, r = 0}
          groundAxes(h, pitch)
          st.s = s
          if not st.course then course = h end
          st.v = {x = math.cos(course) * s, y = math.sin(course) * s, z = st.v.z}
          if st.v.z > 0.5 then
            st.air = true
          else
            st.v.z = 0
            bike.pos.z = kind.ride + 0.7 * math.sin(math.abs(pitch))
          end
          bike.pos = add(bike.pos, scale({x = st.v.x, y = st.v.y, z = st.air and st.v.z or 0}, dt))
        end
      end
      -- (st.noPad, no controller: the mod sees none, and the keys ride the bike)
      st.keyGas, st.keyBrake = t > 0.5, b > 0.5
      if st.noPad then fake.pad_state = nil end
      fake.frame(1)
      if st.noPad then fake.pad_state = pad end
      plugin()
    end
  end
  -- A ramp's lip: the bike leaves the ground going up at VZ.
  function w.launch(vz)
    st.v.z, st.air = vz, true
  end
  function w.press(button, frames, throttle)
    fake.pad_state = fake.pad_state or {}
    fake.pad_state[button] = true
    w.step(frames or 2, throttle)
    fake.pad_state[button] = false
    w.step(1, throttle)
  end
  function w.hold(button, on)
    fake.pad_state = fake.pad_state or {}
    fake.pad_state[button] = on
  end
  -- speed up to V m/s
  function w.rollTo(v, throttle)
    local guard = 0
    while speedAlong() < v and guard < 60 * 40 do w.step(1, throttle or 1) guard = guard + 1 end
  end
  function w.speed() return speedAlong() end
  function w.pitch() return st.pitch / RAD end
  function w.text(pred)
    for _, d in ipairs(fake.draws) do
      if (d.kind == "text" or d.kind == "text_styled") and pred(d) then return d end
    end
  end
  function w.has(s)
    return w.text(function(d) return type(d.text) == "string" and d.text:find(s, 1, true) end) ~= nil
  end
  dofile("tests/support/menu.lua")(w)
  function w.logged(pattern)
    for _, l in ipairs(fake.logs) do if tostring(l):find(pattern, 1, true) then return true end end
    return false
  end
  function w.store() return fake.files["store.json"] or "" end
  return w
end

return H
