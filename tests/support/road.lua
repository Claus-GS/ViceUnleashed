-- A road with traffic round the stand-in car (carsim.lua), for cut up: the car drives up along y from 0, 0, a car's
-- place is {x, y}, v its speed (less than 0: it comes the other way). The rays meet the cars' real outlines.
local H = dofile("tests/support/carsim.lua")
local R = {}
local HALF_W, HALF_L = 0.95, 2.4

function R.drive(cars, opts)
  opts = opts or {}
  fake.reset()
  local w = H.sim({config = H.with(opts.config or {cutup = true, gear_panel = false, drift_score = false}),
    name = opts.name, bike = opts.bike, store = opts.store})
  local N, st = fake.natives, w.st
  fake.models[0xB2] = {name = "blista", kind = "vehicle"}
  fake.models[0xB3] = {name = "police", kind = "vehicle"}
  w.rays, w.cars, w.nodes = 0, {}, 0
  local by = {[w.car] = {e = w.car, v = 0}}
  function w.add(c)
    local h = c.h or (c.v < 0 and math.pi or 0)
    c.e = fake.vehicle(c.model or 0xB2, {x = c.x, y = c.y, z = 0}, h)
    c.h, by[c.e] = h, c
    w.cars[#w.cars + 1] = c
    return c
  end
  for _, c in ipairs(cars or {}) do w.add(c) end
  local function wrap(name, other)
    local own = N[name]
    N[name] = function(e, ...)
      if by[e] and e ~= w.car then return other(by[e], ...) end
      if own then return own(e, ...) end
    end
  end
  wrap("ENTITY::GET_ENTITY_COORDS", function(c) return {x = c.e.pos.x, y = c.e.pos.y, z = c.e.pos.z} end)
  wrap("ENTITY::GET_ENTITY_SPEED", function(c) return math.abs(c.v) end)
  wrap("ENTITY::GET_ENTITY_FORWARD_VECTOR", function(c) return {x = -math.sin(c.h), y = math.cos(c.h), z = 0} end)
  wrap("VEHICLE::GET_PED_IN_VEHICLE_SEAT", function(c) return c.v ~= 0 and fake.player or nil end)
  wrap("VEHICLE::SET_VEHICLE_FORWARD_SPEED", function(c, v) c.v = c.h > 1.6 and -v or v end)
  wrap("ENTITY::SET_ENTITY_COORDS", function(c, p) c.e.pos.x, c.e.pos.y, c.e.pos.z, c.put = p.x, p.y, p.z, true end)
  wrap("ENTITY::SET_ENTITY_HEADING", function(c, h) c.h, c.asked = opts.degrees and math.rad(h) or h, h end)
  N["ENTITY::IS_ENTITY_A_VEHICLE"] = function(e) return by[e] ~= nil end
  N["ENTITY::IS_ENTITY_A_MISSION_ENTITY"] = function(e) return by[e] ~= nil and by[e].mission == true end
  N["ENTITY::DOES_ENTITY_EXIST"] = function(e) return not e.deleted end
  N["TASK::TASK_VEHICLE_DRIVE_WANDER"] = function(_, e) by[e].told = true end
  N["ENTITY::VI_GET_ENTITY_BOUNDING_BOX"] = function(_, a, b)
    local half = HALF_W + (w.door or 0)  -- (an open door is in the box)
    a:set_f32(0, -half) a:set_f32(4, -HALF_L) a:set_f32(8, -0.6)
    b:set_f32(0, half) b:set_f32(4, HALF_L) b:set_f32(8, 0.8)
  end
  N["PATHFIND::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING"] = function(p, out, h)  -- two carriageways, 5 m either side
    w.nodes = w.nodes + 1
    if opts.noRoad then return false end
    local other = p.x < 0
    out:set_f32(0, other and -5 or 5) out:set_f32(4, p.y) out:set_f32(8, p.z)
    local way = opts.across and 1.57 or other and math.pi or 0
    h:set_f32(0, opts.degrees and math.deg(way) or way)  -- (degrees: a game that writes its headings so)
    return true
  end
  fake.ray = function(a, b, opt)
    w.rays = w.rays + 1
    if opts.noRay then return nil, "no" end
    local best, hit = 2, nil
    for e, c in pairs(by) do
      if e ~= opt.ignore and e.pos and math.abs(e.pos.z - a.z) < 2 then
        local t0, t1 = 0, 1
        for _, s in ipairs({{a.x, b.x, e.pos.x, HALF_W}, {a.y, b.y, e.pos.y, HALF_L}}) do
          local d = s[2] - s[1]
          local n, f
          if math.abs(d) < 1e-9 then
            if math.abs(s[1] - s[3]) > s[4] then t1 = -1 end
          else
            n, f = (s[3] - s[4] - s[1]) / d, (s[3] + s[4] - s[1]) / d
            if n > f then n, f = f, n end
            t0, t1 = math.max(t0, n), math.min(t1, f)
          end
        end
        if t0 <= t1 and t0 < best then best, hit = t0, c end
      end
    end
    return hit and {pos = {x = a.x + (b.x - a.x) * best, y = a.y + (b.y - a.y) * best, z = a.z}, entity = hit.e}
  end
  fake.to_screen = function(p) if p.y > w.car.pos.y then return 0.5, 0.5 end end
  fake.enter(w.car)
  fake.frame_ms = opts.ms or 16
  H.DT = fake.frame_ms / 1000
  -- SECS seconds at SPEED m/s
  function w.ride(secs, speed, x)
    for _ = 1, math.floor(secs / H.DT + 0.5) do
      st.speed = speed
      if x then w.car.pos.x = x end
      for _, c in ipairs(w.cars) do c.e.pos.y = c.e.pos.y + c.v * H.DT end
      w.step(1, 0.4)
      if w.each then w.each() end
    end
  end
  function w.run() return fake.mod_vh.exports.cutup() end
  return w
end
R.H = H
return R
