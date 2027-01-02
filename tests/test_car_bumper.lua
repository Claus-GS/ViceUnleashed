-- The back bumper and the road. The car of tests/support/bikesim.lua is given a tail: a flat back, its lower edge a
-- little over the road, and the road a plane. vh.raycast's answers are worked out from the two.
local H = dofile("tests/support/bikesim.lua")
local TAIL, AXLE, RIDE = 1.75, 0.7, 0.45
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

-- OPTS: edge (the bumper's lower edge over the road, metres), blind (no ray finds the
-- car), bones = false; bar = {x, h}: a wheelie bar 6 cm wide, X metres off the middle, its wheel H over the road and
-- 0.4 m behind the bumper; sink: the back springs go down by so much with the front up (metres)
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
  -- the back springs: the road's push on the tail (what both ends are pushed up by) takes weight off them
  local sunk, fast, borne = 0, 0, 0
  w.borne = 0
  if opts.sink then
    for _, name in ipairs({"GET_ENTITY_COORDS", "GET_WORLD_POSITION_OF_ENTITY_BONE",
      "GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"}) do
      local real = N["ENTITY::" .. name]
      N["ENTITY::" .. name] = function(...)
        local p = real(...)
        return {x = p.x, y = p.y, z = p.z - sunk}
      end
    end
    local push = N["ENTITY::APPLY_FORCE_TO_ENTITY"]
    N["ENTITY::APPLY_FORCE_TO_ENTITY"] = function(e, k, v, ...)
      borne = borne + v.z
      return push(e, k, v, ...)
    end
    N["VEHICLE::IS_VEHICLE_ON_ALL_WHEELS"] = function() return w.pitch() < 2 end
    local step = w.step
    function w.step(n, gas, brake, ...)
      for _ = 1, n do
        borne = 0
        step(1, gas, brake, ...)
        local down = gas > 0.3 and brake < 0.5 and opts.sink or 0
        fast = fast + (60 * (down - sunk) - 10 * fast) * H.DT - borne
        sunk = sunk + fast * H.DT
        w.borne = math.max(w.borne, borne / H.DT)
      end
    end
  end
  local function body(p)
    local o = w.bike.pos
    local d = {x = p.x - o.x, y = p.y - o.y, z = p.z - o.z + sunk}
    return dot(d, st.F), dot(d, st.U), dot(d, st.R)
  end
  local bar = opts.bar and {{-TAIL - 0.4, -TAIL + 0.3}, {opts.bar.h - RIDE, opts.bar.h - RIDE + 0.08},
    {opts.bar.x - 0.03, opts.bar.x + 0.03}}
  function w.fit(h) bar[2] = {h - RIDE, h - RIDE + 0.08} end  -- (the bar moved to another height)
  fake.ray = function(from, to, opt)
    w.rays = w.rays + 1
    local best, hit = 2, nil
    if from.z > 0 and to.z < 0 then
      best = from.z / (from.z - to.z)
      hit = {normal = {x = 0, y = 0, z = 1}}
    end
    if opt.ignore ~= w.bike and not opts.blind then
      local y0, z0, x0 = body(from)
      local y1, z1, x1 = body(to)
      local s = (-TAIL - y0) / (y1 - y0)
      local z = z0 + (z1 - z0) * s
      if s >= 0 and s <= 1 and s < best and z > w.edge - RIDE and z < w.edge + 0.1 then best, hit = s, {entity = w.bike} end
      -- (the bar, a box: in at the last of its sides, out at the first)
      local a, b = 0, bar and 1 or -1
      for i, line in ipairs(bar and {{y0, y1}, {z0, z1}, {x0, x1}} or {}) do
        local way = line[2] - line[1]
        if math.abs(way) < 1e-9 then
          if line[1] < bar[i][1] or line[1] > bar[i][2] then b = -1 end
        else
          local p, q = (bar[i][1] - line[1]) / way, (bar[i][2] - line[1]) / way
          a, b = math.max(a, math.min(p, q)), math.min(b, math.max(p, q))
        end
      end
      if a <= b and a < best then best, hit = a, {entity = w.bike} end
    end
    if not hit then return nil end
    hit.pos = {x = from.x + (to.x - from.x) * best, y = from.y + (to.y - from.y) * best,
      z = from.z + (to.z - from.z) * best}
    return hit
  end
  -- the lowest the tail's edge is over the road
  function w.clear()
    local o, up = w.bike.pos, w.edge - RIDE
    return o.z - sunk - st.F.z * TAIL + st.U.z * up
  end
  -- and the bar's wheel
  function w.barClear()
    return w.bike.pos.z - sunk - st.F.z * (TAIL + 0.4) + st.U.z * (opts.bar.h - RIDE)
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
  ok(n < 130, "rays: " .. n)
  w.step(60, 1, 1)
  eq(w.rays, n, "once for a car")
