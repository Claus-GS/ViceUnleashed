-- The add-ons to the gearbox: rev-matched downshifts, launch control, the stall, engine braking (a real push now, not
-- the speed cap), and the handbrake drift assist; and the checks that turn a push off if the game takes it wrongly.
local H = dofile("tests/support/carsim.lua")
local T = H.T

-- In gear G at about SHARE of the gear below's top speed, the needle settled, the throttle in a little. Returns the
-- pushes so far (braking down to the speed, engine braking pushes too).
local function cruise(w, g, share)
  H.upTo(w, g)
  local guard = 0
  while w.st.speed > T[g - 1] * share and guard < 600 do w.step(1, 0, 0.5) guard = guard + 1 end
  while w.st.speed < T[g - 1] * share and guard < 1200 do w.step(1, 1) guard = guard + 1 end
  w.step(20, 0.3)
  return w.st.pushes, w.st.pushed
end

local function shakes(len, strength)
  local n = 0
  for _, c in ipairs(fake.called("PAD::SET_CONTROL_SHAKE")) do
    if c.args[2] == len and c.args[3] == strength then n = n + 1 end
  end
  return n
end

-- ---- rev-matching

test("a rev-matched downshift keeps the drive, blips the pad lightly and gives no jolt", function()
  local w = H.sim()
  fake.enter(w.car)
  local n = cruise(w, 3, 0.85)
  local before = w.st.speed
  w.press("x")
  eq(w.gear(), "2", "down to second")
  ok(w.st.speed > before + 0.1, string.format("still driving through the shift: %.2f -> %.2f", before, w.st.speed))
  w.step(30, 1)
  eq(w.st.pushes, n, "no push against the car")
  eq(shakes(40, 110), 1, "one light tick on the pad")
  ok(not w.st.badPush, "pushes are impulses in the car's axes, by its mass")
end)

test("with rev-matching off, a downshift has its gap and then a jolt, harder the further the revs had to rise",
  function()
  local function jolt(share)
    fake.reset()
    local w = H.sim({config = H.with({rev_match = false})})
    fake.enter(w.car)
    local n, sum = cruise(w, 3, share)
    local before = w.st.speed
    w.press("x")
    ok(w.st.speed <= before + 0.05, string.format("no drive in the gap: %.2f -> %.2f", before, w.st.speed))
    eq(w.st.pushes, n, "no jolt during the gap")
    w.step(40, 1)
    local pushes = w.st.pushes - n
    ok(pushes >= 10 and pushes <= 18, "the jolt is spread over a quarter of a second: " .. pushes)
    eq(shakes(40, 110), 0, "no blip")
    return sum - w.st.pushed
  end
  local high, low = jolt(0.95), jolt(0.55)
  -- third at 95 % of second's top is at 0.70 of its own: the revs rise 0.25 of the range, times 4 m/s
  ok(high > 0.8 and high < 1.2, string.format("a firm jolt from high revs: %.2f m/s", high))
  ok(low > 0.3 and low < high * 0.7, string.format("a lighter one from lower revs: %.2f m/s", low))
end)

test("with the clutch in, a downshift has neither blip nor jolt", function()
  local w = H.sim({config = H.with({clutch = true, rev_match = false})})
  fake.enter(w.car)
  local n = cruise(w, 3, 0.85)
  fake.pad_state.lb = true
  w.step(3, 0.3)
  w.press("x")
  fake.pad_state.lb = false
  w.step(40, 1)
  eq(w.gear(), "2", "down to second")
  eq(w.st.pushes, n, "no jolt")
end)

-- ---- engine braking

test("engine braking is a push against the car off the throttle: as much as asked, most in a low gear", function()
  local function coast(g)
    fake.reset()
    local w = H.sim()
    fake.enter(w.car)
    if g > 1 then H.upTo(w, g) end
    local guard = 0
    while w.st.speed < T[g] * 0.9 and guard < 3000 do w.step(1, 1) guard = guard + 1 end
    w.step(60, 0)
    ok(not w.st.badPush, "pushes are impulses in the car's axes, by its mass")
    ok(w.st.cap == 0 or w.st.cap >= w.st.speed - 0.01, "not through the speed cap: " .. w.st.cap)
    return -w.st.pushed, w.st.pushes
  end
  local first, n = coast(1)
  ok(n >= 58, "a push each frame: " .. n)
  -- 1.5 m/s per second at the top of first, by the share of the gear's range the car is at (about 0.85 here)
  ok(first > 1.1 and first < 1.4, string.format("first gear: %.2f m/s in a second", first))
  local fifth = coast(5)
  ok(fifth > 0.3 and fifth < first * 0.5, string.format("much less in fifth: %.2f m/s in a second", fifth))
end)

