-- Wheelies and stoppies, and the balance dial that keeps them going.
local H = dofile("tests/support/bikesim.lua")

-- the needle as it is with no assist: these tests are about the balance itself
local RAW = H.with({balance_assist = 0})

local function state() return fake.mod_vh.exports.state().bike end

-- a rider who keeps the needle on the green spot
local function balance(w, frames)
  for _ = 1, frames do
    local s = state()
    local b = s.needle and s.needle - (s.spot or 0)  -- the needle from the green spot
    if b and s.wheelie == "stoppie" then
      -- a stoppie is carried on the brake
      w.step(1, 0, math.max(0, math.min(1, (s.hold or 0.5) - b)), 0, math.max(-1, math.min(1, 3 * b)))
    elseif b then
      -- the throttle carries it (state().hold holds the balance point), the brake saves it, the stick trims
      w.step(1, math.max(0, math.min(1, (s.hold or 0.6) - b)), b > 0.5 and 1 or 0, 0, math.max(-1, math.min(1, -3 * b)))
    else
      w.step(1, 0.6, 0, 0, 0)
    end
    if not s.wheelie and not w.st.driver then return end
  end
end

local function upIntoWheelie(w)
  w.rollTo(8)
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 120 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  return state().wheelie == "wheelie" and state().needle ~= nil
end

test("throttle and the stick pulled back bring the front up to the balance meter", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w), "a wheelie with the meter showing")
  w.step(1, 0.55, 0, 0, 0)
  ok(w.pitch() > 20 and w.pitch() < 50, "the front up near the balance point: " .. w.pitch())
end)

test("the meter is a small round dial right of the bike: a layer, the green spot, the needle and the metres", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w), "a wheelie with the meter showing")
  local function dial()
    local layers, dots, metres = {}, {}, nil
    for _, d in ipairs(fake.draws) do
      if d.kind == "layer" then layers[#layers + 1] = d
      elseif d.kind == "gradient" and d.radius > 0 and d.w < 0.03 then dots[#dots + 1] = d
      elseif (d.kind == "text" or d.kind == "text_styled") and tostring(d.text):find("^%d+ m$") then metres = d end
    end
    return layers, dots, metres
  end
  w.step(1, 0.55, 0, 0, 0)
  local layers, dots, metres = dial()
  eq(#layers, 1, "the disc and its track: one layer")
  eq(#dots, 2, "the green spot and the needle")
  ok(metres, "the metres in its middle")
  local back = fake.layers[layers[1].layer]
  ok(#back >= 20, "the layer holds the disc and the dotted track: " .. #back)
  for _, d in ipairs(back) do
    ok(d.x > 0.55 and d.x + d.w < 0.67, "right of the bike, small: " .. d.x)
    ok(d.y > 0.45 and d.y + d.h < 0.7, "beside it, not at the bottom: " .. d.y)
    ok(math.abs(d.w * 16 / 9 - d.h) < 1e-6, "round on a 16:9 screen")
  end
  local green, needle = dots[1], dots[2]
  ok(green.w > needle.w, "the green spot is the bigger of the two")
  local n1, x1 = state().needle, needle.x
  local made = #fake.layers
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end       -- wide open, stick back: the needle runs to OVER
  local _, dots2 = dial()
  ok(state().needle > n1 + 0.1, "the needle moved: " .. n1 .. " to " .. state().needle)
  ok(dots2[2].x > x1, "and its dot went round to the right with it")
  eq(#fake.layers, made, "the layer is made once, not each frame")
end)

test("kept in the middle, a wheelie goes on, and its metres are counted on the dial", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w))
  balance(w, 60 * 8)
  local s = state()
  eq(s.wheelie, "wheelie", "still up after eight seconds")
  ok(w.st.driver, "still on the bike")
  ok(s.distance > 40, "distance " .. tostring(s.distance))
  ok(w.has(math.floor(s.distance) .. " m"), "the dial's middle shows them")
end)

test("left alone, the needle runs off within a few seconds and it gets livelier with time", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w))
  local frames = 0
  while state().wheelie and frames < 60 * 10 do w.step(1, 0.55, 0, 0, 0) frames = frames + 1 end
  ok(frames < 60 * 6, "the wheelie lasted " .. frames .. " frames with nobody balancing")
end)

test("the needle off the front end sets the front down gently: no crash, and the wheelie counts", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w))
  balance(w, 90)
  local guard = 0
  while state().wheelie and guard < 400 do w.step(1, 0.2, 0, 0, -1) guard = guard + 1 end
  eq(state().wheelie, nil, "the wheelie ended")
  w.step(120, 0.3)
  ok(w.st.driver, "still on the bike")
  ok(math.abs(w.pitch()) < 1, "both wheels down: " .. w.pitch())
  local s = state()
  ok(s.shown and s.shown.metres and s.shown.metres > 0 and not s.shown.lost, "its metres are shown")
