-- Neutral (neutral, "Neutral under 1st" on the Gearing page): a shift down in first with the car stopped. His words,
-- Dec 24: "Neutral, and a quick switch between automatic and manual ... considering what could break". It is
-- chosen as he wants the reverse gear chosen ("only ... if you're in first and you're not moving"; "I don't want to
-- break how things work"): never while driving, nor by the shift down too many of a driver who brakes to a stop.
-- Off as it comes, and then nothing is different from the mod without it.
local H = dofile("tests/support/carsim.lua")

-- sitting in a standing car, the engine running, Neutral on
local function car(changes, opts)
  fake.reset()
  local c = {neutral = true}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts = opts or {}
  opts.config = H.with(c)
  local w = H.sim(opts)
  if not opts.noPad then fake.pad_state = fake.pad_state or {} end
  fake.enter(w.car)
  w.step(60)
  return w
end
-- N frames with the pedals held: how far the car got forwards and backwards on the way (m/s, both at least 0)
local function hold(w, n, throttle, brake)
  local fwd, back = 0, 0
  for _ = 1, n do
    w.step(1, throttle or 0, brake or 0)
    fwd, back = math.max(fwd, w.st.speed), math.max(back, -w.st.speed)
  end
  return fwd, back
end
-- the car set going at SPEED along its nose for a moment, nothing held
local function going(w, speed)
  for _ = 1, 20 do
    w.st.speed = speed
    w.step(1)
  end
end
-- stopped, in Neutral
local function neutral(changes, opts)
  local w = car(changes, opts)
  w.press("x")
  eq(w.gear(), "N", "(in Neutral to begin with)")
  return w
end

test("off as it comes: a shift down in first at a standstill does nothing, however long the car has stood", function()
  local w = H.sim()
  fake.pad_state = {}
  fake.enter(w.car)
  w.step(200)
  w.step(1, 0, 0.2)  -- (the brake touched: he drives, HAND.restTick)
  w.press("x")
  eq(w.gear(), "1", "still first")
  w.step(60)
  w.press("x")
  eq(w.gear(), "1", "and again")
  local fwd = hold(w, 60, 1)
  ok(fwd > 3, "and it drives off on the throttle: " .. fwd)
end)

test("on: stopped in first, a shift down is N on the panel, with no gear count and no CLUTCH beside it", function()
  local w = car()
  eq(w.gear(), "1", "first to begin with")
  ok(w.has("/6"), "of six")
  w.press("x")
  eq(w.gear(), "N", "Neutral")
  ok(not w.has("/6"), "no count of gears beside N")
  w.step(60)
  eq(w.gear(), "N", "it stays")
  ok(not w.label("CLUTCH"), "and it isn't called the clutch")
  ok(w.logged("ViceUnleashed: Neutral"), "the log has it")
end)

test("in N the engine revs with the throttle, to the limiter, and the car stays where it is", function()
  local w = neutral()
  local at = w.car.pos.y
  local fwd, back = hold(w, 180, 1)
  ok(fwd < 0.3 and back == 0, string.format("it doesn't drive: %.2f forwards, %.2f back", fwd, back))
  ok(math.abs(w.car.pos.y - at) < 0.25, "in three seconds of full throttle it moved " .. w.car.pos.y - at .. " m")
  ok(w.label("LIMITER"), "the revs are at the limiter")
  eq(w.gear(), "N", "still N")
  hold(w, 90)
  ok(not w.label("LIMITER") and not w.label("CLUTCH"), "off the throttle they fall")
end)

test("in N the brake holds the car: held at a standstill it doesn't back it up", function()
  local w = neutral()
  local fwd, back = hold(w, 180, 0, 1)
  ok(fwd < 0.06 and back < 0.11, string.format("it stands: %.2f forwards, %.2f back", fwd, back))
  -- and in first it does, as ever
  hold(w, 20)
  w.press("b")
  eq(w.gear(), "1", "first")
  local _, b = hold(w, 120, 0, 1)
  ok(b > 2, "in first the held brake backs it up as ever: " .. b)
end)

test("a shift up is first, and the car drives off as it does without Neutral", function()
  local w = neutral()
  w.press("b")
  eq(w.gear(), "1", "first")
  ok(w.has("/6"), "of six")
  local fwd = hold(w, 120, 1)
  -- the same drive in a car that was never in Neutral
  local v = car({neutral = false})
  local without = hold(v, 120, 1)
  ok(math.abs(fwd - without) < 0.2, string.format("%.2f m/s after two seconds, %.2f without", fwd, without))
end)

test("one shift up is first, never second: and a second press is second", function()
  local w = neutral()
  w.press("b")
  eq(w.gear(), "1", "first")
  w.press("b")
  eq(w.gear(), "2", "second")
end)

test("never while driving: not at speed, not at a walking pace, not rolling backwards", function()
  local w = car()
  for _, at in ipairs({12, 3, 1.2, 0.6, -0.8, -9}) do
    going(w, at)
    w.press("x")
    ok(w.gear() ~= "N" and not w.logged("Neutral"), "at " .. at .. " m/s: no Neutral")
    w.step(40)
    w.st.speed = 0
  end
  w.step(40)
  w.press("x")
  eq(w.gear(), "N", "stopped: Neutral")
end)

test("the shift down too many of a driver who brakes to a stop isn't N, however long he goes on pressing", function()
  local w = car()
  hold(w, 60, 1)
  fake.pad_state.rt = 1
  w.press("b") w.press("b")
  hold(w, 200, 1)
  ok(w.st.speed > 15, "driving in third: " .. w.st.speed)
  local stoppedAt
  for i = 1, 400 do
    fake.pad_state.x = i % 6 < 2
    w.step(1, 0, 1)
    if w.st.speed <= 0 then stoppedAt = stoppedAt or i w.st.speed = 0 end  -- (it would back up on the held brake)
  end
  fake.pad_state.x = false
  ok(stoppedAt and stoppedAt < 200, "it stopped: frame " .. tostring(stoppedAt))
  eq(w.gear(), "1", "first, not N")
  ok(not w.logged("Neutral"), "no Neutral at all")
  w.step(30)
  w.press("x")
  eq(w.gear(), "N", "a press on its own, stopped: N")
end)

test("only from first: stopped in third, the shifts down are second and first; one on their heels isn't N", function()
  local w = car()
  hold(w, 60, 1)
  fake.pad_state.rt = 1
  w.press("b") w.press("b")
  hold(w, 240, 0, 1)
  w.st.speed = 0
  w.step(40)
  eq(w.gear(), "3", "stopped in third")
  w.press("x")
  eq(w.gear(), "2", "second")
  w.press("x")
  eq(w.gear(), "1", "first")
  w.press("x")
  eq(w.gear(), "1", "a third press on its heels: first still")
  w.step(30)
  w.press("x")
  eq(w.gear(), "N", "a press on its own: N")
end)

test("just stopped isn't stopped yet, and a hitch of the game isn't a wait", function()
  local w = car()
  going(w, 3)
  w.st.speed = 0
  w.step(6)
  w.press("x")
  eq(w.gear(), "1", "a tenth of a second after it stopped: first")
  w.step(40)
  going(w, 3)
  w.st.speed = 0
  w.step(3)
  fake.now = fake.now + 2000  -- (the game hangs for two seconds: one frame, drawn late)
  w.step(3)
  w.press("x")
  eq(w.gear(), "1", "a tenth of a second of frames, with a hitch among them: first")
  w.step(30)
  w.press("x")
  eq(w.gear(), "N", "half a second of frames on: N")
end)

test("a shift down in N does nothing more", function()
  local w = neutral()
  for _ = 1, 4 do
    w.step(40)
    w.step(1, 0, 0.2)  -- (the brake touched: he drives, HAND.restTick)
    w.press("x")
    eq(w.gear(), "N", "still N")
  end
  w.press("b")
  eq(w.gear(), "1", "and one press up is first")
end)

test("out of N with the revs up the car kicks, as with the clutch let out; with them down it doesn't", function()
  local w = neutral({clutch_kick = 1.5, low_gear_torque = 1})
  hold(w, 90, 1)
  fake.pad_state.b = true
  w.step(2, 1)
  fake.pad_state.b = false
  ok(w.st.power > 1.9, "power on the kick: " .. w.st.power)
  hold(w, 60, 1)
  eq(w.st.power, 1, "and the game's own a moment later")
  w = neutral({clutch_kick = 1.5, low_gear_torque = 1})
  w.press("b")
  hold(w, 5, 1)
  eq(w.st.power, 1, "the revs down: no kick")
  w = neutral({clutch_kick = 0, low_gear_torque = 1})
  hold(w, 90, 1)
  fake.pad_state.b = true
  w.step(2, 1)
  fake.pad_state.b = false
  eq(w.st.power, 1, "the kick at 0: none")
end)

test("with the pedals out nothing holds the car: it can be pushed and rolls down a hill; on the throttle it coasts",
  function()
  local w = neutral()
  hold(w, 10)
  eq(w.st.cap, 0, "no speed cap")
  going(w, 6)  -- (pushed, or down a hill)
  eq(w.gear(), "N", "rolling, still N")
  eq(w.st.cap, 0, "and still no cap")
  local before = w.st.speed
  local fwd = hold(w, 60, 1)
  ok(fwd <= before + 0.16, string.format("the throttle adds nothing: %.2f after %.2f", fwd, before))
  ok(w.st.speed > before - 1.5, "and nothing brakes it: " .. w.st.speed)
end)

test("rolling fast in N, a shift up is the gear for the speed, not first at the end of its revs", function()
  local w = neutral()
  going(w, 30)
  w.press("b")
  eq(w.gear(), "3", "third at 108 km/h")
  ok(w.logged("out of Neutral, gear 3 at 10"), "the log says which")
end)

test("launch control doesn't arm in N, and does in first straight after", function()
  local w = neutral({launch_control = true})
  hold(w, 120, 1, 1)
  ok(not w.label("LAUNCH"), "none in N")
  fake.pad_state.b = true
  w.step(2, 1, 1)
  fake.pad_state.b = false
  hold(w, 60, 1, 1)
  eq(w.gear(), "1", "first")
  ok(w.label("LAUNCH"), "armed in first")
end)

test("a launch that is armed ends with the shift into N", function()
  local w = car({launch_control = true})
  hold(w, 60, 1, 1)
  ok(w.label("LAUNCH"), "armed")
  fake.pad_state.x = true
  w.step(2, 1, 1)
  fake.pad_state.x = false
  hold(w, 5, 1, 1)
  eq(w.gear(), "N", "N")
  ok(not w.label("LAUNCH"), "no launch any more")
  local fwd = hold(w, 60, 1, 0)
  ok(fwd < 0.3, "the brake let go: it stays: " .. fwd)
end)

test("the engine never stalls in N, and there is no engine braking in it", function()
  local w = neutral({lug = true, stall = true, engine_braking = 6})
  hold(w, 200)
  ok(not w.has("STALLED"), "no stall")
  going(w, 8)
  local pushes = w.st.pushes
  hold(w, 30)
  eq(w.st.pushes, pushes, "rolling with the throttle out: not a push from the mod")
end)

test("the key: off by hand in N, and on again; the gear stays N", function()
  local w = neutral({ignition = true, ignition_off = true, starter_sound = false, lug = true, stall = true})
  local function turn(degrees)
    for a = 0, degrees, 12 do
      fake.pad_state.lx, fake.pad_state.ly = math.cos(math.rad(a)), math.sin(math.rad(a))
      w.step(1)
    end
    fake.pad_state.lx, fake.pad_state.ly = 0, 0
    w.step(40)
  end
  if not w.st.engine then turn(200) end  -- (got into a standing car: the key first)
  ok(w.st.engine, "running")
  w.step(60)
  turn(420)
  eq(w.st.engine, false, "switched off")
  eq(w.gear(), "N", "still N")
  turn(200)
  eq(w.st.engine, true, "and started")
  eq(w.gear(), "N", "still N")
end)

test("a pause keeps N; getting out and in again, a new gear count and a respawn are first", function()
  local w = car()
  local function run(n)  -- (the game's clock runs)
    for _ = 1, n do
      fake.game_time = fake.game_time + 16
      w.step(1)
    end
  end
  local function down()
    fake.pad_state.x = true
    run(2)
    fake.pad_state.x = false
    run(3)
  end
  run(40)
  down()
  eq(w.gear(), "N", "N")
  w.step(60)  -- (the clock stands: the pause menu)
  run(20)
  eq(w.gear(), "N", "after a pause: still N")
  fake.enter(nil)
  run(20)
  fake.enter(w.car)
  run(60)
  eq(w.gear(), "1", "out and in again: first")
  down()
  eq(w.gear(), "N", "N")
  w.car.pos.y = w.car.pos.y + 200  -- (put back on the road somewhere else)
  run(5)
  eq(w.gear(), "1", "after a respawn: first")
  run(100)
  down()
  eq(w.gear(), "N", "N")
  fake.enter(fake.vehicle(0xB1, {x = 5, y = 5, z = 0}, 0))
  run(60)
  fake.enter(w.car)
  run(60)
  eq(w.gear(), "1", "another car in between: first")
end)

test("the spawn point set in N, or gone back to from N, is a forward gear", function()
  local w = neutral({spawn_point = true})
  local N, st = fake.natives, w.st
  N["ENTITY::GET_ENTITY_ROTATION"] = function() return {x = 0, y = 0, z = 0} end
  N["ENTITY::SET_ENTITY_ROTATION"] = function() end
  N["ENTITY::SET_ENTITY_VELOCITY"] = function(_, v) st.speed = math.sqrt(v.x * v.x + v.y * v.y) end
  local function both(b, n)
    fake.pad_state.lb, fake.pad_state[b] = true, true
    w.step(n)
    fake.pad_state.lb, fake.pad_state[b] = nil, nil
    w.step(40)
  end
  both("down", 70)
  ok(fake.noted("Spawn point set"), "set, in N")
  eq(w.gear(), "N", "setting it changes no gear")
  both("up", 40)
  eq(w.gear(), "1", "back at it: first")
  local fwd = hold(w, 60, 1)
  ok(fwd > 3, "and it drives: " .. fwd)
end)

test("automatic is out of N at once, and manual again is first", function()
  local w = neutral()
  local function switch()  -- (R1 held, then L1)
    fake.pad_state.rb = true
    w.step(5)
    fake.pad_state.lb = true
    w.step(5)
    fake.pad_state.lb, fake.pad_state.rb = nil, nil
    w.step(30)
  end
  switch()
  ok(fake.noted("Cars: manual gears OFF (automatic)"), "automatic")
  local fwd = hold(w, 60, 1)
  ok(fwd > 3, "it drives on the throttle: " .. fwd)
  w.st.speed = 0
  w.step(30)
  switch()
  ok(fake.noted("Cars: manual gears ON"), "manual")
  eq(w.gear(), "1", "first again, not N")
end)

test("the menu: a row on the Gearing page, off as it comes, kept; unticked in N it is first at once", function()
  local w = H.sim()
  fake.pad_state = {}
  fake.enter(w.car)
  w.step(60)
  local function click(label)
    local b = w.seek(label)
    ok(b, "a row that says " .. label)
    fake.mouse_state = {x = b.x + 0.01, y = b.y + 0.005, left = false, inside = true}
    w.step(1)
    fake.mouse_state.left = true
    w.step(1)
    fake.mouse_state.left = false
    w.step(3)
  end
  fake.press("F12")
  w.step(3)
  ok(w.click("Gearing >"), "the gears' page")
  click("Neutral under 1st")
  ok(w.store():find('"neutral":true', 1, true), "kept: " .. w.store())
  local tip = w.has("Stopped in 1st, shift down: N")
  ok(tip, "its description stands at the foot")
  ok(#tip.text <= 50, "and fits the window: " .. #tip.text)
  fake.press("F12")
  w.st.speed = 0  -- (the clicks step with the throttle in)
  w.step(60)
  w.press("x")
  eq(w.gear(), "N", "it works at once")
  fake.press("F12")
  w.step(3)
  ok(w.click("Gearing >"), "the page again")
  click("Neutral under 1st")
  ok(w.store():find('"neutral":false', 1, true), "kept: " .. w.store())
  eq(w.gear(), "1", "unticked in N: first at once")
end)

test("no Neutral without the plugin (nothing could hold the car), nor with the game's own gearbox", function()
  local w = car(nil, {plugin = false})
  w.step(60 * 40)  -- (past the time the mod waits for it)
  w.step(1, 0, 0.2)
  w.press("x")
  eq(w.gear(), "1", "no plugin: first")
  w = car({native_gears = true})
  for _ = 1, 20 do
    fake.event("viceunleashed:gearbox", '{"ok":true,"count":5,"gear":1,"rpm":0.2}')
    w.step(5)
  end
  fake.pad_state.x = true
  w.step(2)
  fake.pad_state.x = false
  fake.event("viceunleashed:gearbox", '{"ok":true,"count":5,"gear":1,"rpm":0.2}')
  w.step(2)
  eq(w.gear(), "1", "the game's own gearbox: first")
  ok(not w.logged("ViceUnleashed: Neutral"), "no Neutral")
  -- the game's gearbox taking over in N (the switch ticked, or the plugin's word that it can come late)
  w = neutral({native_gears = true})
  for _ = 1, 4 do
    fake.event("viceunleashed:gearbox", '{"ok":true,"count":5,"gear":1,"rpm":0.2}')
    w.step(5)
  end
  eq(w.gear(), "1", "the game's own gears over N: first")
end)

test("with the clutch held in as well N is the same, and letting the clutch go in N does nothing", function()
  local w = car({clutch = true})
  fake.pad_state.lb = true
  w.step(30)
  w.press("x")
  eq(w.gear(), "N", "N")
  hold(w, 60, 1)
  fake.pad_state.lb = false
  local fwd = hold(w, 60, 1)
  ok(fwd < 0.3, "the clutch let go with the revs up: it stays put: " .. fwd)
  eq(w.gear(), "N", "still N")
end)

test("the keyboard's shift keys do the same", function()
  local w = car(nil, {noPad = true})
  fake.press("PAGEDOWN")
  w.step(30)
  eq(w.gear(), "N", "Page Down in first, stopped: N")
  w.st.keyThrottle = true
  w.step(60)
  ok(w.st.speed < 0.3, "the throttle key drives nothing: " .. w.st.speed)
  w.st.keyThrottle = false
  w.st.keyBrake = true
  local at = w.car.pos.y
  for _ = 1, 120 do w.step(1, 0, 1) end
  ok(math.abs(w.car.pos.y - at) < 0.3, "the brake key held doesn't back it up: " .. w.car.pos.y - at)
  w.st.keyBrake = false
  w.st.keyThrottle = true
  fake.press("PAGEUP")
  w.step(60)
  eq(w.gear(), "1", "Page Up: first")
  ok(w.st.speed > 3, "and it drives: " .. w.st.speed)
end)

test("on a motorbike too, and its engine is never touched", function()
  local w = car(nil, {bike = true, name = "bati"})
  w.press("x")
  eq(w.gear(), "N", "N")
  hold(w, 60, 1)
  w.press("b")
  eq(w.gear(), "1", "first")
  eq(#fake.called("VEHICLE::SET_VEHICLE_ENGINE_ON"), 0, "not a word to its engine")
end)

test("every gear panel shows N", function()
  for style = 1, 6 do
    local w = car({panel_style = style})
    w.press("x")
    w.step(30)
    ok(w.label("N"), "panel " .. style .. " says N")
    ok(not w.label("CLUTCH"), "panel " .. style .. " says no CLUTCH")
    ok(not w.has("/6"), "panel " .. style .. " has no count beside it")
    w.press("b")
    w.step(30)
    ok(not w.label("N"), "and in first it is gone")
  end
end)

test("driving with Neutral on asks nothing more of the game and draws nothing more than with it off", function()
  local function cost(on)
    local w = car({neutral = on})
    hold(w, 120, 0.7)
    local calls, draws = fake.native_calls or 0, 0
    for _ = 1, 60 do
      w.step(1, 0.7)
      draws = draws + #fake.draws
    end
    return (fake.native_calls or 0) - calls, draws
  end
  local c1, d1 = cost(true)
  local c0, d0 = cost(false)
  eq(c1, c0, "calls to the game in a second's driving")
  eq(d1, d0, "and things drawn")
end)