end)

test("leant on as hard as it goes the nose stops where the bumper touches, whatever a push does", function()
  for _, gain in ipairs({0.5, 1, 2}) do
    for _, heading in ipairs({0, 90, 217}) do
      fake.reset()
      local w = sim(nil, {turnGain = gain, heading = heading})
      launch(w)
      local touched
      local least = go(w, 300, 1, 1, function() touched = touched or bike().scraping end)
      ok(touched or gain < 1, "gain " .. gain .. ": it touches")  -- (a weak push hangs just short of it)
      ok(least > -0.05, "gain " .. gain .. ", heading " .. heading .. ": " .. least)
      ok(not w.logged("aren't holding") and not w.logged("pushes are off"), "the watches keep quiet")
    end
  end
end)

test("with no rays the tail goes through the road: what it is there for", function()
  local w = sim(nil, {edge = 0.22})
  fake.mod_vh.raycast = nil
  launch(w)
  ok(go(w, 300, 1, 1) < -0.06)
  eq(w.health, 1000)
end)

test("it is no setting: what an older build's menu kept is passed over", function()
  local w = sim(nil, {store = '{"menu":{"drag_angle":45,"drag_bumper":false,"drag_bumper_height":0.3,"drag_damage":false}}'})
  launch(w)
  local least = go(w, 400, 1, 1)
  ok(least > -0.05 and least < 0.04, "on the road: " .. least)
  ok(w.health < 1000, "and it costs: " .. w.health)
end)

test("on the green the tail is clear of the road, on a low car and on a usual one", function()
  for _, edge in ipairs({0.22, 0.32}) do
    fake.reset()
    local w = sim({drag_difficulty = 3}, {edge = edge})
    launch(w)
    local least, top, held = drive(w, 420)
    ok(held > 5.5, edge .. ": held " .. held)
    ok(least > -0.03, edge .. ": " .. least)
    ok(top > 6, "a wheelie: " .. top)
    ok(w.health > 940, "unhurt: " .. w.health)
  end
end)

test("the car's lowest point sets how high it rides: higher on a car that sits high, but never near going over", function()
  local function ride(edge, blind)
    fake.reset()
    local w = sim({drag_difficulty = 1}, {edge = edge})
    if blind then fake.mod_vh.raycast = nil end
    launch(w)
    local sum, n = 0, 0
    for i = 1, 360 do
      drive(w, 1)
      if i > 180 then sum, n = sum + w.pitch(), n + 1 end
    end
    eq(w.health, 1000)
    return sum / n
  end
  local low, usual, high = ride(0.22), ride(0.32), ride(0.9)
  ok(low < usual and usual < high, low .. ", " .. usual .. ", " .. high)
  ok(high > 22 and high < 38, "high: " .. high)
  local blind = ride(0.32, true)
  ok(blind > 8 and blind < 20, "not measured: " .. blind)
end)

test("leaning on it costs body health, little by little and never the whole car", function()
  local w = sim()
  launch(w)
  go(w, 400, 1, 1)
  ok(w.health < 1000 and w.health > 850, "health: " .. w.health)
  ok(w.wrote < 30, "not every frame: " .. w.wrote)
  ok(w.logged("the bumper on the road"), "said in the log")
  fake.reset()
  w = sim()
  w.health = 310
  launch(w)
  go(w, 400, 1, 1)
  ok(w.health >= 300, "never under 300: " .. w.health)
end)

test("no ray finds the car, or it has no wheels to name: as a usual car of its length", function()
  for _, o in ipairs({{blind = true}, {bones = false}, {blind = true, bones = false}}) do
    fake.reset()
    local w = sim(nil, o)
    launch(w)
    ok(w.logged("as a usual car") or w.logged("a usual car's axle"))
    ok(go(w, 300, 1, 1) > -0.06)
  end
end)