end)

test("the needle off the back end loops the bike out, and the wheelie is lost", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w))
  balance(w, 30)
  local guard = 0
  while state().wheelie and guard < 300 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  local most = 0
  for _ = 1, 150 do
    w.st.mostPush = 0
    w.step(1, 1, 0, 0, 1)
    most = math.max(most, w.st.mostPush)
    if w.st.looped then break end
  end
  ok(w.st.looped, "over the back")
  ok(most < 0.3, "it tips over, it isn't thrown: " .. most)
  eq(w.st.airFrames, 0, "and never leaves the ground")
  ok(w.logged("ended: loop"), "off the back end")
  eq(state().best.wheelie, 0, "and it doesn't count")
end)

test("with loop_out off the needle off the back only brings the front down", function()
  local w = H.sim({config = H.with({loop_out = false, balance_assist = 0})})
  w.step(30)
  ok(upIntoWheelie(w))
  local guard = 0
  while state().wheelie and guard < 300 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  w.step(90, 0.3)
  ok(w.st.driver and not w.st.looped, "no loop out")
end)

test("a hard brake with the stick forward lifts the back: a stoppie with its own meter", function()
  local w = H.sim({config = RAW})
  w.step(30)
  w.rollTo(16)
  local guard = 0
  while not state().wheelie and guard < 90 do w.step(1, 0, 1, 0, -1) guard = guard + 1 end
  eq(state().wheelie, "stoppie")
  ok(w.pitch() < -5, "the back up: " .. w.pitch())
  guard = 0
  while state().wheelie and guard < 300 do
    local s = state()
    w.step(1, 0, 0.6, 0, s.needle and math.max(-1, math.min(1, s.needle * 3)) or -1)
    guard = guard + 1
  end
  ok(w.st.driver, "still on the bike")
  ok(w.speed() < 3, "it ended as the bike stopped: " .. w.speed())
end)

test("the dial is there from a stoppie's first moment, on a short press of the brake too", function()
  local w = H.sim({config = RAW})
  w.step(30)
  w.rollTo(18)
  local guard = 0
  while not state().wheelie and guard < 90 do w.step(1, 0, 0.85, 0, -1) guard = guard + 1 end
  eq(state().wheelie, "stoppie")
  w.step(2, 0, 0.85, 0, -1)
  eq(state().needle, nil, "the back is still on its way up")
  ok(state().dial, "and the dial shows it coming")
  ok(w.has(" m"), "drawn")
  -- the brake let go before the back is up at the meter: the stoppie ends, and it had its dial
  guard = 0
  while state().wheelie and guard < 200 do w.step(1, 0, 0, 0, 0) guard = guard + 1 end
  eq(state().wheelie, nil, "down again")
end)

