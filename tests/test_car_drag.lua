-- Drag wheelies: a car launched from a standstill comes up on its back wheels, and it is balanced as a bike's wheelie
-- is. The car is the rigid body of tests/support/bikesim.lua with a car's measures.
local H = dofile("tests/support/bikesim.lua")
local BASE = H.with({ignition = false}, H.BOTH)
local function with(t)
  t.drag = t.drag == nil and true or t.drag
  return H.with(t, BASE)
end
local function sim(t, opts)
  opts = opts or {}
  opts.kind, opts.config = "car", with(t or {})
  opts.pluginJson = '{"version":2,"build":"0.1.0","hooked":true,"chase":true,"rule":true,"looks":true,"brief":true,' ..
    (opts.steps and '"glides":false}' or '"glides":true}')
  local w = H.sim(opts)
  fake.pad_state = {lx = 0, ly = 0}
  w.step(30, 0, 0)
  -- the camera's last whole word to the plugin, with what moved since
  function w.cam()
    local word
    for _, e in ipairs(fake.emitted) do
      if e.name == "viceunleashed:chase" then
        local new = {}
        for k, n in e.json:gmatch('"(%w+)":(%-?[%d%.]+e?[%+%-]?%d*)') do new[k] = tonumber(n) end
        if new.part == 1 and word then for k, n in pairs(new) do word[k] = n end else word = new end
      end
    end
    return word
  end
  return w
end
local function bike() return fake.mod_vh.exports.state().bike end
local function launch(w)
  w.step(40, 1, 1)
  eq(w.st.turnPushes, 0, "nothing is pushed while it waits")
  eq(bike().drag, "armed")
end
-- the driver: the throttle about what holds the needle, more under the green and less over it
local function drive(w, seconds, each)
  local held = 0
  for i = 1, math.floor(seconds * 60) do
    local b = bike()
    local gas = 1
    if b.needle then gas = math.max(0, math.min(1, (b.hold or 0.5) + 2.5 * (b.spot - b.needle))) end
    w.step(1, gas, 0)
    if b.wheelie then held = held + 1 / 60 end
    if each then each(i, b) end
  end
  return held
end

test("a launch brings the front up, and it can be held on the green", function()
  local w = sim()
  launch(w)
  local top, first = 0, nil
  local held = drive(w, 8, function(i, b)
    top = math.max(top, w.pitch())
    if b.wheelie and not first then first = i / 60 end
  end)
  ok(first and first < 1, "up within a second: " .. tostring(first))
  ok(held > 6.5, "held " .. held)
  ok(top > 9 and top < 24, "a car's angles: " .. top)
  ok(not w.st.badPush and w.st.airPushes == 0, "every push as it should be")
  ok(not w.logged("aren't holding"), "the pushes hold it")
  ok(bike().distance > 60, "metres are counted")
  ok(w.has(" m"), "on the dial")
end)

test("it holds whether the game makes half or twice as much of a push, whichever way the car heads", function()
  for _, gain in ipairs({0.5, 1, 2}) do
    for _, heading in ipairs({0, 90, 217}) do
      fake.reset()
      local w = sim({}, {turnGain = gain, heading = heading})
      launch(w)
      local held = drive(w, 6)
      ok(held > 4.5, "gain " .. gain .. ", heading " .. heading .. ": held " .. held)
    end
  end
end)

test("the angle slider's whole range: the nose rides about there", function()
  local last = 0
  for _, angle in ipairs({8, 14, 24, 45}) do
    fake.reset()
    local w = sim({drag_angle = angle, drag_difficulty = 1})
    launch(w)
    local sum, n = 0, 0
    drive(w, 6, function(i) if i > 180 then sum, n = sum + w.pitch(), n + 1 end end)
    local mean = sum / n
    ok(math.abs(mean - angle) < 7, "asked " .. angle .. ", rode " .. mean)
    ok(mean > last, "higher with each")
    last = mean
  end
end)