test("no engine braking with the throttle in, with the clutch in, in a deep slide, in the air, or turned off",
  function()
  local function pushes(config, how)
    fake.reset()
    local w = H.sim({config = config})
    fake.enter(w.car)
    w.step(60 * 4, 1)
    local before = w.st.pushes
    how(w)
    return w.st.pushes - before
  end
  ok(pushes(nil, function(w) w.step(60, 0) end) > 50, "the usual: off the throttle it pushes")
  eq(pushes(nil, function(w) w.step(60, 0.5) end), 0, "throttle in")
  eq(pushes(H.with({clutch = true}), function(w) fake.pad_state.lb = true w.step(60, 0) end), 0, "clutch in")
  eq(pushes(nil, function(w) w.st.wheels = false w.step(60, 0) end), 0, "in the air")
  eq(pushes(H.with({engine_braking = 0.0}), function(w) w.step(60, 0) end), 0, "turned off")
  local slide = pushes(nil, function(w)
    w.st.travel = {x = 1, y = 0}  -- the car goes sideways: the nose is a quarter turn from where it's going
    w.step(30, 0)
    local n = w.st.pushes
    w.step(60, 0)
    eq(w.st.pushes, n, "sideways")
  end)
  ok(slide < 30, "and it fades out as the slide deepens: " .. slide)
end)

test("the log says what engine braking asked for and what the car did, a few times", function()
  local w = H.sim()
  fake.enter(w.car)
  for _ = 1, 6 do
    w.step(60 * 4, 1)
    w.step(60 * 3 + 5, 0)
  end
  eq(w.count("engine braking asked for"), 3, "three lines, no more")
  local line
  for _, l in ipairs(fake.logs) do if tostring(l):find("engine braking asked for", 1, true) then line = l break end end
  local asked, got = tostring(line):match("asked for ([%d%.]+) m/s2, the car slowed ([%d%.]+) m/s2")
  ok(tonumber(asked) > 0.5 and tonumber(got) > tonumber(asked), "asked " .. asked .. ", got " .. got)
end)

test("a push that the game takes hundreds of times too strongly is found out on the second, and pushing stops",
  function()
  local w = H.sim({pushGain = 300})
  fake.enter(w.car)
  w.step(60 * 4, 1)
  local before = w.st.speed
  w.step(60, 0)
  ok(w.st.pushes <= 3, "stopped after the second: " .. w.st.pushes)
  ok(w.logged("engine braking, the downshift jolt and left-foot braking are off"), "the log says so")
  ok(w.st.speed > 2, string.format("the car still rolls: %.1f -> %.1f", before, w.st.speed))
end)

test("one odd frame (a hitch, a knock the game didn't report) doesn't turn the pushes off; nor two far apart",
  function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 4, 1)
  w.step(10, 0)
  w.st.speed = w.st.speed - 5  -- nothing hit, as far as the game says
  w.step(90, 1)
  w.step(10, 0)
  w.st.speed = w.st.speed - 5  -- and again, well over a second later
  w.step(60 * 3, 1)
  local before = w.st.pushes
  w.step(30, 0)
  ok(w.st.pushes > before + 20, "engine braking carries on")
  ok(not w.logged("are off until the mod is loaded again"), "nothing turned off")
end)

test("a crash while engine braking isn't taken for a push gone wrong", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 4, 1)
  w.step(10, 0)
  w.st.speed, w.st.hit = w.st.speed - 10, true  -- into a wall
  w.step(2, 0)
  w.st.hit = false
  w.step(60 * 3, 1)
  local before = w.st.pushes
  w.step(30, 0)
  ok(w.st.pushes > before + 20, "engine braking carries on")
  ok(not w.logged("are off until the mod is loaded again"), "nothing turned off")