test("a stoppie goes by the wheelie's rules: asked for with the stick, its spot comes down with the speed", function()
  -- a hard stop alone, the stick at rest, is no stoppie
  local w = H.sim({config = H.CONFIG})
  w.step(30)
  w.rollTo(20)
  for _ = 1, 60 do
    w.step(1, 0, 1, 0, 0)
    ok(state().wheelie ~= "stoppie", "braking without the stick is only braking")
  end
  -- the brake with the stick forward is one, and its green spot is up the meter while the bike is fast
  fake.reset()
  w = H.sim({config = H.CONFIG})
  w.step(30)
  w.rollTo(22)
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 120 do w.step(1, 0, 1, 0, -1) guard = guard + 1 end
  eq(state().wheelie, "stoppie")
  ok(math.abs(state().spot - state().needle) <= 0.16, "the spot starts within the needle's reach")
  local fast, vFast = state().spot, w.speed()
  -- kept on the spot with the brake, the spot is lower the slower the bike
  guard = 0
  while w.speed() > 4 and guard < 150 do balance(w, 1) guard = guard + 1 end
  eq(state().wheelie, "stoppie", "it is still up at " .. w.speed())
  ok(w.speed() < vFast - 5, "the bike has slowed: " .. vFast .. " to " .. w.speed())
  ok(state().spot < fast - 0.05, "and the spot has come down with it: " .. fast .. " to " .. state().spot)
  -- the brake carries it: off the brake the needle drops
  local was = state().needle
  for _ = 1, 12 do if state().wheelie then w.step(1, 0, 0, 0, 0) end end
  ok(was - (state().needle or -1) > 0.05, "off the brake it comes down: " .. was .. " to " .. tostring(state().needle))
end)

test("the difficulty makes the needle livelier", function()
  local function lasts(diff)
    fake.reset()
    local w = H.sim({config = H.with({balance_difficulty = diff, balance_assist = 0})})
    w.step(30)
    ok(upIntoWheelie(w))
    local frames = 0
    while state().wheelie and frames < 60 * 12 do w.step(1, 0.55, 0, 0, 0) frames = frames + 1 end
    return frames
  end
  ok(lasts(2.0) < lasts(0.4), "hard runs off sooner")
end)

test("quads and bicycles wheelie too, at their own balance point", function()
  for _, k in ipairs({"quad", "bicycle"}) do
    fake.reset()
    local w = H.sim({kind = k, config = RAW})
    w.step(30)
    ok(upIntoWheelie(w), k .. " wheelie")
    balance(w, 60 * 3)
    eq(state().wheelie, "wheelie", k .. " still up")
  end
end)

test("a game that takes the pushes weaker or stronger still holds the wheelie", function()
  for _, k in ipairs({0.4, 2.5}) do
    fake.reset()
    local w = H.sim({turnGain = k, gameLift = 4, config = RAW})
    w.step(30)
    ok(upIntoWheelie(w), "up, at " .. k)
    balance(w, 60 * 5)
    eq(state().wheelie, "wheelie", "still up at " .. k)
  end
end)

for _, kind in ipairs({"motorbike", "quad", "bicycle"}) do
  test("the wheelie assist holds a wheelie by itself on the throttle, and lets it down when you let go: " .. kind,
  function()
    local w = H.sim({kind = kind, config = H.with({balance_assist = 100})})
    w.step(30)
    w.rollTo(8)
    -- the stick held back and full throttle for three seconds: what a rider who wants a wheelie does
    local top = 0
    for _ = 1, 180 do
      w.step(1, 1, 0, 0, 1)
      top = math.max(top, w.pitch())
    end
    eq(state().wheelie, "wheelie", "still up after three seconds of stick back and full throttle")
    ok(top < 60, "never near going over: " .. top)
    -- the stick let go, some throttle: ten seconds with nobody balancing
    w.step(600, 0.6, 0, 0, 0)
    eq(state().wheelie, "wheelie", "held for ten seconds with the stick let go")
    ok(math.abs(state().needle) < 0.5, "near the middle: " .. tostring(state().needle))
    eq(w.st.airFrames, 0, "never off the ground")
    -- off the throttle: the front comes down by itself, gently
    local guard = 0
    while state().wheelie and guard < 300 do w.step(1, 0, 0, 0, 0) guard = guard + 1 end
    eq(state().wheelie, nil, "down within five seconds of letting go (" .. guard .. " frames)")
    w.step(90, 0.3)
    ok(w.st.driver, "still on")
    ok(math.abs(w.pitch()) < 2, "both wheels down")
  end)