test("its lowest point is found to the centimetre, whatever its height, a bar's too", function()
  local RAD = math.pi / 180
  for i = 0, 7 do
    for _, bar in ipairs({false, true}) do
      fake.reset()
      local h = (bar and 0.08 or 0.22) + i * 0.007
      local w = sim(nil, bar and {bar = {x = 0.05, h = h}} or {edge = h})
      launch(w)
      w.step(3, 1, 0)
      local p = fake.mod_vh.exports.state().bike.bumper / RAD
      -- (where a point H over the road and L behind the axle, itself RIDE over it, comes down to the road)
      local L = TAIL - AXLE + (bar and 0.4 or 0)
      local a, b = RIDE - h, math.sqrt(L * L + (RIDE - h) ^ 2)
      local want = (math.asin(RIDE / b) - math.asin(a / b)) / RAD
      ok(math.abs(p - want) < 0.6, string.format("%s %.3f m: %.2f, want %.2f", bar and "bar" or "bumper", h, p, want))
    end
  end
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

test("a wheelie bar, in the middle or off it: its wheel rolls on the road, the front is up, and it costs no health",
  function()
    for _, x in ipairs({0, 0.13, -0.3}) do
      fake.reset()
      local w = sim(nil, {bar = {x = x, h = 0.10}, sink = 0.08})
      launch(w)
      ok(w.logged("on its wheelie bars"), x .. ": " .. table.concat(fake.logs, "\n"))
      local low, up, rolls = 9, 0, 0
      for i = 1, 300 do
        w.step(1, 1, 0, 0, 0.5)
        if i <= 20 then goto on end
        low = math.min(low, w.barClear())
        if bike().wheelie then up = up + 1 end
        if bike().scraping then rolls = rolls + 1 end
        ::on::
      end
      ok(low > -0.03, x .. ": not through the road: " .. low)
      ok(up > 60, x .. ": a wheelie: " .. up)
      ok(rolls > 30, x .. ": on its wheel: " .. rolls)
      eq(w.health, 1000, "it rolls")
      ok(w.borne > 2 and w.borne < 7.01, "carried: " .. w.borne)
      ok(not w.logged("aren't holding") and not w.logged("pushes are off"))
    end
  end)

test("held on the green on its bar, the wheelie goes on", function()
  local w = sim({drag_difficulty = 3}, {bar = {x = 0.05, h = 0.10}, sink = 0.08})
  launch(w)
  local _, top, held = drive(w, 420)
  ok(held > 5.5, "held " .. held)
  ok(top > 3.5 and top < 8, "top " .. top)
end)

test("a single bar that is solid only higher up, as the ruiner's: known for a bar, carried, and no damage", function()
  local w = sim(nil, {bar = {x = 0, h = 0.24}, sink = 0.08})
  launch(w)
  ok(w.logged("on its wheelie bars"), table.concat(fake.logs, "\n"))
  local _, top, held = drive(w, 300)
  ok(held > 3 and top > 9, "held " .. held .. ", top " .. top)  -- (7.3 by the angle of its sunk springs)
  ok(w.borne > 5, "the road lifts it: " .. w.borne)
  go(w, 200, 1, 1)
  eq(w.health, 1000)
end)

test("put on in a shop after the car was measured: seen the next time he stands on both pedals", function()
  local w = sim(nil, {bar = {x = 0, h = 9}})
  launch(w)
  ok(not w.logged("on its wheelie bars"))
  w.step(10, 0, 0)
  w.fit(0.1)
  launch(w)
  ok(w.logged("on its wheelie bars"))
end)

test("springs that sink on a car without bars: the road holds the tail up, and no car is lifted for nothing", function()
  local w = sim(nil, {sink = 0.08, edge = 0.25})
  launch(w)
  ok(go(w, 300, 1, 1) > -0.05)
  ok(w.borne > 0.5 and w.borne < 7.01, "carried: " .. w.borne)
  fake.reset()
  w = sim(nil, {sink = 0.08, edge = 0.9})
  launch(w)
  drive(w, 300)
  ok(w.borne < 0.01, "a high car: " .. w.borne)
end)
