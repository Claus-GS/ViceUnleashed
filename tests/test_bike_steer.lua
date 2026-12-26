-- Steering in a wheelie (wheelie_steering): bikes and quads turn with the front up, and nowhere else is anything pushed.
local H = dofile("tests/support/bikesim.lua")
local function state() return fake.mod_vh.exports.state().bike end
local DEG = 180 / math.pi

local function up(opts, changes)
  H.DT = (opts.ms or 16) > 20 and 1 / 30 or 1 / 60
  local c = {balance_assist = 100}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts.config, opts.oneWheel = H.with(c), opts.oneWheel ~= false
  local w = H.sim(opts)
  fake.frame_ms = opts.ms or 16
  w.step(30)
  w.rollTo(opts.speed or 14)
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  eq(state().wheelie, "wheelie", "the front is up")
  return w
end

-- how fast the path turns with the stick at LX for N frames, degrees a second to the right; the most slip on the way
local function turning(w, lx, n)
  local at, sum, slip, top = nil, 0, 0, 0
  for _ = 1, n do
    w.step(1, 0.6, 0, lx, 1)
    local a = math.atan(w.st.v.x, w.st.v.y)
    if at then sum = sum + (a - at + math.pi) % (2 * math.pi) - math.pi end
    at = a
    slip, top = math.max(slip, math.abs(w.st.slip or 0) * DEG), math.max(top, w.pitch())
  end
  return sum * DEG / (n * H.DT), slip, top
end

for _, kind in ipairs({"motorbike", "quad", "bicycle"}) do
  test("the stick turns the bike in a wheelie, both ways and more than the game does: " .. kind, function()
    local w = up({kind = kind}, {wheelie_steering = 0.0})
    local own = turning(w, 1, 90)
    eq(w.st.yawPushes + w.st.sidePushes, 0, "at 0 nothing is pushed")
    for _, lx in ipairs({1, -1}) do
      fake.reset()
      w = up({kind = kind})
      local got, slip, top = turning(w, lx, 90)
      ok(got * lx > 9 and got * lx > own * 1.7, "turned " .. got .. " degrees/s, the game's own " .. own)
      ok(got * lx < 40, "and not wildly: " .. got)
      ok(slip < 25, "no spin: the nose at most " .. slip .. " degrees off the path")
      ok(top < 55, "the front stays where it was: " .. top)
      eq(state().wheelie, "wheelie", "and the wheelie goes on")
      ok(not w.st.badPush, "every push is one the mod means")
      ok(w.st.mostSide < 0.25, "gentle: " .. w.st.mostSide)
      ok(w.st.alongPath < 1e-6 + 0.02 * w.speed(), "square to the path: " .. w.st.alongPath)
    end
  end)
end

test("the setting is how much: twice as much turns more, and a faster wheelie turns wider", function()
  local w = up({kind = "quad"}, {wheelie_steering = 0.5})
  local half = turning(w, 1, 90)
  fake.reset()
  w = up({kind = "quad"}, {wheelie_steering = 2.0})
  local double, slip = turning(w, 1, 90)
  ok(double > half * 1.8, half .. " to " .. double)
  ok(slip < 25, "still no spin at the most: " .. slip)
  fake.reset()
  w = up({kind = "quad"})
  local slow = turning(w, 1, 90)
  fake.reset()
  w = up({kind = "quad", speed = 26})
  local fast = turning(w, 1, 90)
  ok(slow > fast * 1.3, slow .. " when slow, " .. fast .. " when fast")
end)

test("the stick let go, the turn ends with it and then nothing is pushed", function()
  local w = up({kind = "quad"})
  turning(w, 1, 90)
  w.step(60, 0.6, 0, 0, 1)
  local before = w.st.yawPushes + w.st.sidePushes
  local rest = turning(w, 0, 60)
  eq(w.st.yawPushes + w.st.sidePushes, before, "not one push more")
  ok(math.abs(rest) < 4, "it goes straight on: " .. rest)
end)

test("a stick near its middle steers nothing", function()
  local w = up({})
  turning(w, 0.1, 90)
  eq(w.st.yawPushes + w.st.sidePushes, 0)
end)

