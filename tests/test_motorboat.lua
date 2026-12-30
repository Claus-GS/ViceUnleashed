-- Motorboats on a stand-in: a hull that floats on springs (how stiff, is the test's choice), an engine and water that
-- drags. Pushes act as the game's do: scaled by mass, in the boat's own axes or the world's, made at a point along the
-- world's axes.
dofile("tests/support/notes.lua")

local DEG = 180 / math.pi
local function sim(o)
  o = o or {}
  local b = {x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0, h = o.heading or 0, w = 0, p = 0, pw = 0, q = 0, qw = 0, wet = true}
  local boat = fake.vehicle(o.model or "squalo", {x = 0, y = 0, z = 0}, b.h)
  local N, K, spring = fake.natives, o.inertia or 2.5, o.spring or 3
  fake.models[boat.model] = {name = boat.model, kind = "vehicle"}
  local function axes()
    local fx, fy, cp, sp, cq, sq = -math.sin(b.h), math.cos(b.h), math.cos(b.p), math.sin(b.p), math.cos(b.q), math.sin(b.q)
    local n = {x = fx * cp, y = fy * cp, z = sp}
    local r0, u0 = {x = fy, y = -fx, z = 0}, {x = -fx * sp, y = -fy * sp, z = cp}
    local function mix(a, i, c, j) return {x = a.x * i + c.x * j, y = a.y * i + c.y * j, z = a.z * i + c.z * j} end
    return n, mix(r0, cq, u0, -sq), mix(u0, cq, r0, sq)
  end
  local function dot(a, c) return a.x * c.x + a.y * c.y + a.z * c.z end
  N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function() return fake.player end
  N["VEHICLE::IS_THIS_MODEL_A_BOAT"] = function() return true end
  N["ENTITY::VI_GET_ENTITY_BOUNDING_BOX"] = function(_, low, high)
    low:set_f32(4, -(o.long or 7) / 2) high:set_f32(4, (o.long or 7) / 2)
  end
  N["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function(_, p)
    local n, r, u = axes()
    return {x = b.x + n.x * p.y + r.x * p.x + u.x * p.z, y = b.y + n.y * p.y + r.y * p.x + u.y * p.z,
      z = b.z + n.z * p.y + r.z * p.x + u.z * p.z}
  end
  N["ENTITY::GET_ENTITY_COORDS"] = function() return {x = b.x, y = b.y, z = b.z} end
  N["ENTITY::GET_ENTITY_SUBMERGED_LEVEL"] = function() return b.wet and 0.2 or 0.0 end
  N["ENTITY::IS_ENTITY_IN_WATER"] = function() return b.wet end
  N["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function() return b.ashore and 0.2 or 6.0 end
  N["MISC::GET_FRAME_TIME"] = function() return fake.frame_ms / 1000 end
  local pushes = 0
  local function hit(d, own, at)
    pushes = pushes + 1
    local n, r, u = axes()
    if own then
      d = {x = r.x * d.x + n.x * d.y + u.x * d.z, y = r.y * d.x + n.y * d.y + u.y * d.z, z = r.z * d.x + n.z * d.y + u.z * d.z}
    end
    b.vx, b.vy, b.vz = b.vx + d.x, b.vy + d.y, b.vz + d.z
    if at then
      b.w = b.w + (at.x * d.y - at.y * d.x) / K
      b.pw = b.pw + dot(at, n) * dot(d, u) / K
      b.qw = b.qw - dot(at, r) * dot(d, u) / 0.8
    end
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] = function(_, _, d, _, own) hit(d, own) end
  N["ENTITY::APPLY_FORCE_TO_ENTITY"] = function(_, _, d, at, _, own) hit(d, own, at) end
  local pad = {lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0, buttons = 0}
  for _, k in ipairs({"a", "b", "x", "y", "lb", "rb", "up", "down", "left", "right", "start", "back", "ls", "rs"}) do pad[k] = false end
  fake.pad_state = pad
  local w = {b = b, pad = pad, boat = boat, pushes = function() return pushes end, t = 0}
  function w.speed() return (b.vx * -math.sin(b.h) + b.vy * math.cos(b.h)) * 3.6 end
  function w.step(n, each)
    for _ = 1, n do
      local dt = fake.frame_ms / 1000
      w.t = w.t + dt
      local fx, fy = -math.sin(b.h), math.cos(b.h)
      local va, vs = b.vx * fx + b.vy * fy, b.vx * fy - b.vy * fx
      if b.wet then
        local a, s = (o.engine or 3.5) * pad.rt - 3.5 * va * math.abs(va) / 22 ^ 2 - 2 * pad.lt, -vs * 1.5
        b.vx, b.vy = b.vx + (fx * a + fy * s) * dt, b.vy + (fy * a - fx * s) * dt
        b.w = b.w + (-pad.lx * 0.5 - b.w * 1.5) * dt
        local wave = (o.waves or 0) / DEG * math.sin(w.t * 5)
        b.pw = b.pw + (-spring ^ 2 * (b.p - wave) - 2 * 0.35 * spring * b.pw) * dt
        b.qw = b.qw + (-9 * b.q - 2 * b.qw) * dt
        b.vz = b.vz + (-16 * b.z - 4 * b.vz) * dt
      else b.vz = b.vz - 9.8 * dt end
      b.x, b.y, b.z = b.x + b.vx * dt, b.y + b.vy * dt, b.z + b.vz * dt
      b.h, b.p, b.q = b.h + b.w * dt, b.p + b.pw * dt, b.q + b.qw * dt
      fake.frame()
      if each then each() end
    end
  end
  function w.go(s, each) w.step(math.floor(s * 1000 / fake.frame_ms), each) end
  function w.state() return fake.mod_vh.exports.motorboat() end
  function w.trim(to)  -- (with the pad's own arrow)
    local k = to > w.state().trim and "up" or "down"
    pad[k] = true
    for _ = 1, 2000 do
      w.step(1)
      if (k == "up") == (w.state().trim >= to) then break end
    end
    pad[k] = false
    w.step(1)
  end
  function w.swing(s)  -- the bow's angle over the next S seconds: mean, half of its way
    local low, high, sum, n = 1e9, -1e9, 0, 0
    w.go(s, function() local p = b.p * DEG low, high, sum, n = math.min(low, p), math.max(high, p), sum + p, n + 1 end)
    return sum / n, (high - low) / 2
  end
  fake.enter(boat)
  fake.files["config.lua"] = "return {" .. (o.config or "boat = true") .. "}"
  if o.before then o.before() end
  fake.load("mod")
  w.step(20)
  return w
end
local function near(a, b, by) ok(math.abs(a - b) <= by, a .. ", not " .. b) end
local function logged(p) for _, l in ipairs(fake.logs) do if tostring(l):find(p) then return l end end end

test("off from the start: not a push, and the arrows are the game's", function()
  local w = sim({config = ""})
  w.pad.rt = 1 w.go(6)
  eq(w.pushes(), 0)
  eq(w.state().car, nil)
end)

test("which boats: no airboat, no jet ski, no yacht; a boat nobody listed too", function()
  for _, c in ipairs({{"airgator", 5}, {"seashark", 3}, {"marquis", 12}, {"squalo", 7, true}, {"newboat", 7, true}, {"sedna", 30}}) do
    fake.reset()
    local w = sim({model = c[1], long = c[2], config = "boat = true, airboat = false"})
    eq(w.state().car ~= nil, c[3] == true, c[1])
  end
end)

test("pulling away: the bow comes up, then it planes and lies down, quicker than the game's own", function()
  for _, ms in ipairs({7, 16, 33}) do
    for _, spring in ipairs({1.8, 3, 5}) do
      fake.reset()
      fake.frame_ms = ms
      local w = sim({spring = spring})
      local what = ms .. " ms, spring " .. spring
      w.pad.rt = 1
      local high, planed = 0, nil
      w.go(12, function()
        high = math.max(high, w.b.p * DEG)
        if not planed and w.state().ride.planing then planed = w.t end
      end)
      ok(planed and planed > 2.5 and planed < 6, what .. ": on the plane after " .. tostring(planed))
      ok(high > 2 and high < (spring < 2 and 13 or 9), what .. ": the bow came up " .. high)
      local mean, swing = w.swing(3)
      ok(mean > 0.8 and mean < 3.2, what .. ": lies at " .. mean)
      ok(swing < 0.6, what .. ": lies still, " .. swing)
      ok(w.speed() > 82, what .. ": " .. w.speed() .. " km/h, the game's own 79")
    end
  end
end)

test("trim: most speed in the middle, less all the way in", function()
  local tops = {}
  for i, trim in ipairs({0.02, 0.55, 0.98}) do
    fake.reset()
    local w = sim()
    w.pad.rt = 1 w.go(8)
    w.trim(trim)
    w.go(25)
    tops[i] = w.speed()
  end
  ok(tops[2] > tops[1] + 4 and tops[2] > tops[3] + 8, table.concat(tops, " "))
end)

test("the bow's angle follows the trim", function()
  local w = sim()
  w.pad.rt = 1 w.go(10)
  w.trim(0.02) w.go(4)
  local low = w.swing(3)
  w.trim(0.6) w.go(4)
  local high = w.swing(3)
  ok(high - low > 1.8 and high - low < 4, low .. " to " .. high)
end)

test("porpoising: too much trim at speed and the bow bounces, trim in and it stops, in any water", function()
  for _, ms in ipairs({7, 16, 33}) do
    for _, spring in ipairs({1.8, 3, 5, 7}) do
      fake.reset()
      fake.frame_ms = ms
      local w = sim({spring = spring})
      local what = ms .. " ms, spring " .. spring
      w.pad.rt = 1 w.go(12)
      w.trim(0.9) w.go(6)
      local _, swing = w.swing(3)
      ok(swing > 1.8 and swing < 8, what .. ": swings " .. swing)
      w.trim(0.4) w.go(spring < 2 and 9 or 4)
      _, swing = w.swing(3)
      ok(swing < 0.7, what .. ": still again, " .. swing)
    end
  end
end)

test("ventilation: hard over with the trim out the propeller slips and the speed goes; eased off it bites again", function()
  local w = sim({config = "boat = true, boat_bounce = 0"})
  w.pad.rt = 1 w.go(12) w.trim(1) w.go(1)
  local fast = w.speed()
  w.go(5)
  eq(w.state().ride:says(), "slip")
  ok(w.speed() < fast - 5, w.speed() .. " from " .. fast)
  w.trim(0.5) w.go(2)
  eq(w.state().ride:says(), "plane")
end)

test("turning: tighter than the game's, leaning into it, straight again after; none at 0", function()
  local function turned(config, dir)
    fake.reset()
    local w = sim({config = config, heading = 1})
    w.pad.rt = 1 w.go(10)
    local h = w.b.h
    w.pad.lx = dir w.go(3)
    local got, lean, rate = (h - w.b.h) * DEG * dir, w.b.q * DEG * dir, -w.b.w * DEG * dir
    w.pad.lx = 0 w.go(3)
    ok(math.abs(w.b.w) < 0.05, "straight again " .. w.b.w)
    ok(math.abs(w.b.q) < 0.03, "level again " .. w.b.q)
    return got, lean, rate
  end
  local own = turned("boat = false", 1)
  for _, dir in ipairs({1, -1}) do
    local got, lean, rate = turned("boat = true", dir)
    ok(got > own + 5, got .. " degrees, the game's " .. own)
    ok(rate < 40, "no spinning round: " .. rate)
    ok(lean > 4 and lean < 14, "leans " .. lean)
  end
  ok(math.abs(turned("boat = true, boat_steering = 0", 1) - own) < 4, "at 0 it is the game's")
end)

test("waves are left to the game, and off a wave nothing is pushed", function()
  local w = sim({waves = 6})
  w.pad.rt = 1 w.go(14)
  local mean, swing = w.swing(4)
  ok(mean > 0.5 and mean < 3.5 and swing > 1.2, mean .. ", " .. swing)
  w.b.wet = false w.b.vz = 1
  w.go(0.45)
  local n = w.pushes()
  w.go(0.4)
  eq(w.pushes(), n)
  w.b.wet = true w.go(4)
  ok(math.abs(w.b.p * DEG) < 12, "comes down well " .. w.b.p * DEG)
end)

test("lying still, going astern and on the beach: nothing is pushed", function()
  local w = sim()
  w.go(3)
  local n = w.pushes() w.go(2) eq(w.pushes(), n, "still")
  w.pad.rt = 1 w.go(6) w.pad.rt = 0
  w.b.wet, w.b.ashore = false, true w.b.z, w.b.vz = 0, 0
  w.step(20)
  n = w.pushes() w.step(20) eq(w.pushes(), n, "ashore")
end)

test("the arrows: the game's lying still, the trim's under way, a pair's with R1 held", function()
  local w = sim()
  local plugin = fake.mod_vh.exports.motorboat
  ok(plugin, "there")
  local t0 = w.state().trim
  w.pad.up = true w.go(1) w.pad.up = false w.step(2)
  eq(w.state().trim, t0, "still: the phone's")
  w.pad.rt = 1 w.pad.up = true w.go(4)
  eq(w.state().trim, t0, "held since before it was under way")
  w.pad.up = false w.step(2) w.pad.up = true w.go(1)
  near(w.state().trim, t0 + 0.45, 0.03) w.pad.up = false w.step(1)
  w.pad.rb = true w.pad.down = true w.go(0.5) w.pad.rb, w.pad.down = false, false
  near(w.state().trim, t0 + 0.45, 0.03)
  w.pad.down = true w.go(3) w.pad.down = false
  eq(w.state().trim, 0, "it ends")
end)

test("a hitch or a jump with an arrow held: the arrows stay the trim's, the phone stays shut", function()
  local w = sim()
  local function kept()
    local last
    for _, e in ipairs(fake.emitted) do if e.name == "viceunleashed:state" then last = e.json end end
    return last and tonumber(last:match('"hide":(%d+)')) or 0
  end
  local ARROWS = (1 << 11) | (1 << 12)
  w.pad.rt = 1 w.go(4)
  w.pad.up = true w.go(0.3)
  eq(kept() & ARROWS, ARROWS, "under way")
  local ms = fake.frame_ms
  fake.frame_ms = 400 w.step(1) fake.frame_ms = ms   -- a hitch
  eq(kept() & ARROWS, ARROWS, "through a hitch")
  w.step(1)
  eq(kept() & ARROWS, ARROWS)
  w.b.vx, w.b.vy = w.b.vx * 0.2, w.b.vy * 0.2        -- a jump of its speed
  for _ = 1, 4 do w.step(1) eq(kept() & ARROWS, ARROWS, "through a jump") end
  w.pad.up, w.pad.rt = false, 0
  fake.enter(nil) w.step(40)
  eq(kept() & ARROWS, 0, "out of the boat they are the game's")
end)

test("the gauge: there under way, where the gears are, and gone with its switch", function()
  local w = sim()
  local function says(s) for _, d in ipairs(fake.draws) do if d.text == s then return d end end end
  w.pad.rt = 1 w.go(1)
  ok(says("TRIM") and says("30 %"), "the gauge")
  ok(says("TRIM").x > 0.8 and says("TRIM").x < 0.84, "in the gears' place")
  fake.reset()
  sim({config = "boat = true, boat_gauge = false"}).go(1)
  ok(not says("TRIM"), "switched off")
end)

test("the menu: Boats, Motorboats, on and off; the line at the top names the boat; the log says how it went", function()
  local w = sim({config = ""})
  local M = {step = function(k) w.step(k) end}
  dofile("tests/support/menu.lua")(M)
  fake.press("F12") w.step(3)
  ok(M.go("Boats >", "Motorboats >"), "in")
  M.key("RETURN") w.step(20)
  ok(w.state().car, "switched on in the boat it works at once")
  fake.press("F12") w.step(20)
  w.pad.rt = 1 w.go(8)
  fake.enter(nil) w.step(30)
  ok(logged("motorboat: drove a squalo %(7.0 m%); fastest"), "in the log")
end)

test("a pause and a hitch: no fling, and it goes on", function()
  local w = sim()
  w.pad.rt = 1 w.go(10)
  local v = w.speed()
  w.b.x = w.b.x + 8 w.go(2)
  w.b.x = w.b.x + 8 w.go(2)
  ok(math.abs(w.speed() - v) < 12 and not w.state().resting, w.speed() .. " from " .. v)
end)