end

test("the throttle carries the wheelie: wide open it goes over, held it holds, shut it drops, the brake saves it",
function()
  local function up()
    local w = H.sim({config = RAW})
    w.step(30)
    ok(upIntoWheelie(w))
    balance(w, 90)
    return w
  end
  -- the holding throttle, stick let go: the needle on the green spot stays by it for half a second (after that it
  -- has run off by itself, as a needle does, and the rider is back at work)
  local w = up()
  balance(w, 150)
  local hold = state().hold
  ok(hold >= 0.3 and hold <= 0.95, "the throttle he has been riding on: " .. tostring(hold))
  local v = w.st.s
  for _ = 1, 30 do w.st.s = v w.step(1, state().hold, 0, 0, 0) end  -- (at a steady speed: the spot stays about put)
  eq(state().wheelie, "wheelie", "the holding throttle holds it")
  ok(math.abs(state().needle - state().spot) < 0.35, "near the spot: " .. state().needle .. " / " .. state().spot)
  -- wide open, stick let go: over the back
  local guard = 0
  while state().wheelie and guard < 240 do w.step(1, 1, 0, 0, 0) guard = guard + 1 end
  eq(state().wheelie, nil, "wide open it goes over")
  ok(w.logged("ended: loop"), "off the back end")
  ok(guard > 20, "not at once: " .. guard .. " frames")
  -- shut: the front drops
  fake.reset()
  w = up()
  guard = 0
  while state().wheelie and guard < 240 do w.step(1, 0, 0, 0, 0) guard = guard + 1 end
  ok(w.logged("ended: fall"), "throttle shut, the front comes down")
  -- a quarter of the throttle is too little, even with the stick held right back
  fake.reset()
  w = up()
  guard = 0
  while state().wheelie and guard < 360 do w.step(1, 0.25, 0, 0, 1) guard = guard + 1 end
  ok(w.logged("ended: fall"), "a quarter throttle and the stick back: the front comes down")
  -- going over, the brake brings it back
  fake.reset()
  w = up()
  guard = 0
  while (state().needle or 1) < 0.7 and guard < 240 do w.step(1, 1, 0, 0, 0) guard = guard + 1 end
  ok(state().wheelie and state().needle >= 0.7, "nearly over")
  w.step(24, 0, 1, 0, 0)
  ok(state().wheelie and state().needle < 0.5, "the brake brings it back: " .. tostring(state().needle))
  -- and Cross is a brake too
  guard = 0
  while (state().needle or 1) < 0.7 and guard < 240 do w.step(1, 1, 0, 0, 0) guard = guard + 1 end
  w.hold("a", true)
  w.step(24, 0, 0, 0, 0)
  w.hold("a", false)
  ok(state().wheelie and state().needle < 0.5, "and so does Cross: " .. tostring(state().needle))
end)

test("the green spot goes with the speed: up the meter when fast, back down when slow, and the bike with it", function()
  local function ride(speed)
    fake.reset()
    local w = H.sim({config = H.with({balance_assist = 0})})
    w.step(30)
    ok(upIntoWheelie(w))
    local spots, pitches, lo, hi = 0, 0, 1, -1
    for i = 1, 600 do
      w.st.s = speed  -- (held at this speed, whatever the throttle does)
      balance(w, 1)
      local s = state()
      if not s.wheelie then break end
      if i > 180 then lo, hi = math.min(lo, s.spot), math.max(hi, s.spot) end  -- (once it is up from its start)
      if i > 300 then spots, pitches = spots + s.spot / 300, pitches + w.pitch() / 300 end
    end
    eq(state().wheelie, "wheelie", "followed for ten seconds at " .. speed .. " m/s")
    return spots, pitches, lo, hi
  end
  local slowSpot, slowPitch, lo1, hi1 = ride(7)
  local fastSpot, fastPitch, lo2, hi2 = ride(24)
  ok(slowSpot < -0.25, "slow: the spot is down the meter: " .. slowSpot)
  ok(fastSpot > 0.2, "fast: up the meter: " .. fastSpot)
  ok(fastPitch > slowPitch + 6, "and the nose rides higher fast than slow: " .. fastPitch .. " / " .. slowPitch)
  ok(hi1 - lo1 > 0.03 and hi2 - lo2 > 0.03, "it wanders a little as the wheelie goes on")
  ok(math.min(lo1, lo2) >= -0.56 and math.max(hi1, hi2) <= 0.56, "and stays clear of the ends")
end)