for _, fps in ipairs({30, 60}) do
  test("whatever the game makes of a push, the turn neither runs away nor swings, at " .. fps .. " frames a second",
  function()
    H.DT = 1 / fps
    for _, gain in ipairs({0.4, 1, 2.5}) do
      for _, heading in ipairs({0, 90, 180, 270}) do
        fake.reset()
        local w = up({kind = "quad", yawGain = gain, heading = heading, ms = 1000 // fps})
        local got, slip = turning(w, 1, 2 * fps)
        ok(got > 6 and got < 40, "gain " .. gain .. ", heading " .. heading .. ": " .. got)
        ok(slip < 25, "gain " .. gain .. ": slip " .. slip)
        local least, most = 1e9, -1e9
        for _ = 1, fps do
          w.step(1, 0.6, 0, 1, 1)
          least, most = math.min(least, w.st.w.y), math.max(most, w.st.w.y)
        end
        ok(most - least < 0.1, "gain " .. gain .. ": steady, " .. least .. " to " .. most)
      end
    end
    H.DT = 1 / 60
  end)
end

test("on all wheels, in the air, in a stoppie and in the game's own wheelie nothing is steered", function()
  local w = H.sim({config = H.with({balance_assist = 100}), oneWheel = true})
  w.step(30)
  w.rollTo(16)
  w.step(120, 0.5, 0, 1, 0)
  eq(w.st.yawPushes + w.st.sidePushes, 0, "riding")
  w.launch(8)
  while w.st.air do w.step(1, 0.5, 0, 1, 1) end
  eq(w.st.yawPushes + w.st.sidePushes, 0, "in the air")
  w.rollTo(20)
  local seen
  for _ = 1, 60 do
    w.step(1, 0, 0.9, 1, -1)
    seen = seen or state().wheelie
  end
  eq(seen, "stoppie", "a stoppie")
  eq(w.st.yawPushes + w.st.sidePushes, 0, "in a stoppie")
  fake.reset()
  w = H.sim({config = H.GUIDE, oneWheel = true})
  w.step(30)
  w.rollTo(12)
  for i = 1, 120 do  -- (the game's wheelie, as test_bike_guide.lua has it)
    w.st.s, w.st.pitch, w.st.w.p = 12, math.min(38, i * 3) / DEG, 0
    w.step(1, 0.5, 0, 1, 1)
  end
  eq(state().wheelie, "wheelie", "the game's own wheelie")
  eq(w.st.yawPushes + w.st.sidePushes, 0, "is left alone")
end)

test("pushes that turn it the wrong way are rested, and the log says so", function()
  local w = up({kind = "quad"})
  local real = fake.natives["ENTITY::APPLY_FORCE_TO_ENTITY"]
  fake.natives["ENTITY::APPLY_FORCE_TO_ENTITY"] = function(e, k, v, ...)
    return real(e, k, {x = -v.x, y = v.y, z = v.z}, ...)
  end
  w.step(120, 0.6, 0, 1, 1)
  ok(w.logged("the steering's pushes turn the bike the wrong way"), "in the log")
  local before = w.st.yawPushes
  w.step(60, 0.6, 0, 1, 1)
  eq(w.st.yawPushes, before, "they rest")
end)

test("the wheelie's line in the log says what the steering did", function()
  local w = up({kind = "quad"})
  turning(w, 1, 90)
  local guard = 0
  while state().wheelie and guard < 400 do w.step(1, 0, 0, 0, -1) guard = guard + 1 end
  ok(w.logged(", steered 1."), "how long and how much")
end)

test("on the keyboard the game's steering keys do it", function()
  local w = H.sim({kind = "quad", config = H.with({balance_assist = 100}), oneWheel = true,
    store = '{"hints":{"keys":true}}'})
  local way = 0
  fake.natives["PAD::GET_CONTROL_NORMAL"] = function(_, control)
    return control == fake.mod_vh.joaat("INPUT_VEH_MOVE_LR") and way or 0
  end
  w.st.noPad = true
  w.step(70)
  w.rollTo(9)
  fake.key("Z", true)
  w.step(70, 1)
  fake.key("Z", false)
  eq(state().wheelie, "wheelie", "up")
  ok(state().keys, "on the keys")
  eq(w.st.yawPushes, 0, "no key, no push")
  way = -1
  w.step(60, 1)
  ok(w.st.yawPushes > 0 and w.st.w.y > 0.1, "to the left: " .. w.st.w.y)
  ok(not w.st.badPush)
end)