test("the throttle let go sets it down, and the car is the game's until the next launch", function()
  local w = sim()
  launch(w)
  drive(w, 3)
  w.step(180, 0, 0)
  eq(bike().wheelie, nil, "over")
  eq(w.pitch(), 0, "down")
  local pushes = w.st.turnPushes
  w.step(300, 1, 0, 0, 1)
  eq(w.st.turnPushes, pushes, "the throttle and the stick back bring nothing up while it drives")
  w.step(400, 0, 1)
  w.step(40, 1, 1)
  ok(drive(w, 3) > 1.5, "the next launch does")
end)

test("too far back: the front drops, and with the switch on the car goes over", function()
  local w = sim()
  launch(w)
  w.step(600, 1, 0, 0, 1)
  ok(not w.st.crashed, "never over as it comes")
  ok(w.logged("ended: loop"), "it was past the end")
  fake.reset()
  w = sim({drag_flip = true})
  launch(w)
  local top = 0
  for _ = 1, 600 do w.step(1, 1, 0, 0, 1) top = math.max(top, w.pitch()) end
  ok(top > 60, "over: " .. top)
end)

test("no launch, no wheelie: the throttle alone, a tap of the brake, a roll", function()
  local w = sim()
  w.step(240, 1, 0)
  eq(w.st.turnPushes, 0, "a standing start on the throttle alone")
  w.step(60, 1, 1)
  w.step(60, 1, 0)
  eq(w.st.turnPushes, 0, "both pedals while it rolls")
  fake.reset()
  w = sim()
  w.step(10, 1, 1)
  w.step(200, 1, 0)
  eq(w.st.turnPushes, 0, "both pedals for a moment only")
end)

test("switched off, as it comes, a car is left alone", function()
  fake.reset()
  local w = sim({drag = false})
  w.step(60, 1, 1)
  w.step(300, 1, 0, 0, 1)
  eq(w.st.turnPushes, 0)
  eq(w.cam(), nil, "no camera")
end)

test("a launch off the clutch, held with the throttle in, is one too", function()
  local w = sim({clutch = true})
  fake.pad_state.lb = true
  w.st.accel = 0
  w.step(40, 1, 0)
  eq(bike().drag, "armed")
  w.st.accel, fake.pad_state.lb = 7, false
  ok(drive(w, 4) > 2.5)
end)

test("with the game's automatic it is the same", function()
  local w = sim({manual_cars = false})
  launch(w)
  ok(drive(w, 5) > 3.5)
end)

test("the wheelie camera: from the launch, low and to the side, and gone after", function()
  local w = sim()
  launch(w)
  eq(w.cam(), nil, "the game's own camera while it stands")
  drive(w, 2)
  local c = w.cam()
  ok(c and c.on == 1, "there")
  ok(math.abs(c.look - math.rad(30)) < 1e-3 and c.dist == 5.5, "to the side: " .. c.look)
  ok(c.height < 1, "low: " .. c.height)
  ok(math.abs(c.gx) + math.abs(c.gy) < 0.05, "the nose going up is no hill: " .. c.gx .. ", " .. c.gy)
  ok(c.looks > 0.5, "swung round to gently")
  w.step(100, 0, 0)
  w.step(150, 0, 0)
  eq(w.cam().on, 0, "the game's own again")
end)

test("with the drift camera on, the plugin is told once where to, and to glide there and back", function()
  local w = sim({drift_cam = true})
  launch(w)
  local c = w.cam()
  eq(c.glide, 0, "the drift camera as ever: nothing glided")
  local high = c.height
  drive(w, 0.2)
  c = w.cam()
  ok(c.height < 1 and c.glide > 1 and c.glide == c.looks, "whole at once, the way there the plugin's: " .. c.height)
  drive(w, 3)
  local low = c.height
  eq(w.cam().height, low, "and it stays there")
  local on, back = true, nil
  for _ = 1, 400 do
    w.step(1, 0, 0)
    c = w.cam()
    on = on and c.on == 1
    if not back and c.height == high then back = c.glide end
  end
  ok(on and back and back > 1, "glided back, never off")
  eq(w.cam().glide, 0, "then as ever")
end)