end)

-- ---- the stall

test("pulling away in third stalls the engine; back in second it cranks and starts", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(2)
  w.press("b")
  w.press("b")
  eq(w.gear(), "3", "in third")
  w.step(20, 1)
  ok(not w.label("STALLED"), "not at once")
  w.step(60 * 2, 1)
  ok(w.label("STALLED"), "the panel says STALLED")
  ok(w.st.speed < 0.5, "and the car stays where it is with the throttle down: " .. w.kmh())
  eq(shakes(220, 200), 1, "one thud on the pad")
  eq(w.st.power, 1, "no extra power")
  w.press("x")
  w.step(20, 1)
  ok(w.label("STALLED"), "still cranking a third of a second later")
  w.step(30, 1)
  ok(not w.label("STALLED"), "started")
  w.step(60 * 2, 1)
  ok(w.st.speed > 8, "and away in second: " .. w.kmh())
end)

test("braking to a stop in fourth stalls; the clutch starts it again", function()
  local w = H.sim({config = H.with({clutch = true})})
  fake.enter(w.car)
  H.upTo(w, 4)
  w.step(30, 1)
  ok(not w.label("STALLED"), "running at speed")
  local guard = 0
  while w.st.speed > 0.5 and guard < 60 * 30 do w.step(1, 0, 0.3) guard = guard + 1 end
  ok(w.label("STALLED"), "stalled as it came to the stop")
  w.step(30, 0)
  ok(w.label("STALLED"), "and stays stalled, standing")
  fake.pad_state.lb = true
  w.step(50, 0)
  ok(not w.label("STALLED"), "the clutch in: started again")
end)

test("no stall in first or second, with the stall off, or with the bog off", function()
  local function stalled(config, shifts)
    fake.reset()
    local w = H.sim({config = config})
    fake.enter(w.car)
    w.step(2)
    for _ = 1, shifts do w.press("b") end
    w.step(60 * 2, 1)
    return w.label("STALLED") ~= nil
  end
  ok(stalled(nil, 2), "the usual: third stalls")
  ok(not stalled(nil, 0), "first")
  ok(not stalled(nil, 1), "second")
  ok(not stalled(H.with({stall = false}), 4), "stall off")
  ok(not stalled(H.with({lug = false}), 4), "bog off")
end)

test("a stalled car can still be reversed", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(2)
  w.press("b")
  w.press("b")
  w.step(60, 1)
  ok(w.label("STALLED"), "stalled")
  w.step(60 * 2, 0, 1)
  ok(w.st.speed < -2, "backs up: " .. w.kmh())
end)

-- ---- launch control

test("launch control: the brake and full throttle in first hold the car and the revs; the brake let go, it launches",
  function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(5, 0)
  w.step(15, 1, 1)
  ok(not w.label("LAUNCH"), "not at once")
  w.step(30, 1, 1)
  ok(w.label("LAUNCH"), "the panel says LAUNCH")
  ok(w.st.cap > 0 and w.st.cap <= 0.06, "the car is held: cap " .. w.st.cap)
  eq(shakes(80, 180), 1, "one tap on the pad as it arms")
  w.step(60, 1, 1)
  ok(math.abs(w.st.speed) < 0.1, "still held a second later")
  w.step(2, 1)
  ok(not w.label("LAUNCH"), "gone")
  ok(w.st.power > 1.5 and w.st.power <= 1.6001, "the launch's power: " .. w.st.power)
  w.step(60, 1)
  local with = w.st.speed
  w.step(60, 1)
  ok(w.st.power <= 1.4001, "faded out after a second and a half: " .. w.st.power)
  fake.reset()
  local n = H.sim({config = H.with({launch_control = false})})
  fake.enter(n.car)
  n.step(5, 0)
  n.step(45, 1, 1)
  ok(not n.label("LAUNCH"), "off: no LAUNCH")
  n.step(62, 1)
  ok(with > n.st.speed + 1, string.format("a second on: %.1f km/h against %.1f without", with * 3.6, n.kmh()))
end)