test("the spot starts where the speed has it, the needle runs away from it, and full assist follows it", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w))
  ok(math.abs(state().spot - state().needle) <= 0.36, "it starts near the bike: " .. state().spot)
  -- fast, the spot is up the meter from the wheelie's first moment (not crept up there by the clock), and the
  -- mod's help brings the front up nearer to it
  fake.reset()
  w = H.sim({config = H.with({balance_assist = 0})})
  w.step(30)
  w.rollTo(24)
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 160 do
    w.st.s = 24
    w.step(1, 1, 0, 0, 1)
    guard = guard + 1
  end
  ok(state().needle, "a wheelie at speed")
  ok(state().spot > -0.1, "at 24 m/s the spot starts well up the meter: " .. tostring(state().spot))
  ok(state().needle > -0.45, "and the front is brought up nearer to it: " .. tostring(state().needle))
  for _ = 1, 50 do
    w.st.s = 24
    if state().wheelie then w.step(1, state().needle < state().spot and 1 or 0, 0, 0, 1) end
  end
  ok(state().wheelie and state().spot > 0.2, "within a second it is where 24 m/s has it: " .. tostring(state().spot))
  -- full assist: on the throttle the needle goes with the spot by itself
  fake.reset()
  w = H.sim({config = H.with({balance_assist = 100})})
  w.step(30)
  ok(upIntoWheelie(w))
  local worst = 0
  for i = 1, 480 do
    w.step(1, state().hold or 0.6, 0, 0, 0)
    if i > 120 and state().wheelie then worst = math.max(worst, math.abs(state().needle - state().spot)) end
  end
  eq(state().wheelie, "wheelie", "it holds")
  ok(worst < 0.2, "in the green all the way: " .. worst)
end)

test("more gas is more nose at any difficulty: under the spot the full throttle always lifts the needle", function()
  for _, level in ipairs({3, 8, 10}) do
    fake.reset()
    local w = H.sim({config = H.with({wheelie_difficulty = level})})
    w.step(30)
    w.rollTo(24)
    local guard = 0
    while not (state().wheelie and state().needle) and guard < 160 do
      w.st.s = 24
      w.step(1, 1, 0, 0, 1)
      guard = guard + 1
    end
    ok(state().needle, "a wheelie at speed, level " .. level)
    ok(math.abs(state().spot - state().needle) <= 0.16, "the spot starts within the needle's reach: " .. state().spot)
    -- kept near the spot for a few seconds (the needle is livelier by then), then let drop well under it
    guard = 0
    while state().wheelie and guard < 300 do
      w.st.s = 24
      w.step(1, state().needle < state().spot and 1 or 0, 0, 0, 1)
      guard = guard + 1
    end
    guard = 0
    while state().wheelie and state().needle - state().spot > -0.4 and guard < 120 do
      w.st.s = 24
      w.step(1, 0, 0, 0, 0)
      guard = guard + 1
    end
    ok(state().wheelie and state().needle - state().spot <= -0.4, "well under the spot, level " .. level)
    local was = state().needle
    for _ = 1, 30 do
      w.st.s = 24
      if state().wheelie then w.step(1, 1, 0, 0, 1) end
    end
    ok(state().wheelie and state().needle > was + 0.1,
      "level " .. level .. ": wide open it comes back up: " .. was .. " to " .. tostring(state().needle))
  end
end)