test("a plugin that can't glide: the view goes over step by step and back, and never off", function()
  local w = sim({drift_cam = true}, {steps = true})
  launch(w)
  eq(w.cam().dist, 5.5)
  local seen, most = {}, 0
  local was = w.cam().height
  for _ = 1, 120 do
    drive(w, 1 / 60)
    local c = w.cam()
    eq(c.on, 1)
    most = math.max(most, math.abs(c.height - was))
    was = c.height
    seen[#seen + 1] = c.height
  end
  ok(seen[#seen] < 1 and most < 0.05, "down in small steps: " .. seen[#seen] .. ", " .. most)
  w.step(400, 0, 0)
  local c = w.cam()
  ok(c.on == 1 and c.look == 0 and c.height > 1.5, "the drift camera again")
end)

test("the wheelie camera switched off: the camera stays the player's", function()
  local w = sim({drag_cam = false})
  launch(w)
  ok(drive(w, 3) > 1.5)
  eq(w.cam(), nil)
end)

test("the in-car view makes way for it and comes back", function()
  local w = sim({cam_inside = true})
  fake.event("viceunleashed:view", '{"ok":true,"first":true}')
  launch(w)
  local function inside()
    local on
    for _, e in ipairs(fake.emitted) do
      if e.name == "viceunleashed:neck" then on = tonumber(e.json:match('"in":(%d)')) end
    end
    return on
  end
  eq(inside(), 1)
  drive(w, 2)
  eq(inside(), 0)
  ok(w.cam() and w.cam().on == 1, "the wheelie camera")
  w.step(400, 0, 0)
  eq(inside(), 1, "first person again")
end)

test("steering turns the car while its front is up", function()
  local function ride(steer)
    fake.reset()
    local w = sim({drag_steering = steer}, {oneWheel = true})
    launch(w)
    drive(w, 2)
    local h, turned = math.atan(w.st.F.x, w.st.F.y), 0
    fake.pad_state.lx = 1
    drive(w, 2, function()
      local n = math.atan(w.st.F.x, w.st.F.y)
      local d = (n - h + math.pi) % (2 * math.pi) - math.pi
      turned, h = turned + d, n
    end)
    ok(not w.st.badPush, "the pushes")
    return math.deg(turned)
  end
  local with1, without = ride(1), ride(0)
  ok(with1 > without + 10, "with " .. with1 .. ", without " .. without)
end)

test("its best is its own: a bike's longest wheelie isn't touched", function()
  local w = sim({}, {store = '{"best":{"wheelie":5,"stoppie":3}}'})
  launch(w)
  drive(w, 4)
  w.step(300, 0, 0)
  local b = bike().best
  ok(b.wheelie == 5 and b.stoppie == 3 and b.drag > 20, "best " .. tostring(b.drag))
end)

test("the medium speed is for bikes: a drag wheelie is not held to it", function()
  local function far(on)
    fake.reset()
    local w = sim({wheelie_hold_speed = on, wheelie_speed = 30})
    launch(w)
    drive(w, 5, function() eq(bike().pace, nil, "no pace in a car") end)
    return math.sqrt(w.st.v.x ^ 2 + w.st.v.y ^ 2)
  end
  local off, on = far(false), far(true)
  ok(off > 30 / 3.6 and math.abs(on - off) < 0.01, "as quick with it on: " .. on .. " against " .. off)
end)

test("a strong car, the brake let go slowly: it is off before the trigger is out, and that is a launch too", function()
  local w = sim(nil, {accel = 12})
  w.step(40, 1, 1)
  eq(bike().drag, "armed")
  for i = 1, 18 do w.step(1, 1, 1 - i / 18) end
  ok(drive(w, 5) > 4, "up and held")
end)

test("the front down on a hill is down: the nose is higher than level there, and the metres don't run on", function()
  local w = sim()
  launch(w)
  drive(w, 2)
  ok(bike().wheelie, "up")
  -- a road five degrees uphill, and pushes the game takes no notice of any more
  local up, N = math.rad(5), fake.natives
  local offset = N["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"]
  N["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function(e, o)
    local p = offset(e, o)
    return {x = p.x, y = p.y, z = p.z + o.y * math.sin(up)}
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY"] = function() end
  local counted = 0
  drive(w, 3, function(_, b) if b.wheelie and w.pitch() < 0.5 then counted = counted + 1 / 60 end end)
  ok(counted < 0.4, "counted with all wheels down: " .. counted)
end)

test("a bike has no drag wheelie, and waiting for a launch costs next to nothing", function()
  local w = H.sim({config = H.with({drag = true}, H.CONFIG)})
  w.step(40, 1, 1)
  w.step(30, 1, 0)
  eq(bike().drag, nil)
  local function calls(drag)
    fake.reset()
    local c = sim({drag = drag})
    local n = #fake.calls
    c.step(100, 0.7, 0)
    return (#fake.calls - n) / 100
  end
  ok(calls(true) - calls(false) <= 1, "calls a frame: " .. calls(true) .. " against " .. calls(false))
end)

-- the car sinks on its back springs as it pulls off, SQUAT metres; HILL: the road's rise for each metre driven
local function onRoad(w, squat, hill)
  local r = {sunk = 0}
  for _, name in ipairs({"ENTITY::GET_ENTITY_COORDS", "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"}) do
    local real = fake.natives[name]
    fake.natives[name] = function(e, o)
      local p = real(e, o)
      r.from = r.from or {x = e.pos.x, y = e.pos.y}
      local along = math.sqrt((e.pos.x - r.from.x) ^ 2 + (e.pos.y - r.from.y) ^ 2)
      p.z = p.z - r.sunk + hill * along
      return p
    end
  end
  function r.slope()
    local c = w.cam()
    return c.gx * w.st.F.x + c.gy * w.st.F.y
  end
  function r.pull(i) r.sunk = squat * (1 - math.exp(-i / 60 / 0.15)) end
  return r
end

test("the wheelie camera doesn't nod as the car sinks on its springs at the launch", function()
  local w = sim({drift_cam = true})
  local r = onRoad(w, 0.08, 0)
  w.step(20, 1, 1)
  r.sunk = 0.02  -- (on both pedals it sinks a little and creeps)
  launch(w)
  local last, most, aim = r.slope(), 0, w.cam().aim
  eq(last, 0, "nothing learnt on both pedals")
  drive(w, 3, function(i)
    r.pull(i)
    local s = r.slope()
    most, last = math.max(most, math.abs(s - last)), s
    eq(w.cam().aim, aim, "aimed as high as ever")
  end)
  -- (0.0025 at once is some 3 pixels of a picture 720 high: his clip. A tenth of that isn't seen)
  ok(most < 0.0005, "the slope at most by " .. most .. " a frame")
  ok(w.st.s > 12, "and it was well under way: " .. w.st.s)
end)

test("a launch on a hill keeps the slope learnt before it", function()
  local w = sim({drift_cam = true})
  local r = onRoad(w, 0.08, 0.06)
  w.rollTo(12)
  w.step(60, 0.3, 0)
  while w.st.s > 0.01 do w.step(1, 0, 1) end
  local before = r.slope()
  ok(math.abs(before - 0.06) < 0.01, "learnt: " .. before)
  launch(w)
  drive(w, 0.6, r.pull)
  ok(math.abs(r.slope() - before) < 0.002, "kept: " .. r.slope())
end)

test("a launch on a hill never driven on: the slope is learnt once under way", function()
  local w = sim({drift_cam = true})
  local r = onRoad(w, 0.08, 0.06)
  launch(w)
  drive(w, 5, r.pull)
  ok(math.abs(r.slope() - 0.06) < 0.015, "learnt under way: " .. r.slope())
end)
