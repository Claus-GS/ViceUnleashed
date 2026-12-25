-- Backing up, or only sliding backwards? (HAND.backing; the review of Dec 24.)
-- Past about 107 degrees between the way the car travels and the way its nose points, the car moves against its
-- nose. That alone was "reversing": a slide or a spin past it at speed, the throttle held, showed R on the panel,
-- lifted the gear's speed limit and lost the drift score's chain. It is reversing now only when the driver backs up:
-- from rest, or with the brake in, and always with the throttle out as it begins.
local H = dofile("tests/support/carsim.lua")
local T = H.T

-- the car travels DEG degrees off its nose at SPEED m/s for SECS seconds, the pedals as given; FRAME is asked on
-- every frame of it
local function slide(w, secs, deg, speed, throttle, brake, frame)
  local a = math.rad(deg)
  w.st.travel = {x = math.sin(a), y = math.cos(a)}
  for i = 1, math.floor(secs * 60) do
    w.st.speed = speed
    w.step(1, throttle or 0, brake or 0)
    if frame then frame(i) end
  end
end
-- in second gear at 20 m/s, straight
local function second(opts)
  local w = H.sim(opts)
  fake.enter(w.car)
  w.step(60 * 6, 1)
  w.press("b")
  slide(w, 1, 0, 20, 1)
  eq(w.gear(), "2", "(second gear)")
  return w
end

test("a slide past 107 degrees at speed with the throttle in is no reverse: the panel keeps the gear", function()
  local w = second()
  for _, deg in ipairs({100, 110, 130, 150, 175, -120, -170}) do
    slide(w, 0.8, deg, 20, 1, 0, function(i)
      if w.gear() ~= "2" then error(deg .. " degrees, frame " .. i .. ": the panel shows " .. tostring(w.gear())) end
    end)
  end
  -- half the throttle, a quarter of it
  for _, t in ipairs({0.5, 0.25}) do
    slide(w, 0.8, 140, 20, t)
    eq(w.gear(), "2", "throttle " .. t .. ": the gear")
  end
  eq(w.count("stopped after an error"), 0, "no error")
end)

test("coasting backwards out of a spin, no pedal touched: no reverse either", function()
  local w = second()
  slide(w, 1.5, 160, 18, 0, 0, function(i)
    if w.gear() ~= "2" then error("frame " .. i .. ": the panel shows " .. tostring(w.gear())) end
  end)
end)

test("the gear's speed limit holds in a slide past 107 degrees: on the limiter the cap stays", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 8, 1)
  ok(w.label("LIMITER") and w.st.cap > 0, "(on first's limiter, capped at " .. w.st.cap * 3.6 .. " km/h)")
  local cap = w.st.cap
  slide(w, 1.5, 130, T[1], 1, 0, function(i)
    if w.st.cap <= 0 then error("frame " .. i .. ": the cap was lifted in the slide") end
  end)
  ok(w.st.cap <= cap * 1.01, "and is first's top speed still: " .. w.st.cap * 3.6)
  eq(w.gear(), "1", "the gear")
end)

test("the brake in and the throttle out while it moves against its nose is the game's own reverse: R, and it " ..
  "stays R until the car no longer goes backwards", function()
  local w = second()
  slide(w, 0.8, 150, 15, 1)
  eq(w.gear(), "2", "a spin on the throttle: the gear")
  slide(w, 0.5, 150, 15, 0, 1)
  eq(w.gear(), "R", "the brake in, the throttle out: R")
  eq(w.st.cap, 0, "and no cap, as in any reverse")
  slide(w, 0.5, 150, 12, 0, 0)
  eq(w.gear(), "R", "the brake let go, rolling on backwards: R")
  slide(w, 0.5, 150, 8, 1, 0)
  eq(w.gear(), "R", "the throttle that stops it: R until it stops")
  slide(w, 0.8, 10, 8, 1, 0)
  ok(w.gear() ~= "R", "driving forwards again: " .. tostring(w.gear()))
end)