test("the stick: a flick counts at once and fades, held back it helps a little, pushed forward it pulls the front down",
function()
  local function up()
    fake.reset()
    local w = H.sim({config = RAW})
    w.step(30)
    ok(upIntoWheelie(w))
    balance(w, 150)
    for _ = 1, 30 do w.step(1, state().hold, 0, 0, 0) end  -- the stick let go for a moment
    return w
  end
  -- pulled back: at once it counts for a lot, held it counts for a little
  local w = up()
  w.step(2, state().hold, 0, 0, 1)
  local flick = state().weight
  ok(flick > 0.9, "the flick: " .. tostring(flick))
  local guard = 0
  while state().wheelie and guard < 90 do w.step(1, math.max(0, state().hold - 0.25), 0, 0, 1) guard = guard + 1 end
  if state().wheelie then
    ok(state().weight < 0.45 and state().weight > 0.25, "held back: " .. tostring(state().weight))
  end
  -- pushed forward on the holding throttle: the front comes down, within a second
  w = up()
  local was = state().needle
  guard = 0
  while state().wheelie and guard < 120 do
    w.step(1, state().hold, 0, 0, -1)
    guard = guard + 1
    if guard == 12 and state().wheelie then
      ok(state().needle < was - 0.25, "a fifth of a second on, the needle is well down: " .. state().needle)
    end
  end
  ok(w.logged("ended: fall"), "the stick forward takes the wheelie down")
  ok(guard <= 60, "within a second: " .. guard .. " frames")
end)

test("speeding up the spot climbs, slowing down it comes back down, and a rider who follows it stays up", function()
  local w = H.sim({config = H.with({balance_assist = 0})})
  w.step(30)
  ok(upIntoWheelie(w))
  local v = 10
  local function ride(frames, to)
    for _ = 1, frames do
      v = v + math.max(-2.5 / 60, math.min(2.5 / 60, to - v))  -- (gaining or losing 2.5 m/s2, as the game's bike)
      w.st.s = v
      balance(w, 1)
    end
    return state().spot
  end
  local slow = ride(300, 10)
  local fast = ride(480, 22)
  eq(state().wheelie, "wheelie", "still up after speeding up")
  ok(fast > slow + 0.35, "the spot climbed with the speed: " .. slow .. " to " .. fast)
  local back = ride(480, 10)
  eq(state().wheelie, "wheelie", "still up after slowing down")
  ok(back < fast - 0.35, "and came back down with it: " .. fast .. " to " .. back)
  -- (and while the bike is gaining speed the spot is further up than the speed alone has it; losing, further down)
  v = 16 ride(240, 16)
  local at16 = state().spot
  ride(60, 19)
  local lead = state().spot - (at16 + 0.04 * (v - 16))
  ok(lead > 0.04, "gaining speed the spot leads: " .. lead)
end)

test("a wheelie is the rider's doing: the front in the air off a bump or a jump starts none without the stick",
function()
  local w = H.sim({config = RAW})
  w.step(30)
  w.rollTo(10)
  -- the front kicked up by a bump, the stick let alone
  w.st.pitch, w.st.w.p = 14 * math.pi / 180, 1.0
  local started = false
  for _ = 1, 90 do
    w.step(1, 0.7, 0, 0, 0)
    started = started or state().wheelie ~= nil
  end
  ok(not started, "no wheelie, no meter")
  ok(w.pitch() < 3, "and the front is back down by itself: " .. w.pitch())
  -- the same with the stick pulled back: a wheelie
  w.st.pitch, w.st.w.p = 14 * math.pi / 180, 1.0
  w.step(6, 1, 0, 0, 1)
  eq(state().wheelie, "wheelie", "with the stick back it is one")
end)

test("a wheelie that has ended isn't caught again with the stick still held back: the front goes down", function()
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w))
  balance(w, 120)
  -- the throttle shut, the stick kept back: it falls off the meter's low end
  local guard = 0
  while state().wheelie and guard < 240 do w.step(1, 0, 0, 0, 1) guard = guard + 1 end
  ok(w.logged("ended: fall"), "it fell")
  local up = w.pitch()
  -- full throttle and the stick still back at once: no catching it on its way down
  local caught = false
  for _ = 1, 12 do
    w.step(1, 1, 0, 0, 1)
    caught = caught or state().wheelie ~= nil
  end
  ok(not caught, "not caught again")
  ok(w.pitch() < up - 8, "the front is on its way down, and fast: " .. up .. " to " .. w.pitch())
  -- the stick let go and pulled afresh: a new wheelie
  w.step(3, 1, 0, 0, 0)
  guard = 0
  while not state().wheelie and guard < 120 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  eq(state().wheelie, "wheelie", "pulled afresh it starts again")