test("launch control lets go without a launch when the throttle is lifted; it needs first gear and a standing car",
  function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(5, 0)
  w.step(45, 1, 1)
  ok(w.label("LAUNCH"), "armed")
  w.step(5, 0.3, 1)
  ok(not w.label("LAUNCH"), "throttle lifted: let go")
  w.step(3, 0.3)
  eq(w.st.power, 1, "no launch")
  fake.reset()
  local s = H.sim({config = H.with({stall = false})})
  fake.enter(s.car)
  s.step(2)
  s.press("b")
  s.step(60, 1, 1)
  ok(not s.label("LAUNCH"), "not in second")
  fake.reset()
  local r = H.sim()
  fake.enter(r.car)
  r.step(60 * 2, 1)
  r.step(20, 1, 1)
  ok(not r.label("LAUNCH"), "not while rolling")
end)

test("launch_boost = 1: the hold without the extra power", function()
  local w = H.sim({config = H.with({launch_boost = 1.0})})
  fake.enter(w.car)
  w.step(5, 0)
  w.step(45, 1, 1)
  ok(w.label("LAUNCH"), "armed")
  w.step(3, 1)
  eq(w.st.power, 1, "no extra power")
end)

-- ---- the handbrake assist
-- (the handbrake is the game's own control, w.st.handbrake here: Cross / A on a pad in GTA VI, Space on a keyboard)

local function sliding(config, opts)
  local w = H.sim({config = config or H.CONFIG})
  fake.enter(w.car)
  w.step(60 * (opts and opts.seconds or 4), 1)
  return w
end

test("the handbrake with the steering over turns the car in a little more, fading out; the other way too", function()
  local w = sliding()
  w.st.handbrake, fake.pad_state.lx = true, -1
  w.step(6, 0)
  ok(w.st.twist > 0, "to the left with the stick to the left: " .. w.st.twist)
  local early = w.st.twist
  ok(math.abs(w.st.twistNet) < 1e-9, "the two ends cancel: the car is turned, not moved")
  ok(not w.st.badPush, "pushes are impulses in the car's axes, by its mass")
  w.step(60, 0)
  local total = w.st.twist
  -- 0.6 m/s per second at each end, 1.4 m out, fading over 0.6 s: 0.6 * 0.3 * 2 * 1.4 = 0.5
  ok(total > 0.35 and total < 0.55, "all of it: " .. total)
  ok(early > total * 0.12, "most at first: " .. early .. " of " .. total)
  w.step(30, 0)
  eq(w.st.twist, total, "and no more after 0.6 s")
  fake.reset()
  local r = sliding()
  r.st.handbrake, fake.pad_state.lx = true, 1
  r.step(40, 0)
  ok(r.st.twist < -0.3, "to the right with the stick to the right: " .. r.st.twist)
end)

test("letting the handbrake go with the throttle in gives a short kick", function()
  local w = sliding()
  w.step(1, 1)
  local usual = w.st.power
  w.st.handbrake, fake.pad_state.lx = true, -1
  w.step(20, 1)
  w.st.handbrake = false
  w.step(2, 1)
  ok(w.st.power > usual * 1.2, string.format("kicked: %.2f against %.2f", w.st.power, usual))
  w.step(40, 1)
  ok(w.st.power < usual * 1.05, "and gone half a second later: " .. w.st.power)
end)

test("the game's own handbrake control counts (a keyboard, or another button)", function()
  local w = sliding()
  w.st.handbrake = true
  fake.pad_state.lx = -1
  w.step(20, 0)
  ok(w.st.twist > 0.1, "turned in: " .. w.st.twist)
end)

test("no handbrake assist when slow, without steering, in race mode or turned off", function()
  local function twists(config, seconds, lx)
    fake.reset()
    local w = sliding(config, {seconds = seconds or 4})
    w.st.handbrake, fake.pad_state.lx = true, lx or -1
    w.step(30, 0)
    w.st.handbrake = false
    w.step(3, 1)
    return w.st.twists, w.st.power
  end
  ok(twists() > 20, "the usual")
  eq(twists(nil, 0.5), 0, "below 29 km/h")
  eq(twists(nil, 4, 0), 0, "no steering")
  local n, power = twists(H.with({race = true}))
  eq(n, 0, "race mode")
  eq(power, 1, "race mode: no kick either")
  eq(twists(H.with({handbrake_assist = false})), 0, "turned off")
end)

test("already deep in a slide, the handbrake adds no more angle", function()
  local w = sliding()
  w.st.travel = {x = math.sin(math.rad(50)), y = math.cos(math.rad(50))}  -- going 50 degrees off the nose
  w.step(40, 1)
  w.st.handbrake, fake.pad_state.lx = true, -1
  w.step(30, 0.5)
  eq(w.st.twists, 0, "no push")
end)

test("held in a slide, the handbrake gives back part of the speed it costs, along the way the car goes", function()
  -- (his word, Dec 21, 1:11 AM: "like the real car with the handbrake only engages kind of like the rear tires ...
  -- I just wanted to help it extend the drift")
  local function run(held, deg)
    fake.reset()
    local w = sliding()
    local a = math.rad(deg)
    w.st.travel = deg ~= 0 and {x = math.sin(a), y = math.cos(a)} or nil  -- going DEG to the right of the nose
    w.step(40, 1)
    w.st.handbrake = held
    w.step(2, 0)
    local along0, from = w.st.pushedAlong or 0, w.st.speed
    for _ = 1, 60 do
      w.st.speed = w.st.speed - 0.1  -- the locked rear wheels' drag: 6 m/s a second
      w.step(1, 0)
    end
    ok(not w.st.badPush, "pushes are impulses in the car's axes, by its mass")
    return (w.st.pushedAlong or 0) - along0, from - w.st.speed
  end
  local with, lostWith = run(true, 25)
  local without, lostWithout = run(false, 25)  -- (engine braking pushes too: the same in both)
  local back = with - without
  ok(back > 1.2 and back < 3.2, string.format("given back along the travel: %.2f m/s of the 6 the drag took", back))
  ok(lostWith < lostWithout - 1, string.format("the slide carries on: %.1f m/s lost for %.1f", lostWith, lostWithout))
  local straight = run(true, 0) - run(false, 0)
  ok(math.abs(straight) < 1e-6, "not sliding: the handbrake just brakes: " .. straight)
end)

test("held in a slide, the handbrake keeps the tail out: straightening up, the car is turned back toward the slide",
  function()
  local w = sliding()
  local function slide(deg)
    local t = math.rad(deg)
    w.st.travel = {x = math.sin(t), y = math.cos(t)}  -- going DEG to the right of the nose: the tail out to the left
  end
  slide(25)
  w.step(40, 1)
  w.st.handbrake, fake.pad_state.lx = true, 0
  w.step(5, 1)
  eq(w.st.twists, 0, "holding its angle: no push")
  for d = 25, 12, -0.5 do slide(d) w.step(1, 1) end  -- straightening up
  ok(w.st.twist > 0.05, "turned back left, toward the slide: " .. w.st.twist)
  local t = w.st.twist
  w.st.handbrake = false
  for d = 12, 5, -0.5 do slide(d) w.step(1, 1) end
  eq(w.st.twist, t, "let go: no more")
end)

test("a turning push followed twice by a jump in the car's turning, with nothing hit, turns the assist's push off",
  function()
  local w = sliding()
  w.st.handbrake, fake.pad_state.lx = true, -1
  w.step(3, 0)
  local a = math.rad(8)  -- the nose swings 8 degrees in one frame: 480 degrees a second
  w.st.fwd = {x = -math.sin(a), y = math.cos(a)}
  w.step(5, 0)
  ok(not w.logged("the handbrake assist's push was followed by a jump"), "once could be a knock: nothing yet")
  w.st.fwd = {x = -math.sin(2 * a), y = math.cos(2 * a)}  -- and again a moment later
  w.step(1, 0)
  local n = w.st.twists
  w.step(20, 0)
  ok(w.st.twists <= n + 2, "pushing stopped")
  ok(w.logged("the handbrake assist's push was followed by a jump"), "the log says so")
  -- engine braking is another kind of push and carries on
  w.st.handbrake = false
  local before = w.st.pushes
  w.step(30, 0)
  ok(w.st.pushes > before + 20, "engine braking carries on")
end)

test("R1 isn't the handbrake (GTA VI's is Cross / A): alone it turns nothing in, carries nothing, kicks nothing",
  function()
  -- (his word, Dec 21, 7:59 PM: "Handbrake on gta is x or a". R1 was taken for it, as in GTA V: reaching for the
  -- menu's R1 + D-pad right at speed turned the car in and gave the throttle a kick)
  local w = sliding()
  w.step(1, 1)
  local usual = w.st.power
  w.st.travel = {x = math.sin(math.rad(25)), y = math.cos(math.rad(25))}
  w.step(40, 1)
  local along = w.st.pushedAlong or 0
  fake.pad_state.rb, fake.pad_state.lx = true, -1
  for _ = 1, 30 do
    w.st.speed = w.st.speed - 0.1
    w.step(1, 1)
  end
  eq(w.st.twists, 0, "no turn in")
  ok(math.abs((w.st.pushedAlong or 0) - along) < 1e-6, "no speed given back: " .. ((w.st.pushedAlong or 0) - along))
  fake.pad_state.rb = false
  w.step(2, 1)
  ok(w.st.power <= usual * 1.01, string.format("no kick: %.2f against %.2f", w.st.power, usual))
end)

-- ---- left-foot braking

-- at speed in first, sliding DEG degrees, the throttle in
local function drifting(config, deg, opts)
  local w = H.sim(opts or {config = config or H.CONFIG})
  fake.enter(w.car)
  w.step(60 * 4, 1)
  local a = math.rad(deg or 30)
  w.st.travel = {x = math.sin(a), y = math.cos(a)}
  w.step(40, 0.6)  -- (the mod's smoothed direction of travel takes a moment)
  return w
end

test("left-foot braking: in a slide with the throttle in, the brake is kept from the game and slows the car gently",
  function()
  local w = drifting()
  eq(w.st.brakeOff, 0, "the brake is the game's until it is pressed")
  ok(not w.label("LEFT FOOT"), "no label yet")
  w.step(3, 0.6, 1)
  local off, along, x = w.st.brakeOff, w.st.pushedAlong or 0, w.st.pushedX or 0
  w.step(60, 0.6, 1)
  eq(w.st.brakeOff - off, 60, "the game's brake is off on every frame")
  local got = (w.st.pushedAlong - along)
  ok(got < -3.2 and got > -3.8, "3.5 m/s in a second against the way it goes: " .. got)
  ok(math.abs(w.st.pushedX - x) > 1, "not along the nose: the car slides: " .. (w.st.pushedX - x))
  ok(not w.st.badPush, "impulses in the car's axes, by its mass")
  ok(w.label("LEFT FOOT"), "the panel says LEFT FOOT")
  ok(w.st.speed > 10, "the slide keeps its speed: " .. w.st.speed)
  -- half the pedal, half the push
  along = w.st.pushedAlong
  w.step(60, 0.6, 0.5)
  got = w.st.pushedAlong - along
  ok(got < -1.6 and got > -1.9, "half the pedal: " .. got)
  ok(w.logged("left-foot braking asked for 3."), "the log says what it asked for and what the car did")
end)

test("lifting the throttle gives the game's full brake back", function()
  local w = drifting()
  w.step(30, 0.6, 1)
  ok(w.label("LEFT FOOT"), "active")
  local off, v = w.st.brakeOff, w.st.speed
  w.step(30, 0, 1)
  ok(w.st.brakeOff <= off + 1, "the brake is the game's again")
  ok(not w.label("LEFT FOOT"), "the label is gone")
  ok(w.st.speed < v - 4, string.format("and it brakes hard: %.1f -> %.1f", v, w.st.speed))
end)

test("no left-foot braking in race mode, turned off, going straight, or slowly", function()
  local function tried(w)
    local v = w.st.speed
    w.step(30, 0.6, 1)
    eq(w.st.brakeOff, 0, "the brake stays the game's")
    ok(not w.label("LEFT FOOT"), "no label")
    return v - w.st.speed
  end
  ok(tried(drifting(H.with({race = true}))) > 4, "race mode: the game brakes")
  ok(tried(drifting(H.with({left_foot_brake = 0}))) > 4, "turned off: the game brakes")
  local w = drifting()
  w.st.travel = nil  -- straight again
  w.step(60, 0.6)
  ok(tried(w) > 4, "going straight: the game brakes")
  w = drifting()
  local guard = 0
  while w.st.speed > 6.5 and guard < 300 do w.step(1, 0, 1) guard = guard + 1 end
  w.step(1, 0)
  tried(w)
end)

test("with the pushes turned off, the brake is the game's again", function()
  local opts = {pushGain = 300}
  local w = H.sim(opts)
  fake.enter(w.car)
  w.step(60 * 4, 1)
  w.step(60, 0)
  ok(w.logged("left-foot braking are off"), "the pushes went off")
  opts.pushGain = 1
  w.step(60 * 4, 1)
  local a = math.rad(30)
  w.st.travel = {x = math.sin(a), y = math.cos(a)}
  w.step(40, 0.6)
  local v = w.st.speed
  w.step(30, 0.6, 1)
  eq(w.st.brakeOff, 0, "the brake stays the game's")
  ok(w.st.speed < v - 4, "and it brakes")
end)

-- ---- the menu

local function openMenu(w)
  fake.press("F12")
  w.step(2, 1)
end

test("the stall's row goes with the bog's, and the handbrake's with drift mode", function()
  local w = H.sim({config = H.with({lug = false, race = true})})
  fake.enter(w.car)
  w.step(10, 1)
  openMenu(w)
  ok(w.click("Gearing >"), "the gears' page")
  ok(w.label("Rev-match downshifts"), "rev-matching stays")
  ok(not w.label("Stall in too high a gear"), "no stall row with the bog off")
  ok(w.click("Back") and w.click("Braking >"), "the brakes' page")
  ok(w.label("Brake strength") and not w.label("Handbrake drift assist"), "no handbrake row in race mode")
end)

-- A weapon left out at the wheel, with the drift camera on (put_gun_away; the weapon natives are answered here)
local function armed(config)
  local w = H.sim({config = config})
  local gun = {held = 0x1234, bare = 0xAAAA, shooting = false, sets = 0}
  fake.natives["WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH"] = function() return gun.bare end
  fake.natives["WEAPON::_GET_PED_CURRENT_HELD_WEAPON"] = function() return gun.held end
  fake.natives["PED::IS_PED_SHOOTING"] = function() return gun.shooting end
  fake.natives["PLAYER::GET_PLAYER_INDEX"] = function() return 0 end
  fake.natives["PLAYER::IS_PLAYER_FREE_AIMING"] = function() return false end
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"] = function(_, hash)
    gun.sets = gun.sets + 1
    gun.held = hash
  end
  fake.enter(w.car)
  return w, gun
end

test("with the drift camera on, a weapon taken out while driving is put away, once", function()
  local w, gun = armed(H.with({drift_cam = true}))
  gun.held = gun.bare
  w.step(60 * 2, 1)
  gun.held = 0x1234
  w.step(15, 1)
  eq(gun.sets, 0, "not at once (it may be on its way out, or about to be used)")
  w.step(60 * 3, 1)
  eq(gun.sets, 1, "put away after half a second")
  eq(gun.held, gun.bare, "bare hands")
  ok(w.logged("the weapon left out is put away"), "logged")
  w.step(60 * 3, 1)
  eq(gun.sets, 1, "and nothing more is asked")
end)

test("a weapon being fired stays out until a second and a half after the last shot", function()
  local w, gun = armed(H.with({drift_cam = true}))
  gun.shooting = true
  w.step(60 * 4, 1)
  eq(gun.sets, 0, "firing: left alone")
  gun.shooting = false
  w.step(60 * 3, 1)
  eq(gun.sets, 1, "a second and a half after the last shot it is put away")
end)

test("the weapon is left out with the drift camera off", function()
  local w, gun = armed(H.with({drift_cam = false}))
  w.step(60 * 4, 1)
  eq(gun.sets, 0, "the drift camera off: the game's own way")
end)

test("put_gun_away = false (config only): the weapon is left out", function()
  local w, gun = armed(H.with({drift_cam = true, put_gun_away = false}))
  w.step(60 * 4, 1)
  eq(gun.sets, 0, "left out")
end)

test("where choosing bare hands does nothing, the weapons are hidden instead", function()
  local w, gun = armed(H.with({drift_cam = true}))
  local hidden = 0
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"] = function() gun.sets = gun.sets + 1 end  -- (the game ignores it)
  fake.natives["WEAPON::_HIDE_PED_WEAPONS"] = function()
    hidden = hidden + 1
    gun.held = gun.bare
  end
  w.step(60 * 6, 1)
  eq(gun.sets, 2, "bare hands asked for, and again with the weapons hidden")
  eq(hidden, 1, "the weapons hidden on the third try")
  ok(w.logged("tapped L1 for the player"), "an L1 tap in between")
  eq(gun.held, gun.bare, "bare hands")
  ok(w.logged("at the wheel: weapon in the hand 00001234"), "what the game said is in the log")
  ok(w.logged("the weapon left out is put away"), "logged")
end)

test("a weapon the game calls holstered while it is in the hand is put away all the same", function()
  -- (recorded Dec 20: at the wheel, a pistol held out in plain view: its name, "holstered" true, an object in the hand)
  local w, gun = armed(H.with({drift_cam = true}))
  fake.natives["WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED"] = function() return gun.held ~= gun.bare end
  fake.natives["WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX"] = function()
    return gun.held ~= gun.bare and w.car or nil
  end
  w.step(60 * 2, 1)
  eq(gun.sets, 1, "put away")
  eq(gun.held, gun.bare, "bare hands")
end)

test("getting in with a weapon out: it is put away first, and the drift camera starts after", function()
  local w, gun = armed(H.with({drift_cam = true}))
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"] = function(_, hash)
    gun.sets = gun.sets + 1
    if gun.sets >= 1 and not w.camOn() then gun.before = true end
    gun.held = hash
  end
  w.step(60, 1)
  eq(gun.sets, 1, "put away at once")
  eq(gun.before, true, "before the drift camera showed")
  ok(w.logged("the drift camera waits until it is put away"), "logged")
  w.step(60, 1)
  ok(w.camOn(), "then the drift camera shows")
end)

test("a weapon the game keeps out holds the drift camera back for two and a half seconds at most", function()
  local w, gun = armed(H.with({drift_cam = true}))
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"] = function() gun.sets = gun.sets + 1 end  -- (the game ignores it)
  w.step(60, 1)
  ok(not w.camOn(), "after a second: still waiting")
  w.step(60 * 3, 1)
  ok(w.camOn(), "then the drift camera shows all the same")
end)

test("the mod switched off and on again with a weapon out: it is tried afresh, before the camera starts", function()
  local w, gun = armed(H.with({drift_cam = true}))
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"] = function() gun.sets = gun.sets + 1 end  -- (the game ignores it)
  w.step(60 * 6, 1)
  eq(gun.sets, 2, "tried three ways, then left alone")
  local function toggle()  -- the menu's top row
    openMenu(w)
    fake.key("RETURN", true) w.step(1, 1) fake.key("RETURN", false) w.step(2, 1)
    fake.press("F12")
    w.step(2, 1)
  end
  toggle()
  ok(fake.noted("ViceUnleashed OFF"), "switched off")
  w.step(30, 1)
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"] = function(_, hash)
    gun.sets = gun.sets + 1
    gun.held = hash
  end
  toggle()
  w.step(60, 1)
  eq(gun.held, gun.bare, "put away once the mod is on again")
end)

test("once a kick has faded the car has the game's own power exactly, not a hair over it", function()
  -- (a fading kick's last frame could leave 1.0008 on the car for good: found by a stress run, Dec 21)
  local w = H.sim({config = H.with({low_gear_torque = 1.0})})
  fake.frame_ms = 14  -- (a launch's 1500 ms then end 2 ms after a frame: that frame asks for 1.0008)
  fake.enter(w.car)
  w.step(5, 0)
  w.step(60, 1, 1)
  w.step(2, 1)
  ok(w.st.power > 1.5, "launched: " .. w.st.power)
  w.step(130, 1)
  eq(w.st.power, 1, "the game's own power")
end)
