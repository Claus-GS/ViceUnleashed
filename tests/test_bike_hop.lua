-- The bunny hop: one push straight up. Here on a button, R3 (config.lua's pad_hop); the stick's flick, the way the
-- mod comes, is at the end.
local H = dofile("tests/support/bikesim.lua")
H.onR3()
local function state() return fake.mod_vh.exports.state().bike end

local function peak(w, frames)
  local top = w.bike.pos.z
  for _ = 1, frames do w.step(1, 0.5) top = math.max(top, w.bike.pos.z) end
  return top - w.st.kind.ride
end

test("a tap hops a little, a full preload hops to hop_height", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(10)
  w.press("rs", 1, 0.5)
  local low = peak(w, 90)
  w.step(60, 0.5)
  w.press("rs", 30, 0.5)
  local high = peak(w, 120)
  ok(low > 0.15 and low < 0.6, "a tap: " .. low)
  ok(math.abs(high - 1.1) < 0.2, "full preload: " .. high)
  ok(w.st.driver, "still on")
end)

test("the hop height is the menu's: higher asked, higher hopped, each kind of bike its own", function()
  local function full(kind, config)
    fake.reset()
    local w = H.sim({kind = kind, config = config})
    w.step(30)
    w.rollTo(8)
    w.press("rs", 30, 0.5)
    return peak(w, 150)
  end
  local low, high = full("motorbike", H.with({hop_height = 0.6})), full("motorbike", H.with({hop_height = 1.8}))
  ok(math.abs(low - 0.6) < 0.15, "0.6 m asked: " .. low)
  ok(math.abs(high - 1.8) < 0.25, "1.8 m asked: " .. high)
  local quad = full("quad")
  ok(math.abs(quad - 0.7) < 0.15, "a quad's own height: " .. quad)
  local bicycle = full("bicycle")
  ok(math.abs(bicycle - 1.0) < 0.2, "a bicycle's: " .. bicycle)
end)

test("held, the button preloads the hop and a small ring shows how far; let go, it pops", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(10)
  w.hold("rs", true)
  w.step(8, 0.5)
  local part = state().hop
  ok(part and part > 0.2 and part < 0.6, "part of the way: " .. tostring(part))
  eq(w.st.hops, 0, "nothing pushed while it is held")
  w.step(30, 0.5)
  eq(state().hop, 1, "full")
  w.hold("rs", false)
  w.step(3, 0.5)
  eq(w.st.hops, 2, "the push, over two frames")
  eq(state().hop, nil, "and the preload is gone")
end)

test("the hop learns what the game makes of its push", function()
  local w = H.sim({hopGain = 0.5})
  w.step(30)
  w.rollTo(10)
  w.press("rs", 30, 0.5)
  local first = peak(w, 120)
  w.step(60, 0.5)
  w.press("rs", 30, 0.5)
  local second = peak(w, 120)
  w.step(60, 0.5)
  w.press("rs", 30, 0.5)
  local third = peak(w, 120)
  ok(first < 0.5, "the first is low: " .. first)
  ok(math.abs(third - 1.1) < 0.25, "then about right: " .. second .. ", " .. third)
  ok(not w.store():find('"hop"', 1, true), "no file is written while he rides")
  w.step(200, 0, 1)
  ok(w.store():find('"hop"', 1, true), "kept for this bike")
end)

test("what the hop learnt is kept for the bike's model and there again in the next session", function()
  local w = H.sim({hopGain = 0.7})
  w.step(30)
  w.rollTo(10)
  local first
  for i = 1, 4 do
    w.press("rs", 30, 0.5)
    local top = peak(w, 120)
    first = first or top
    w.step(60, 0.5)
    if i == 4 then ok(math.abs(top - 1.1) < 0.2, "learnt in this session: " .. top) end
  end
  ok(first < 0.75, "the first of all was low: " .. first)
  w.step(200, 0, 1)
  ok(w.store():find('"akuma":1.', 1, true), "kept under the model's name: " .. w.store())
  fake.restart(true)
  w = H.sim({hopGain = 0.7, store = fake.files["store.json"]})
  w.step(30)
  w.rollTo(10)
  w.press("rs", 30, 0.5)
  local again = peak(w, 120)
  ok(math.abs(again - 1.1) < 0.2, "right from the first hop of the next session: " .. again)
  -- another model starts from scratch
  fake.restart(true)
  w = H.sim({hopGain = 0.7, name = "sanchez", store = fake.files["store.json"]})
  w.step(30)
  eq(state().hopGain, 1.0, "a bike it hasn't hopped yet")
end)

test("no hop in the air, and bicycles hop on R3 too", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(10)
  w.launch(6)
  w.step(30, 0.5)
  local hops = w.st.hops
  w.press("rs", 10, 0.5)
  eq(w.st.hops, hops, "no push in mid-air")
  fake.reset()
  w = H.sim({kind = "bicycle"})
  w.step(30)
  w.rollTo(6)
  w.press("x", 10, 0.5)
  eq(w.st.hops, 0, "Square is the game's")
  w.press("rs", 10, 0.5)
  ok(w.st.hops > 0, "R3 hops it")
end)

test("a hop let go just past a ramp's lip still pops, on top of what the ramp gave", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(12)
  w.hold("rs", true)
  w.step(30, 0.5)
  w.launch(5)
  w.step(6, 0.5)  -- a tenth of a second in the air
  local before = w.st.v.z
  w.hold("rs", false)
  w.step(4, 0.5)
  ok(w.st.hops > 0, "it popped")
  ok(w.st.v.z > before + 2, "and the bike goes up faster for it: " .. before .. " to " .. w.st.v.z)
  -- half a second into a jump there is no hop left
  fake.reset()
  w = H.sim()
  w.step(30)
  w.rollTo(12)
  w.hold("rs", true)
  w.step(30, 0.5)
  w.launch(8)
  w.step(30, 0.5)
  w.hold("rs", false)
  w.step(4, 0.5)
  eq(w.st.hops, 0, "too late: nothing")
end)

test("a hop on a ramp teaches the hop nothing", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(10)
  w.hold("rs", true)
  w.step(30, 0.5)
  w.launch(9)  -- the ramp's lift, as the hop is let go at its lip
  w.step(1, 0.5)
  w.hold("rs", false)
  for _ = 1, 3 do
    w.st.v.z = w.st.v.z + 1.5  -- the ramp goes on lifting while the hop pushes
    w.step(1, 0.5)
  end
  w.step(200, 0.5)
  ok(w.st.hops > 0, "it hopped")
  ok(not w.logged("a hop asked for"), "and learnt nothing")
  ok(not w.store():find('"hop"', 1, true), "nothing kept")
end)

test("the hop is a push straight up at the bike's middle and nothing else: it turns nothing", function()
  for _, heading in ipairs({0, 90, 217}) do
    fake.reset()
    local w = H.sim({heading = heading})
    w.step(30)
    w.rollTo(12)
    local turns = w.st.turnPushes
    w.hold("rs", true)
    w.step(30, 0.5)
    w.hold("rs", false)
    local vx, vy = w.st.v.x, w.st.v.y
    w.step(3, 0.5)
    ok(w.st.hops > 0, "it hopped")
    ok(not w.st.badPush, "the push is the bike's own, at its middle, scaled by its mass")
    ok(math.abs(w.st.v.x - vx) < 0.2 and math.abs(w.st.v.y - vy) < 0.2, "straight up: nothing along the ground")
    w.step(150, 0.5, 0, 0.6, 1)  -- the stick pulled about all the way through the air
    eq(w.st.turnPushes, turns, "not one turning push, facing " .. heading)
    ok(w.st.driver, "landed on the wheels")
  end
end)

test("a hop out of a wheelie ends the wheelie as a jump does, and its metres still count", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(8)
  for _ = 1, 150 do w.step(1, 0.75, 0, 0, 1) end
  if state().wheelie ~= "wheelie" then
    for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  end
  eq(state().wheelie, "wheelie", "up")
  local metres = state().distance
  ok(metres > 5, "some metres in: " .. metres)
  w.press("rs", 30, 1)
  w.step(40, 0.5)
  eq(state().wheelie, nil, "the wheelie ended in the air")
  ok(w.logged("ended: air"), "as a jump ends it")
  local shown = state().shown
  ok(shown and shown.metres and shown.metres >= math.floor(metres), "and its metres are shown")
end)

test("a key can hop too (key_hop), and with the hop off neither the key nor the button does", function()
  local w = H.sim({config = H.with({key_hop = '"H"'})})
  w.step(30)
  w.rollTo(10)
  fake.key("H", true)
  w.step(30, 0.5)
  fake.key("H", false)
  w.step(4, 0.5)
  ok(w.st.hops > 0, "the key hops")
  fake.reset()
  w = H.sim({config = H.with({key_hop = '"H"', hop = false})})
  w.step(30)
  w.rollTo(10)
  fake.key("H", true)
  w.step(30, 0.5)
  fake.key("H", false)
  w.press("rs", 20, 0.5)
  w.step(30, 0.5)
  eq(w.st.hops, 0, "hop = false: nothing")
  eq(w.st.hide, 0, "and R3 is left to the game")
end)

test("R3 is kept from the game only while the mod has a use for it", function()
  local w = H.sim()
  w.step(30)
  eq(w.st.hide, 256, "on a bike with the hop on: R3 (SDL button 8) is the mod's")
  -- off the bike it is the game's again
  w.st.driver = false
  fake.enter(nil)
  w.step(30)
  eq(w.st.hide, 0, "on foot: nothing kept")
end)

-- The stick at LY (over zero: pulled back) for FRAMES, on THROTTLE and BRAKE.
local function stick(w, ly, frames, throttle, brake, lx) w.step(frames, throttle or 0.5, brake or 0, lx or 0, ly) end
local function flick(w, throttle, brake)
  stick(w, 1, 4, throttle, brake)
  stick(w, 0, 2, throttle, brake)
  stick(w, -1, 4, throttle, brake)
  stick(w, 0, 1, throttle, brake)
end
local function rolling(opts, v)
  fake.reset()
  local w = H.sim(opts)
  w.step(30)
  w.rollTo(v or 10)
  return w
end

test("the left stick flicked from bottom to top is a full hop, on every kind of bike and at any throttle", function()
  for kind, height in pairs({motorbike = 1.1, bicycle = 1.0, quad = 0.7}) do
    for _, throttle in ipairs({0, 0.5, 1}) do
      local w = rolling({kind = kind}, 8)
      flick(w, throttle)
      ok(w.st.hops == 2, kind .. " at " .. throttle .. " throttle: one hop, " .. w.st.hops .. " pushes")
      local top = peak(w, 120)
      ok(math.abs(top - height) < 0.25, kind .. " at " .. throttle .. " throttle: " .. top)
      ok(w.st.driver, "still on")
      eq(w.st.hops, 2, "and only the one")
    end
  end
end)

test("a second flick after landing hops again, and R3 still hops", function()
  local w = rolling()
  flick(w)
  w.step(120, 0.5, 0, 0, 0)
  flick(w)
  w.step(120, 0.5, 0, 0, 0)
  eq(w.st.hops, 4, "two hops")
  w.press("rs", 30, 0.5)
  w.step(4, 0.5)
  eq(w.st.hops, 6, "and R3")
end)

test("what isn't a flick doesn't hop: slow, top to bottom, half way, round the rim, let go", function()
  local w = rolling()
  stick(w, 1, 10) stick(w, 0, 14) stick(w, -1, 10)
  eq(w.st.hops, 0, "slow")
  stick(w, 0, 30) stick(w, -1, 4) stick(w, 0, 1) stick(w, 1, 4) stick(w, 0, 30)
  eq(w.st.hops, 0, "top to bottom")
  stick(w, 1, 4) stick(w, 0, 1) stick(w, -0.5, 6) stick(w, 0, 30)
  eq(w.st.hops, 0, "half way, as a stick let go can swing past its middle")
  stick(w, 1, 3) stick(w, 0, 3, 0.5, 0, 1) stick(w, -1, 4)
  eq(w.st.hops, 0, "round the rim")
end)

test("the flick is left alone in a wheelie and just after it, and on the brake", function()
  for _, guide in ipairs({false, true}) do
    local w = rolling({config = H.with({wheelie_guide = guide})}, 8)
    for i = 1, 90 do
      if guide then w.st.pitch, w.st.w.p = math.min(38, i * 3) * math.pi / 180, 0 end  -- (the game's own wheelie)
      stick(w, 1, 1, 1)
    end
    eq(state().wheelie, "wheelie", "up")
    stick(w, 0, 1, 0.3) stick(w, -1, 60, 0)  -- pushed hard forward to bring the front down
    eq(w.st.hops, 0, "the front is brought down, no hop, guide " .. tostring(guide))
  end
  local w = rolling(nil, 15)
  flick(w, 0, 0.8)
  w.step(30, 0, 0.8, 0, -1)
  eq(w.st.hops, 0, "the brake with the stick forward is a stoppie")
end)

test("no flick in the air, nor one begun there and ended on the ground", function()
  local w = rolling()
  w.launch(4)
  w.step(20, 0.5)
  while w.st.air do stick(w, w.st.v.z < -3.7 and 1 or 0, 1) end
  stick(w, -1, 4)
  eq(w.st.hops, 0, "nothing")
end)

test("hop_flick = false, or the hop off: the stick is only a stick", function()
  for _, k in ipairs({"hop_flick", "hop"}) do
    local w = rolling({config = H.with({[k] = false})})
    flick(w)
    w.step(5, 0.5)
    eq(w.st.hops, 0, k .. " off")
  end
end)

test("as the mod comes only the flick hops: R3 is the game's, on every kind of bike, and nothing says otherwise",
function()
  local shipped = dofile("tests/support/bikesim.lua")
  for _, kind in ipairs({"motorbike", "bicycle", "quad"}) do
    fake.reset()
    local w = shipped.sim({kind = kind, plugin = kind ~= "quad"})
    w.step(30)
    w.rollTo(8)
    eq(w.st.hide, 0, "no button is kept from the game")
    w.press("rs", 30, 0.5)
    w.step(30, 0.5)
    eq(w.st.hops, 0, "R3: no hop")
    flick(w)
    w.step(5, 0.5)
    eq(w.st.hops, 2, "the flick: a hop")
  end
end)