test("both pedals in a slide past 107 degrees (left-foot braking): the wheels drive forwards, no reverse", function()
  local w = second()
  slide(w, 1, 130, 20, 0.9, 0.6, function(i)
    if w.gear() == "R" then error("frame " .. i .. ": R") end
  end)
end)

test("backing up from rest is as it was: R on the brake, and rolling back with no pedal", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(30, 0)
  w.step(90, 0, 1)
  ok(w.st.speed < -0.7, "(backs up: " .. w.kmh() .. ")")
  eq(w.gear(), "R", "on the brake: R")
  eq(w.st.cap, 0, "no cap")
  -- rolling back from rest, as down a slope: nothing pressed
  w = H.sim()
  fake.enter(w.car)
  w.step(30, 0)
  slide(w, 1, 180, 2, 0, 0)
  eq(w.gear(), "R", "rolling back from rest: R, as before")
  -- and on, faster, long after it stood
  slide(w, 4, 180, 9, 0, 0)
  eq(w.gear(), "R", "still R four seconds on")
end)

test("a donut from rest: the throttle in, the car turning on the spot with its travel against its nose: no R",
function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(30, 0)
  slide(w, 3, 140, 3, 1, 0, function(i)
    if w.gear() == "R" then error("frame " .. i .. ": R in a donut") end
  end)
end)

test("a keyboard alone: W held in a spin is no reverse, S held is; backing up from rest with S as ever", function()
  local w = H.sim({noPad = true})
  fake.enter(w.car)
  w.st.keyThrottle = true
  w.step(60 * 6, 1)
  slide(w, 1, 140, 14, 1, 0, function(i)
    if w.gear() == "R" then error("W held, frame " .. i .. ": R") end
  end)
  w.st.keyThrottle = false
  w.st.keyBrake = true
  slide(w, 0.5, 140, 14, 0, 0)
  eq(w.gear(), "R", "S held, moving against the nose: R")
  w.st.keyBrake = false
  -- from rest
  w = H.sim({noPad = true})
  fake.enter(w.car)
  w.step(30, 0)
  w.st.keyBrake = true
  slide(w, 1, 180, 3, 0, 0)
  eq(w.gear(), "R", "S from rest: R")
end)

-- (the handbrake's control is read on every frame at speed, as ever: the pedals' controls are the ones counted)
local PEDALS = {[H.joaat("INPUT_VEH_ACCELERATE")] = true, [H.joaat("INPUT_VEH_BRAKE")] = true}
local function pedalReads()
  local n = 0
  for _, c in ipairs(fake.called("PAD::IS_CONTROL_PRESSED")) do
    if PEDALS[c.args[2]] then n = n + 1 end
  end
  return n
end
test("driving forwards asks the game nothing more for this: no pedal's control is read unless the car moves " ..
  "against its nose", function()
  local w = second()
  local n = pedalReads()
  slide(w, 2, 60, 20, 1)
  slide(w, 2, 0, 20, 1)
  slide(w, 2, 100, 20, 1)
  eq(pedalReads(), n, "slides of 60 and 100 degrees and a straight, on the pad's throttle: none")
  -- against the nose on the pad's throttle: the pad says the throttle is in, and nothing is asked of the game
  slide(w, 2, 140, 20, 1)
  eq(pedalReads(), n, "a slide of 140 degrees on the pad's throttle: none either")
  -- backing up (R): none once it has begun
  slide(w, 0.5, 140, 12, 0, 1)
  eq(w.gear(), "R", "(reversing)")
  local m = pedalReads()
  slide(w, 2, 140, 12, 0, 1)
  -- (one a frame: the gearbox's own look at the keyboard's throttle while the pad's is out, as ever)
  eq(pedalReads() - m, 120, "reversing with the brake held for two seconds: nothing more than the gearbox's own")
end)