end)

test("harder to start at a higher difficulty: the help ends lower, and the throttle has to carry it up from there",
function()
  local function start(level)
    fake.reset()
    local w = H.sim({config = H.with({wheelie_difficulty = level})})
    w.step(30)
    ok(upIntoWheelie(w), "up at level " .. level)
    return w, state().needle
  end
  local _, easy = start(3)
  local w, hard = start(8)
  ok(easy < -0.15, "even the easy one starts under the middle: " .. easy)
  ok(hard < easy - 0.1, "the hard one lower still: " .. hard .. " / " .. easy)
  -- on the holding throttle only, the stick let go: the spot leaves and the wheelie falls back
  local guard = 0
  while state().wheelie and guard < 240 do w.step(1, state().hold, 0, 0, 0) guard = guard + 1 end
  ok(w.logged("ended: fall"), "not fed, it falls back")
  -- fed and followed, it is carried up to the spot
  w = start(8)
  balance(w, 240)
  eq(state().wheelie, "wheelie", "fed, it is up")
  ok(math.abs(state().needle - state().spot) < 0.3, "and on the spot")
end)

test("a mistake costs more the harder it is: away from the spot the needle runs faster, and not at the easy levels",
function()
  -- the needle a good way under the spot, the throttle held and the stick let go: how long until it is off the end
  local function fallsIn(level)
    fake.reset()
    local w = H.sim({config = H.with({wheelie_difficulty = level, balance_assist = 0})})
    w.step(30)
    ok(upIntoWheelie(w))
    balance(w, 240)
    local v, guard = w.st.s, 0
    -- pushed off the spot by the stick, then left alone on the holding throttle
    while state().wheelie and state().needle - state().spot > -0.3 and guard < 120 do
      w.st.s = v
      w.step(1, state().hold, 0, 0, -0.5)
      guard = guard + 1
    end
    local n = 0
    while state().wheelie and n < 600 do
      w.st.s = v
      w.step(1, state().hold, 0, 0, 0)
      n = n + 1
    end
    return n
  end
  local easy, normal, hard = fallsIn(3), fallsIn(5), fallsIn(9)
  ok(hard < normal and normal < easy, "sooner the harder it is: " .. easy .. " / " .. normal .. " / " .. hard)
  ok(hard < easy * 0.6, "and a good deal sooner at the top: " .. easy .. " / " .. hard)
end)

test("the brake can be used a little: a light press on the spot eases the front down, it doesn't put it down",
function()
  local function press(brake, frames)
    fake.reset()
    local w = H.sim({config = RAW})
    w.step(30)
    ok(upIntoWheelie(w))
    balance(w, 240)
    local v, was = w.st.s, state().needle
    for _ = 1, frames do
      w.st.s = v
      w.step(1, state().hold or 0.5, brake, 0, 0)
    end
    return state().wheelie and was - state().needle, state().wheelie
  end
  local none = press(0, 18)  -- (what the needle does by itself in that third of a second)
  local light, up1 = press(0.4, 18)
  local full, up2 = press(1, 18)
  ok(up1 and up2, "a third of a second of brake doesn't end a wheelie that was on the spot")
  ok(light - none < 0.12, "a light press hardly moves the needle: " .. tostring(light - none))
  ok(full - none > light - none + 0.1 and full - none < 0.45, "a full one eases it down, no more: " ..
    tostring(full - none))
end)

