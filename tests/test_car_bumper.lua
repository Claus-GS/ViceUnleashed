-- The back bumper and the road. The car of tests/support/bikesim.lua is given a tail: a flat back, its lower edge a
-- little over the road, and the road a plane. vh.raycast's answers are worked out from the two.
local H = dofile("tests/support/bikesim.lua")
local TAIL, AXLE, RIDE = 1.75, 0.7, 0.45
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

-- OPTS: edge (the bumper's lower edge over the road, metres), blind (no ray finds the
-- car), bones = false
local function sim(t, opts)
  opts = opts or {}
  t = t or {}
  t.drag, t.ignition = true, false
  opts.kind, opts.config = "car", H.with(t, H.BOTH)
  opts.pluginJson = '{"version":2,"build":"0.1.0","hooked":true,"chase":true,"rule":true,"looks":true,"glides":true}'
  local w = H.sim(opts)
  local N, st = fake.natives, w.st
  w.edge = opts.edge or 0.32
  N["ENTITY::VI_GET_ENTITY_BOUNDING_BOX"] = function(_, a, b)
    a:set_f32(0, -0.95) a:set_f32(4, -TAIL) a:set_f32(8, -0.45)
    b:set_f32(0, 0.95) b:set_f32(4, 2.3) b:set_f32(8, 0.9)
  end
  if opts.bones ~= false then
    N["ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME"] = function() return 7 end
    N["ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE"] = function(e)
      return {x = e.pos.x - st.F.x * AXLE, y = e.pos.y - st.F.y * AXLE, z = e.pos.z - st.F.z * AXLE}
    end
  end
  w.health, w.rays, w.wrote = 1000, 0, 0
  N["VEHICLE::GET_VEHICLE_BODY_HEALTH"] = function() return w.health end
  N["VEHICLE::SET_VEHICLE_BODY_HEALTH"] = function(_, h) w.health, w.wrote = h, w.wrote + 1 end
  local function body(p)
    local o = w.bike.pos
    local d = {x = p.x - o.x, y = p.y - o.y, z = p.z - o.z}
    return dot(d, st.F), dot(d, st.U)
  end
  fake.ray = function(from, to, opt)
    w.rays = w.rays + 1
    local best, hit = 2, nil
    if from.z > 0 and to.z < 0 then
      best = from.z / (from.z - to.z)
      hit = {normal = {x = 0, y = 0, z = 1}}
    end
    if opt.ignore ~= w.bike and not opts.blind then
      local y0, z0 = body(from)
      local y1, z1 = body(to)
      local s = (-TAIL - y0) / (y1 - y0)
      local z = z0 + (z1 - z0) * s
      if s >= 0 and s <= 1 and s < best and z > w.edge - RIDE and z < w.edge + 0.1 then best, hit = s, {entity = w.bike} end
    end
    if not hit then return nil end
    hit.pos = {x = from.x + (to.x - from.x) * best, y = from.y + (to.y - from.y) * best,
      z = from.z + (to.z - from.z) * best}
    return hit
  end
  -- the lowest the tail's edge is over the road
  function w.clear()
    local o, up = w.bike.pos, w.edge - RIDE
    return o.z - st.F.z * TAIL + st.U.z * up
  end
  fake.pad_state = {lx = 0, ly = 0}
  w.step(30, 0, 0)
  return w
end
local function bike() return fake.mod_vh.exports.state().bike end
local function launch(w) w.step(40, 1, 1) eq(bike().drag, "armed") end
-- EACH frame on GAS and the stick back; gives the least the tail had under it
local function go(w, frames, gas, ly, each)
  local least = 9
  for i = 1, frames do
    w.step(1, gas, 0, 0, ly)
    if bike().wheelie then least = math.min(least, w.clear()) end
    if each then each(i) end
  end
  return least
end
local function drive(w, frames)
  local least, top, held = 9, 0, 0
  for _ = 1, frames do
    local b = bike()
    w.step(1, b.needle and math.max(0, math.min(1, (b.hold or 0.5) + 2.5 * (b.spot - b.needle))) or 1, 0, 0, 0)
    if b.wheelie then held = held + 1 end
    least, top = math.min(least, w.clear()), math.max(top, w.pitch())
  end
  return least, top, held / 60
end

test("the bumper is measured while the car stands, and the log says its angle", function()
  local w = sim()
  launch(w)
  ok(w.logged("touches the road at 1"), table.concat(fake.logs, "\n"))
  ok(w.logged("points of its shape"))
  local n = w.rays
  ok(n < 40, "rays: " .. n)
  w.step(60, 1, 1)
  eq(w.rays, n, "once for a car")
end)

