-- A stand-in aircraft for the tests: a rigid body with its own turning weight, moved 60 times a second (opts.fps), of
-- which the scripts may miss some (opts.miss, a share). The helicopter pulls itself level and carries itself along its
-- rotor's axis, as the game's does. What its rotor does upside down is an option: opts.lift = "real" (about 2 g, a
-- Volatus' log), "cut" (nothing), "hold" (1 g) or "hard" (70 m/s2, the worst). The plane flies where its nose points.
dofile("tests/support/notes.lua")

local H = {}
local G, KEY = 9.81, 0xF1
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return {x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x} end
local function mul(a, k) return {x = a.x * k, y = a.y * k, z = a.z * k} end
local function add(a, b) return {x = a.x + b.x, y = a.y + b.y, z = a.z + b.z} end
local function norm(a) return mul(a, 1 / math.sqrt(dot(a, a))) end
local function rot(v, w, dt)  -- v turned by the world's turning speed w
  local l = math.sqrt(dot(w, w))
  if l < 1e-9 then return v end
  local k, a = mul(w, 1 / l), l * dt
  return add(add(mul(v, math.cos(a)), mul(cross(k, v), math.sin(a))), mul(k, dot(k, v) * (1 - math.cos(a))))
end

function H.start(opts)
  opts = opts or {}
  local heli = opts.kind ~= "plane"
  local name = opts.name or (heli and "supervolito" or "duster")
  local fps = opts.fps or 60
  fake.frame_ms = math.floor(1000 / fps + 0.5)
  if opts.config then fake.files["config.lua"] = "return {" .. opts.config .. "}" end
  fake.models[KEY] = {name = name, kind = "vehicle"}
  local a = {car = fake.vehicle(KEY, {x = 2000, y = -1500, z = opts.high or 200}, 0),
    F = norm(opts.F or {x = 1, y = 1, z = 0}),
    U = {x = 0, y = 0, z = 1}, w = {x = 0, y = 0, z = 0}, pushes = 0, centre = 0,
    up = 0, down = 0, braked = 0, spins = 0, most = 0, bad = nil, ms = 0,
    hit = false, dead = false, cam = true, seat = true, low = 1e9, others = 0, controls = {}, gt = 0, trace = {}}
  a.R = cross(a.F, a.U)
  a.v = mul(a.F, opts.speed or (heli and 25 or 55))
  -- the real turning weight: gyration radius squared, about right, ahead, up
  local I = opts.I or (heli and {10.9, 2.4, 10} or {4, 0.92, 10})
  local seed = opts.seed or 7
  local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
  local N = fake.natives
  N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, s)
    return v == a.car and s == -1 and a.seat and fake.player or nil
  end
  N["ENTITY::GET_ENTITY_COORDS"] = function(e) return {x = e.pos.x, y = e.pos.y, z = e.pos.z} end
  N["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function(e, o)
    return add(e.pos, add(mul(a.R, o.x), add(mul(a.F, o.y), mul(a.U, o.z))))
  end
  N["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function(e) return e.pos.z end
  N["ENTITY::GET_ENTITY_SPEED"] = function() return math.sqrt(dot(a.v, a.v)) end
  N["ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING"] = function() return a.hit end
  N["ENTITY::IS_ENTITY_IN_AIR"] = function()
    if opts.noAir then return false end
    return a.car.pos.z > 2
  end
  N["ENTITY::IS_ENTITY_DEAD"] = function() return a.dead end
  N["CAM::IS_GAMEPLAY_CAM_RENDERING"] = function() return a.cam end
  N["MISC::GET_FRAME_TIME"] = function()
    return (1 + (opts.jitter or 0) * (2 * rnd() - 1)) / fps  -- (the game's own word for a frame is a little off)
  end
  N["PED::IS_PED_SITTING_IN_ANY_VEHICLE"] = function() return fake.player_vehicle ~= nil end
  N["PAD::GET_CONTROL_NORMAL"] = function(_, h) return a.controls[h] or 0 end
  local function spinBody(t)  -- t: a turning impulse over mass in the body's axes (right, ahead, up)
    local g = opts.gain or 1
    a.w = add(a.w, add(mul(a.R, g * t.x / I[1]), add(mul(a.F, g * t.y / I[2]), mul(a.U, g * t.z / I[3]))))
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY"] = function(e, k, v, at, _, rel, _, byMass)
    if e ~= a.car or k ~= 1 or not rel or not byMass then a.bad = "a push of another kind" return end
    a.pushes, a.most = a.pushes + 1, math.max(a.most, math.abs(v.x), math.abs(v.y), math.abs(v.z))
    if opts.noPush then return end
    local dv = add(mul(a.R, v.x), add(mul(a.F, v.y), mul(a.U, v.z)))
    a.v = add(a.v, dv)
    spinBody(cross({x = dot(at, a.R), y = dot(at, a.F), z = dot(at, a.U)}, v))
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] = function(e, k, v, _, rel, byMass)
    if e ~= a.car or k ~= 1 or rel or not byMass or v.x ~= v.x or v.y ~= v.y or v.z ~= v.z then
      a.bad = "a centre push"
      return
    end
    a.centre, a.up, a.v = a.centre + 1, a.up + math.max(v.z, 0), add(a.v, v)
    a.down, a.braked = a.down - math.min(v.z, 0), a.braked - (v.x * a.v.x + v.y * a.v.y) / math.max(0.1,
      math.sqrt(a.v.x * a.v.x + a.v.y * a.v.y))
  end
  N["ENTITY::SET_ENTITY_ANGULAR_VELOCITY"] = function(e, w)
    a.spins = a.spins + 1
    if e == a.car and not opts.noSpin then a.w = {x = w.x, y = w.y, z = w.z} end
  end

  local function physics(dt)
    if heli then
      local lv = opts.level or 3
      a.w = add(a.w, mul(cross(a.U, {x = 0, y = 0, z = 1}), lv * dt))
      a.w = mul(a.w, 1 - math.min(1, (opts.damp or 2.5) * dt))
      local c, l = a.U.z, 0
      if c > 0.05 then l = math.min(G / c, 70) - 0.5 * a.v.z / c
      elseif (opts.lift or "real") == "real" then l = 20
      elseif opts.lift == "hold" then l = G elseif opts.lift == "hard" then l = 70 end
      a.v = add(a.v, mul(a.U, l * dt))
      a.v = add(a.v, {x = -0.05 * a.v.x * dt, y = -0.05 * a.v.y * dt, z = -G * dt})
    else
      -- turning dies away; the speed goes where the nose points, with a rate
      -- (what a Mallard's log says: its roll dies away at 4.4 a second, and its own stick rolls it as well)
      a.w = mul(a.w, 1 - math.min(1, (opts.damp or 4.4) * dt))
      local st = fake.pad_state or {}
      a.w = add(a.w, add(mul(a.F, 3.8 * (st.lx or 0) * dt), mul(a.R, -3.8 * (st.ly or 0) * dt)))
      if a.own then a.w = add(a.w, mul(a.R, a.own * 2 * dt)) end
      local s = math.max(math.sqrt(dot(a.v, a.v)) - G * a.F.z * dt * 0.5, 10)
      a.v = mul(norm(add(mul(norm(a.v), 1), mul(a.F, 4 * dt))), s)
    end
    local wp, wr = dot(a.w, a.R), dot(a.w, a.F)
    a.trace[#a.trace + 1] = {p = wp, r = wr, dt = dt, z = a.car.pos.z, U = a.U.z, nose = a.F.z}
    a.F, a.U = rot(a.F, a.w, dt), rot(a.U, a.w, dt)
    a.F = norm(a.F)
    a.R = norm(cross(a.F, a.U))
    a.U = cross(a.R, a.F)
    a.car.pos = add(a.car.pos, mul(a.v, dt))
    a.low = math.min(a.low, a.car.pos.z)
  end
  function a.step(n)
    for _ = 1, n or 1 do
      if not a.still then physics(1 / fps) end
      a.gt = a.gt + 1000 / fps
      fake.game_time = math.floor(a.gt)
      if rnd() >= (opts.miss or 0) then
        fake.now = math.floor(a.gt) - fake.frame_ms + 100000
        fake.frame(1)
      end
    end
  end
  function a.secs(s) a.step(math.floor(s * fps + 0.5)) end
  function a.stick(x, y, b)
    fake.pad_state = {lx = x, ly = y, rx = 0, ry = 0, lt = 0, rt = 1, [b or "a"] = b ~= false or nil}
  end
  function a.let() fake.pad_state = {lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 1} end
  function a.nose() return math.deg(math.asin(math.max(-1, math.min(1, a.F.z)))) end
  -- the hardest it was thrown about: the most its turning speed changed over 0.1 s, in degrees a second for a second
  function a.jolt(from)
    local most, n = 0, math.max(1, math.floor(0.1 * fps + 0.5))
    for i = (from or 1) + n, #a.trace do
      local b, c = a.trace[i - n], a.trace[i]
      most = math.max(most, math.abs(c.p - b.p) / (n / fps), math.abs(c.r - b.r) / (n / fps))
    end
    return math.deg(most)
  end
  function a.turning() return math.deg(math.sqrt(dot(a.w, a.w))) end
  fake.game_time = 0
  a.let()
  if not opts.noLoad then fake.load("mod") end
  fake.enter(a.car)
  a.secs(0.6)
  a.low = 1e9
  if not opts.noLoad then a.S, a.cfg = fake.mod_vh.exports.stunts() end
  return a
end
return H