test("the rider chooses the speed: the needle is held by the throttle he has been riding on, a little or a lot",
function()
  -- (a sanchez's rides in the game: shut it loses 2 m/s2, on a third it keeps its speed, on three quarters it
  -- gains 1 to 3. A needle that stands still on one throttle only, a half and more, has the bike always gaining,
  -- and a steady three quarters takes the needle up and over.)
  -- a wheelie begins on a throttle the bike about keeps its speed on, the stick held back
  local w = H.sim({config = RAW})
  w.step(30)
  ok(upIntoWheelie(w))
  w.step(1, 0.5, 0, 0, 1)
  local first = state().hold - 0.35 / 2.0  -- (the stick held back is worth so much throttle to the needle)
  ok(first >= 0.25 and first <= 0.6, "it begins on about the throttle that keeps the speed: " .. first)
  -- (with the full assist, so the needle stays by the spot whatever the throttle: this is about what holds it)
  local function cruise(throttle, seconds)
    fake.reset()
    local sim = H.sim({config = H.with({balance_assist = 100})})
    sim.step(30)
    ok(upIntoWheelie(sim))
    for _ = 1, seconds * 60 do
      sim.st.s = 14
      if state().wheelie then sim.step(1, throttle, 0, 0, 0) end
    end
    return sim
  end
  cruise(0.35, 5)
  eq(state().wheelie, "wheelie", "a wheelie rides on a third of the throttle")
  ok(math.abs(state().hold - 0.35) < 0.04, "and that is what holds the needle by then: " .. tostring(state().hold))
  cruise(0.8, 5)
  eq(state().wheelie, "wheelie", "and on four fifths")
  ok(math.abs(state().hold - 0.8) < 0.04, "which holds it then: " .. tostring(state().hold))
  -- not in its first second: the full throttle that brought the front up isn't what he rides on
  local sim = cruise(1, 0)
  local at = state().hold
  sim.step(30, 1, 0, 0, 0)
  eq(state().hold, at, "the first half second on the full throttle moves nothing")
  -- whatever he has been riding on, wide open the nose comes up and shut it drops as fast as it ever did
  for _, throttle in ipairs({0.2, 0.8}) do
    sim = cruise(throttle, 5)
    local was = state().needle
    for _ = 1, 12 do if state().wheelie then sim.step(1, 1, 0, 0, 0) end end
    ok(not state().wheelie or state().needle > was + 0.05, "the full throttle lifts it after " .. throttle)
    fake.reset()
    sim = H.sim({config = RAW})
    sim.step(30)
    ok(upIntoWheelie(sim))
    for _ = 1, 240 do
      local st = state()
      if st.wheelie then sim.step(1, st.needle < st.spot and throttle + 0.3 or throttle - 0.2, 0, 0, 1) end
    end
    if state().wheelie then
      was = state().needle
      sim.step(12, 0, 0, 0, 0)
      ok(not state().wheelie or state().needle < was - 0.2, "shut it drops after " .. throttle .. ": " ..
        tostring(state().needle and state().needle - was))
    end
  end
end)

test("the green spot goes on up with the speed over 94 km/h", function()
  local w = H.sim({config = H.with({balance_assist = 100})})
  w.step(30)
  w.rollTo(24)
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 160 do
    w.st.s = 24
    w.step(1, 1, 0, 0, 1)
    guard = guard + 1
  end
  local function spotAt(v)
    for _ = 1, 300 do
      w.st.s = v
      if state().wheelie then w.step(1, state().hold, 0, 0, 0) end
    end
    return state().spot
  end
  local at26, at36 = spotAt(26), spotAt(36)
  ok(at26 and at36 and at36 > at26 + 0.05,
    "higher at 130 km/h than at 94: " .. tostring(at26) .. ", " .. tostring(at36))
end)