test("leant on as hard as it goes the nose stops where the bumper touches, whatever a push does", function()
  for _, gain in ipairs({0.5, 1, 2}) do
    for _, heading in ipairs({0, 90, 217}) do
      fake.reset()
      local w = sim({drag_angle = 20}, {turnGain = gain, heading = heading})
      launch(w)
      local touched
      local least = go(w, 300, 1, 1, function() touched = touched or bike().scraping end)
      ok(touched or gain < 1, "gain " .. gain .. ": it touches")  -- (a weak push hangs just short of it)
      ok(least > -0.05, "gain " .. gain .. ", heading " .. heading .. ": " .. least)
      ok(not w.logged("aren't holding") and not w.logged("pushes are off"), "the watches keep quiet")
    end
  end
end)

test("without it the tail goes through the road: what it is there for", function()
  local w = sim({drag_angle = 20, drag_bumper = false})
  launch(w)
  ok(go(w, 300, 1, 1) < -0.1)
  eq(w.rays, 0) eq(w.health, 1000)
end)

test("on the green the tail is clear of the road, on a low car and with the slider at its top", function()
  for _, edge in ipairs({0.22, 0.32}) do
    for _, angle in ipairs({14, 45}) do
      fake.reset()
      local w = sim({drag_angle = angle, drag_difficulty = 3}, {edge = edge})
      launch(w)
      local least, top, held = drive(w, 420)
      ok(held > 5.5, edge .. ", " .. angle .. ": held " .. held)
      ok(least > -0.03, edge .. ", " .. angle .. ": " .. least)
      ok(top > 6, "a wheelie: " .. top)
      ok(w.health > 940, "unhurt: " .. w.health)
    end
  end
end)

test("a car that sits high is as it was", function()
  local function ride(on)
    fake.reset()
    local w = sim({drag_bumper = on}, {edge = 0.9})
    launch(w)
    local _, top = drive(w, 300)
    return top, w.health
  end
  local a, health = ride(true)
  local b = ride(false)
  eq(health, 1000)
  ok(math.abs(a - b) < 1e-6, a .. " and " .. b)
end)

test("leaning on it costs body health, little by little and never the whole car; the switch spares it", function()
  local w = sim({drag_angle = 20})
  launch(w)
  go(w, 400, 1, 1)
  ok(w.health < 1000 and w.health > 850, "health: " .. w.health)
  ok(w.wrote < 30, "not every frame: " .. w.wrote)
  ok(w.logged("bumper: on the road"), "said in the log")
  fake.reset()
  w = sim({drag_angle = 20})
  w.health = 310
  launch(w)
  go(w, 400, 1, 1)
  ok(w.health >= 300, "never under 300: " .. w.health)
  fake.reset()
  w = sim({drag_angle = 20, drag_damage = false})
  launch(w)
  go(w, 400, 1, 1)
  eq(w.health, 1000)
end)

test("no ray finds the car, or it has no wheels to name: as a usual car of its length", function()
  for _, o in ipairs({{blind = true}, {bones = false}, {blind = true, bones = false}}) do
    fake.reset()
    local w = sim({drag_angle = 20}, o)
    launch(w)
    ok(w.logged("as a usual car") or w.logged("a usual car's axle"))
    ok(go(w, 300, 1, 1) > -0.06)
  end
end)

test("the height slider: the bumper stops that much higher", function()
  local function least(h)
    fake.reset()
    local w = sim({drag_angle = 20, drag_bumper_height = h})
    launch(w)
    return go(w, 300, 1, 1)
  end
  local a, b = least(0), least(0.1)
  ok(b - a > 0.07 and b - a < 0.13, a .. " and " .. b)
end)

test("a ViceHook without rays, or a ray that fails: the wheelie is as it was", function()
  for _, how in ipairs({"none", "fails"}) do
    fake.reset()
    local w = sim()
    fake.mod_vh.raycast = how == "fails" and function() error("no") end or nil
    launch(w)
    local _, _, held = drive(w, 240)
    ok(held > 3, how .. ": " .. held)
    eq(bike().bumper, nil)
  end
end)

test("on a slope the bumper touches at the slope's angle more or less", function()
  for _, k in ipairs({-0.08, 0.08}) do
    fake.reset()
    local w = sim(nil, {heading = 90})
    launch(w)
    go(w, 60, 1, 0)
    local flat = math.deg(bike().bumper)
    local real = fake.ray
    fake.ray = function(from, to, opt)  -- (a road through the back wheel's foot, climbing by K ahead)
      local hit = real(from, to, opt)
      if hit and not hit.entity then
        hit.pos.z = k * (hit.pos.x - (w.bike.pos.x - w.st.F.x * AXLE))
        hit.normal = {x = -k / math.sqrt(1 + k * k), y = 0, z = 1 / math.sqrt(1 + k * k)}
      end
      return hit
    end
    go(w, 40, 1, 0)
    local now = math.deg(bike().bumper)
    ok(math.abs(now - flat - math.deg(math.atan(k))) < 1.5, k .. ": " .. flat .. " to " .. now)
  end
end)

test("the flip switched on: it still goes over", function()
  local w = sim({drag_flip = true})
  launch(w)
  local top = 0
  go(w, 600, 1, 1, function() top = math.max(top, w.pitch()) end)
  ok(top > 60, "over: " .. top)
end)
