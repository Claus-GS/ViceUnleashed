-- The ignition: a stall really turns the engine off, and so does getting into a standing car; a half turn of the left
-- stick, like a key, cranks it, and it catches in first or second or with the clutch in.
local H = dofile("tests/support/carsim.lua")

local ENGINE = "VEHICLE::SET_VEHICLE_ENGINE_ON"
local function engine(on)
  local n = 0
  for _, c in ipairs(fake.called(ENGINE)) do
    if c.args[2] == on then n = n + 1 end
  end
  return n
end
local function lastEngine()
  local t = fake.called(ENGINE)
  return t[#t] and t[#t].args or {}
end

-- the left stick turned round from START (radians) by TURN, in STEPS frames
local function turnKey(w, turn, steps, start)
  start = start or -math.pi / 2
  for i = 0, steps do
    local a = start + turn * i / steps
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.step(1, 0)
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
end

-- the panel says why the engine is off, and STARTING while it cranks
local function shows(w, word)
  return w.label(word) or w.label("STARTING")
end

-- the player on foot beside the car, seen there by the mod: the car he gets into next is one he got into
local function sim(opts)
  opts = opts or {}
  opts.config = opts.config or H.with({ignition = true})
  local w = H.sim(opts)
  if not opts.noPad then fake.pad_state = {lx = 0, ly = 0} end
  w.step(2, 0)
  return w
end
-- the same with Starter sound off: the key's start puts the engine on at once, as it did before there was a starter
local function simQuiet(opts)
  opts = opts or {}
  opts.config = H.with({ignition = true, starter_sound = false})
  return sim(opts)
end

test("getting into a standing car: the engine is off until the stick is turned half a circle", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "the panel says the engine is off")
  ok(w.label("L"), "the key's dial shows the left stick")
  ok(not w.label("KEY") and not w.has("TURN"), "and no words")
  eq(engine(false), 10, "the game is asked to keep the engine off on every frame")
  local a = lastEngine()
  ok(a[2] == false and a[3] == true and a[4] == true, "off at once, and not to be started by the game itself")
  w.step(60, 1)
  ok(w.st.speed < 0.5 and not w.st.engine, "the throttle does nothing: " .. w.kmh())
  turnKey(w, math.pi / 3, 20)
  w.step(60, 0)
  ok(shows(w, "ENGINE OFF"), "a sixth of a turn isn't enough")
  turnKey(w, math.pi * 1.1, 30)
  w.step(2, 0)
  ok(not shows(w, "ENGINE OFF"), "started, for the mod: the gear is on the panel")
  eq(engine(true), 1, "the game's engine asked on, once")
  a = lastEngine()
  ok(a[2] == true and a[3] == false and a[4] == false, "its own start (not at once), the game free to start it again")
  ok(not w.st.engine and w.st.starters == 1, "the game's starter turns")
  w.step(48, 0)
  ok(w.st.engine and not w.st.starterCut, "and the engine runs when the starter has had its time")
  w.step(60, 0)
  ok(not w.label("L"), "the dial goes")
  local offs = engine(false)
  w.step(120, 1)
  ok(w.st.speed > 5, "and away: " .. w.kmh())
  eq(engine(false), offs, "the engine never asked off again once it runs")
  local ons = engine(true)
  w.step(120, 1)
  eq(engine(true), ons, "and left alone altogether three seconds after the start")
  ok(not w.logged("didn't stay off"), "nothing given up on")
end)

-- Dec 24: a LibertyCity commenter's word, which he took up: "turning the stick to ignite the engine it now does not
-- have an ignition sound any longer ... The starter sound is what makes it cool". The key's start was "at once",
-- which skips the game's starter.
test("the key's start is the game's own: the starter turns for its own time, nothing cuts it short, and the car " ..
  "pulls away on the held throttle as soon as the engine runs", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)  -- (the half turn is complete on its last frames)
  w.step(2, 1)
  local a = lastEngine()
  ok(a[2] == true and a[3] == false and a[4] == false, "the game's own start is asked for, not at once")
  eq(w.st.starters, 1, "the starter turns")
  local ons = engine(true)
  w.step(36, 1)  -- 0.6 s on: the starter still turns (0.7 s in the stand-in)
  ok(not w.st.engine and not w.st.starterCut, "still on the starter")
  eq(engine(true), ons, "nothing more is asked of the engine meanwhile")
  ok(w.st.speed < 0.5, "the car stands, the throttle down: " .. w.kmh())
  ok(w.gear() == "1" and not shows(w, "ENGINE OFF"), "the panel shows the gear")
  w.step(10, 1)
  ok(w.st.engine and not w.st.starterCut, "the engine runs: the starter had its time")
  ok(math.abs(w.st.starterRan - 700) <= 32, "all of it: " .. tostring(w.st.starterRan) .. " ms")
  w.step(60, 1)
  ok(w.st.speed > 2, "and it pulls away on the held throttle: " .. w.kmh())
  eq(w.st.starters, 1, "one start")
  eq(w.count("stopped after an error"), 0, "no error")
end)

test("a game whose own start doesn't bring the engine on: on at once a second and a half after the turn, and held " ..
  "on as before", function()
  local w = sim({starterNever = true})
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  w.step(2, 1)
  eq(w.st.starters, 1, "the starter asked for")
  w.step(85, 1)  -- 1.4 s
  ok(not w.st.engine, "a second and a half are the starter's")
  w.step(10, 1)
  ok(w.st.engine, "then the engine is put on at once")
  local a = lastEngine()
  ok(a[2] == true and a[3] == true and a[4] == false, "at once, the game free to start it again")
  -- held on: a game that takes it off again has it back on the next frame
  w.step(20, 1)
  w.st.engine, w.st.noAutoStart = false, true
  w.step(1, 1)
  ok(w.st.engine, "taken off by the game: on again the next frame")
  w.step(120, 1)
  ok(w.st.speed > 5, "and it drives off: " .. w.kmh())
  local ons = engine(true)
  w.st.engine, w.st.noAutoStart = false, true
  w.step(30, 1)
  eq(engine(true), ons, "left alone three seconds after the turn")
end)

test("a starter slower than a second and a half is cut there: the wait for the engine has an end", function()
  local w = sim({starterMs = 4000})
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  w.step(100, 1)
  ok(w.st.engine and w.st.starterCut, "running, the starter cut")
  ok(math.abs(w.st.starterRan - 1500) <= 48, "after a second and a half: " .. tostring(w.st.starterRan) .. " ms")
end)

test("a stall while the starter still turns: the engine is off at once, and the key starts it again", function()
  local w = sim({starterMs = 1200})
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  w.step(3, 0)
  ok(not w.st.engine and w.st.starters == 1, "on the starter")
  w.press("b") w.press("b")  -- into third, standing, the clutch out
  w.step(40, 1)
  ok(shows(w, "STALLED") and not w.st.engine and w.st.starterCut, "stalled: the starter stops, the engine off")
  w.st.starterCut = nil
  w.step(120, 1)
  ok(not w.st.engine and w.st.speed < 0.5, "and it stays off, the mod asking nothing on: " .. w.kmh())
  w.press("x") w.press("x")
  turnKey(w, math.pi * 1.1, 30)
  w.step(10, 0)
  ok(not w.st.engine and w.st.starters == 2, "the key again: the starter again")
  w.step(80, 0)  -- (1.2 s in this stand-in)
  ok(w.st.engine and not w.st.starterCut, "and it runs")
end)

test("Starter sound off: the key's start is at once, as it was", function()
  local w = simQuiet()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.1, 30)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "cranking")
  w.step(40, 0)
  ok(not shows(w, "ENGINE OFF"), "started")
  local a = lastEngine()
  ok(a[2] == true and a[3] == true and a[4] == false, "on at once, the game free to start it again")
  eq(w.st.starters, 0, "no starter")
  ok(w.logged("the key turned: the engine started (gear 1"), "the log says so")
  w.step(60, 0)
  w.step(120, 1)
  ok(w.st.speed > 5, "and away: " .. w.kmh())
  local ons = engine(true)
  w.step(120, 1)
  eq(engine(true), ons, "and left alone altogether a second and a half after the start")
end)

-- His word, Dec 22, 4:01 AM: "the engine starts sometimes if the surface is too light, you can't really see it". The
-- dial was white alone: lost on a pale road, on sand and against the sky.
test("the key's dial shows on light ground: every white mark has a dark rim drawn under it", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  fake.draws = {}
  w.step(1, 0)
  local function dark(c) return c >> 8 == 0x12061A and c & 0xFF >= 0x80 end
  local function white(c) return c >> 8 == 0xFFFFFF end
  local dots, rimmed, arrow, arrowRim = 0, 0, false, false
  local under = {}  -- the dark marks drawn so far, by where their middle is
  local function key(x, y) return string.format("%.4f,%.4f", x, y) end
  for _, d in ipairs(fake.draws) do
    if d.kind == "gradient" and math.abs(d.x + d.w / 2 - 0.68) < 0.05 and math.abs(d.y + d.h / 2 - 0.72) < 0.08 then
      local k = key(d.x + d.w / 2, d.y + d.h / 2)
      if dark(d.from) then
        under[k] = math.max(under[k] or 0, d.h)
      elseif white(d.from) then
        dots = dots + 1
        if under[k] and under[k] > d.h then rimmed = rimmed + 1 end
      end
    elseif d.kind == "poly" and math.abs(d.points[1] - 0.68) < 0.05 and math.abs(d.points[2] - 0.72) < 0.08 then
      if dark(d.color) then arrowRim = true elseif white(d.color) then arrow = arrowRim end
    end
  end
  ok(dots >= 15, "the arc's dots, the stick's ring and its cap are drawn: " .. dots)
  eq(rimmed, dots, "each over a bigger dark one")
  ok(arrow, "and the arrowhead over a dark one, drawn first")
end)

test("Starter sound off: the key turned, the engine catches within a quarter of a second (it took 0.6 s more)",
function()
  local w = simQuiet()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)  -- (the half turn is complete on its last frames)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "on the starter as the turn ends")
  w.step(15, 1)  -- a quarter of a second, the throttle held
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "running")
  w.step(60, 1)
  ok(w.st.speed > 2, "and it pulls away on the held throttle: " .. w.kmh())
end)

test("Starter sound off: for a second and a half after the key's start the engine is kept on: a game that takes " ..
  "it off again (its own starter) has it back on the next frame", function()
  -- (his word, Dec 22, 1:16 AM, the throttle held all the way after a stall: "sometimes it goes and then it seems
  -- like it stops and then it gets turned on again")
  local w = simQuiet()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  w.step(15, 1)
  ok(w.st.engine, "started")
  for _, after in ipairs({1, 20, 60}) do  -- frames after that: the game takes the engine off, not to start by itself
    w.step(after == 1 and 1 or 19, 1)
    w.st.engine, w.st.noAutoStart = false, true
    w.step(1, 1)
    ok(w.st.engine, "taken off " .. after .. " frames after the start: on again the next frame")
  end
  w.step(60, 1)
  ok(w.st.speed > 5, "and it drives off: " .. w.kmh())
  -- a second and a half on, the engine is the game's own again: the mod asks nothing more of it
  w.step(60, 1)
  local ons = engine(true)
  w.st.engine, w.st.noAutoStart = false, true
  w.step(30, 1)
  eq(engine(true), ons, "left alone after that")
  ok(not w.st.engine, "(the game's own doing stands)")
end)

test("a stall, a turn of the key that doesn't start it and one that does each say a line in the log", function()
  local w = sim()
  fake.enter(w.car)
  w.step(5, 0)
  turnKey(w, math.pi * 1.1, 30)
  w.step(50, 0)
  ok(w.logged("the key turned: the engine is on the game's starter (gear 1"), "the first start is in the log")
  w.press("b") w.press("b")
  w.step(60 * 2, 1)
  ok(shows(w, "STALLED"), "stalled")
  ok(w.logged("stalled in gear 3 at"), "the stall is in the log")
  turnKey(w, math.pi * 1.1, 30)
  w.step(60, 0)
  ok(w.logged("the key turned: no start in gear 3"), "and the turn that didn't start it")
  eq(w.count("stopped after an error"), 0, "no error")
end)

test("a stalled car keeps Circle and Square from the game while somebody drives it; left alone for three seconds " ..
  "they are the game's", function()
  -- (his word, Dec 22, 1:15 AM: "when the car is stalled, circle and square are active. So let's make sure that
  -- doesn't work"; they were the game's again after a second at a standstill with the throttle out)
  local w = sim()
  fake.enter(w.car)
  w.step(5, 0)
  turnKey(w, math.pi * 1.1, 30)
  w.step(50, 0)
  w.press("b") w.press("b")
  w.step(60 * 2, 1)
  ok(shows(w, "STALLED") and w.st.speed < 0.5, "stalled, standing")
  w.step(60 * 2, 0)
  eq(w.st.hide & 6, 6, "two seconds stalled with the throttle out: Circle and Square still kept from the game")
  w.step(60 * 2, 0)
  eq(w.st.hide & 6, 0, "four: a screen of the game's may be up, they are its own (HAND.restTick)")
  w.step(2, 0, 0.2)
  eq(w.st.hide & 6, 6, "the brake touched: kept")
  w.press("x")
  w.step(3, 0)
  eq(w.gear(), "2", "and the mod still shifts by them: down to second, to start it")
  eq(w.st.hide & 6, 6, "kept")
  fake.phone_open = true
  w.step(10, 0)
  eq(w.st.hide, 0, "the phone open: the game's")
  fake.phone_open = false
  w.step(10, 0)
  eq(w.st.hide & 6, 6, "the phone away: kept again")
  fake.press("F12")
  w.step(5, 0)
  ok(w.menuUp() and w.st.hide & 6 == 6, "the mod's own menu takes the pad's buttons itself")
  fake.press("F12")
  w.step(5, 0)
  turnKey(w, math.pi * 1.1, 30)
  w.step(30, 0)
  ok(not shows(w, "STALLED"), "started in second")
  eq(w.st.hide & 6, 6, "and kept as ever")
end)

test("the turn counts either way", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, -math.pi * 1.1, 30, 0)
  w.step(50, 0)
  ok(not shows(w, "ENGINE OFF"), "turned the other way: started")
end)

test("a quick turn counts though the mod misses frames of it", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.1, 2)  -- half a circle in three frames: 100 degrees between two of them
  w.step(50, 0)
  ok(not shows(w, "ENGINE OFF"), "started")
end)

test("a quick flick across the middle isn't a turn", function()
  local w2 = sim()
  fake.enter(w2.car)
  w2.step(10, 0)
  ok(shows(w2, "ENGINE OFF"), "off")
  for _ = 1, 4 do
    fake.pad_state.lx, fake.pad_state.ly = 1, 0 w2.step(2, 0)
    fake.pad_state.lx, fake.pad_state.ly = -1, 0 w2.step(2, 0)
  end
  fake.pad_state.lx = 0
  w2.step(60, 0)
  ok(shows(w2, "ENGINE OFF"), "steering left and right doesn't start it")
end)

test("a stall turns the engine off; the key starts it again in second, not in third", function()
  local w = sim()
  fake.enter(w.car)
  w.step(5, 0)
  turnKey(w, math.pi * 1.1, 30)
  w.step(50, 0)
  ok(not shows(w, "ENGINE OFF"), "running")
  w.press("b") w.press("b")
  eq(w.gear(), "3", "in third")
  local offs = engine(false)
  w.step(60 * 2, 1)
  ok(shows(w, "STALLED"), "stalled")
  ok(engine(false) > offs and not w.st.engine, "the engine off again")
  turnKey(w, math.pi * 1.1, 30)
  w.step(60, 0)
  ok(shows(w, "STALLED"), "in third with the clutch out it turns over but doesn't catch")
  w.press("x")
  turnKey(w, math.pi * 1.1, 30)
  w.step(60, 0)
  ok(not shows(w, "STALLED"), "in second it starts")
  w.step(120, 1)
  ok(w.st.speed > 5, "and away: " .. w.kmh())
end)

test("a moving car keeps its engine", function()
  local w = sim()
  w.st.speed = 20
  fake.enter(w.car)
  w.step(10, 1)
  ok(not shows(w, "ENGINE OFF"), "running")
  eq(engine(false), 0, "never turned off")
end)

test("the car the player sits in as the mod loads keeps its engine (a reload costs no turn of the key)", function()
  local w = H.sim({config = H.with({ignition = true})})
  fake.pad_state = {lx = 0, ly = 0}
  fake.enter(w.car)
  w.step(30, 0)
  ok(not shows(w, "ENGINE OFF"), "running")
  eq(engine(false), 0, "never turned off")
  w.step(120, 1)
  ok(w.st.speed > 5, "drives: " .. w.kmh())
end)

test("getting out with the engine off leaves it off, the game free to start it; getting in again, the key again",
function()
  local w2 = sim()
  fake.enter(w2.car)
  w2.step(10, 0)
  fake.enter(nil)
  w2.step(5, 0)
  local a = lastEngine()
  ok(a[2] == false and a[4] == false, "left off, and the game may start it by itself")
  eq(engine(true), 0, "not started by the mod")
  fake.enter(w2.car)
  w2.step(10, 0)
  ok(shows(w2, "ENGINE OFF"), "in again: the key again")
end)

test("the mod switched off with the engine off: the engine runs again, and no key when it is switched back on",
function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "off")
  w.hand = 0  -- (no throttle while the menu is worked)
  w.power()
  fake.press("F12") w.step(3, 0)
  ok(w.logged("ViceUnleashed OFF") or fake.noted("ViceUnleashed OFF"), "switched off")
  local a = lastEngine()
  ok(a[2] == true and a[4] == false and w.st.engine, "the engine handed back running: he still sits in it")
  fake.key("RETURN", true) w.step(1, 0) fake.key("RETURN", false) w.step(3, 0)
  fake.press("F12") w.step(3, 0)
  ok(not shows(w, "ENGINE OFF"), "switched on again: no key")
  w.step(120, 1)
  ok(w.st.speed > 5, "drives: " .. w.kmh())
end)

test("the gears spread again from the menu with the engine off: it stays off, and the key still starts it", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  fake.press("F12") w.step(3, 0)
  local before = w.count(" gears, top speeds")
  ok(w.click("Gearing >") and w.label("Gears"), "the gears' page, the cursor on its first row")
  fake.key("RIGHT", true) w.step(1, 0) fake.key("RIGHT", false) w.step(3, 0)
  ok(w.count(" gears, top speeds") > before, "the gears were spread again")
  fake.press("F12") w.step(3, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "still off")
  eq(engine(true), 0, "never started meanwhile")
  turnKey(w, math.pi * 1.1, 30)
  w.step(50, 0)
  ok(not shows(w, "ENGINE OFF") and w.st.engine, "the key starts it")
end)

test("a pause keeps an engine that is off, off", function()
  local w = sim()
  fake.enter(w.car)
  for _ = 1, 30 do fake.game_time = fake.game_time + 16 w.step(1, 0) end  -- the game's clock runs
  ok(shows(w, "ENGINE OFF"), "off")
  local offs = engine(false)
  w.step(30, 0)  -- the game's clock stops: paused
  ok(engine(false) < offs + 15, "the mod leaves the car alone while paused")
  for _ = 1, 30 do fake.game_time = fake.game_time + 16 w.step(1, 0) end
  eq(engine(true), 0, "not started by the pause")
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "still off after it")
end)

test("a keyboard alone has no key to turn: the engine is the game's", function()
  local w = sim({noPad = true})
  fake.enter(w.car)
  w.step(10, 0)
  ok(not shows(w, "ENGINE OFF") and not w.label("L"), "no engine off, no dial")
  eq(engine(false), 0, "never turned off")
  w.st.keyThrottle = true
  w.step(120, 1)
  ok(w.st.speed > 5, "drives: " .. w.kmh())
end)

test("a keyboard with key_ignition set: that key starts it", function()
  local w = sim({noPad = true, config = H.with({ignition = true, key_ignition = '"K"'})})
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "off")
  fake.key("K", true) w.step(2, 0) fake.key("K", false)
  w.step(50, 0)
  ok(not shows(w, "ENGINE OFF") and w.st.engine, "started")
end)

test("a game that doesn't keep the engine off: given up on, twice and the key is left out for the run", function()
  local w = sim({engineStaysOn = true, plugin = false})
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "the mod takes it for off")
  w.step(200, 1)
  ok(w.logged("didn't stay off"), "the car drove off on the throttle: said so")
  ok(not shows(w, "ENGINE OFF") and not w.label("L"), "the panel and the dial follow")
  ok(w.st.speed > 5, "and it drives: " .. w.kmh())
  -- the second car
  w.st.speed = 0
  fake.enter(nil) w.step(5, 0)
  fake.enter(w.car) w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "tried once more")
  w.step(200, 1)
  ok(w.logged("again this run"), "given up on for the run")
  w.st.speed = 0
  fake.enter(nil) w.step(5, 0)
  fake.enter(w.car) w.step(10, 0)
  ok(not shows(w, "ENGINE OFF"), "no key any more")
end)

test("with ignition off nothing changes: no engine calls", function()
  local w = H.sim()
  fake.pad_state = {lx = 0, ly = 0}
  w.step(2, 0)
  fake.enter(w.car)
  w.step(30, 1)
  eq(engine(false) + engine(true), 0, "no calls")
  ok(not w.label("L"), "no key's dial")
  ok(w.st.speed > 2, "drives away")
end)

-- (his rule: no camera added and no camera switch anywhere: the key must cost the drift camera none)
test("the key costs the drift camera nothing: it starts, shows and looks as without it", function()
  local function drive(ignition)
    fake.reset()
    local w = H.sim({config = H.with({ignition = ignition, drift_cam = true})})
    fake.pad_state = {lx = 0, ly = 0}
    w.step(2, 0)
    fake.enter(w.car)
    w.step(30, 0)
    if ignition then
      ok(shows(w, "ENGINE OFF"), "the engine is off")
      turnKey(w, math.pi * 1.1, 30)
    else
      w.step(31, 0)
    end
    w.step(60, 0)
    w.step(60 * 6, 1)
    ok(w.st.speed > 10, "driving: " .. w.kmh())
    return {cams = #w.st.cams, starts = w.starts(), offs = w.st.camOffs, on = w.camOn(), look = w.st.chase.look}
  end
  local with, without = drive(true), drive(false)
  eq(with.cams, 0, "no script camera with the key") eq(without.cams, 0, "nor without it")
  eq(with.starts, without.starts, "camera starts")
  eq(with.offs, without.offs, "times the drift camera went off")
  ok(with.on and without.on, "the drift camera shows in both")
  eq(with.look, without.look, "and looks the same way")
end)

-- his word (Dec 23, 12:59 AM): "let's add in gearing switchable on off for the ignition start"
test("the Gearing page's Ignition start switch: off, the engine is back at once and stays on; kept; on again, the key",
function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "in a standing car with the ignition: the engine off")
  fake.press("F12")
  w.step(2, 0)
  ok(w.click("Gearing >"), "the Gearing page")
  w.step(2, 0)
  ok(w.click("Ignition start"), "switched off")
  w.step(5, 0)
  ok(w.store():find('"ignition":false', 1, true), "kept: " .. w.store())
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the engine is running again, no key turned")
  fake.press("F12")
  w.step(3, 0)
  ok(not w.label("L"), "no key dial")
  w.step(120, 1)
  ok(w.st.speed > 5, "drives: " .. w.kmh())
  -- out and in again: no key
  w.step(60, 0)
  fake.enter(nil)
  w.step(5, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(not shows(w, "ENGINE OFF"), "getting in again: the engine as the game has it")
  -- on again
  fake.press("F12")
  w.step(2, 0)
  ok(w.click("Gearing >"), "the Gearing page again")
  w.step(2, 0)
  ok(w.click("Ignition start"), "switched on")
  w.step(3, 0)
  ok(w.store():find('"ignition":true', 1, true), "kept: " .. w.store())
end)

test("the key page's Starter sound switch: there only with the key on; off, the key's start is at " ..
  "once; kept", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  fake.press("F12")
  w.step(2, 0)
  ok(w.go("Cars >", "Key settings >"), "the key's page")
  w.step(2, 0)
  ok(w.label("Starter sound"), "has the switch")
  ok(w.click("Starter sound"), "switched off")
  w.step(3, 0)
  ok(w.store():find('"starter_sound":false', 1, true), "kept: " .. w.store())
  ok(w.click("Back") and w.click("Ignition start"), "the key switched off")
  w.step(3, 0)
  ok(not w.label("Key settings >"), "without the key there is no starter to switch")
  ok(w.click("Ignition start"), "and on again")
  w.step(3, 0)
  ok(w.go("Cars >", "Key settings >") and w.label("Starter sound"), "the switch is back")
  fake.press("F12")
  w.step(3, 0)
  -- (the key was switched off and on: the engine is the game's until the car is got into again)
  fake.enter(nil)
  w.st.speed = 0
  w.step(5, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "got in again: the engine off")
  turnKey(w, math.pi * 1.1, 30)
  w.step(20, 0)
  ok(w.st.engine and w.st.starters == 0, "the key's start: at once, no starter")
end)

-- ---- off by hand -------------------------------------------------------------------------------------------------
-- (Dec 24: a LibertyCity commenter's word, "You cannot turn the engine off once it is started")
local HALF, FULL = math.pi * 1.1, math.pi * 2.1  -- the turn that starts the engine; the one that switches it off
-- The engine started with the key, the car standing since with the stick let go: where a turn back counts
local function running(opts)
  local w = sim(opts)
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, HALF, 30)
  w.step(150, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "started with the key")
  return w
end
-- the stick turned round as turnKey turns it, with pedals, and left where the turn ends (KEEP) or let go
local function turnWith(w, turn, steps, throttle, brake, each, keep)
  for i = 0, steps do
    local a = -math.pi / 2 + turn * i / steps
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.step(1, throttle or 0, brake)
    if each then each() end
  end
  if not keep then fake.pad_state.lx, fake.pad_state.ly = 0, 0 end
end
-- the key's dial as drawn on the last frame: how many of its arc's thirteen dots are lit (nil: no dial)
local function dial(w)
  if not w.label("L") then return nil end
  local lit = 0
  for _, d in ipairs(fake.draws) do
    if d.kind == "gradient" and d.from == 0xFFFFFFFF and d.line == 0 then lit = lit + 1 end
  end
  return lit
end

test("the stick turned a full circle with the car standing switches the engine off, and a half turn starts it again",
function()
  local w = running()
  local offs = engine(false)
  eq(w.count("the key turned with the car standing"), 0, "nothing said yet")
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "the engine is off and the panel says so")
  eq(dial(w), 0, "the key's dial shows how to start it, none of its dots lit")
  ok(engine(false) > offs, "the game's engine asked off")
  local a = lastEngine()
  ok(a[2] == false and a[3] == true and a[4] == true, "off at once, and not to be started by the game itself")
  eq(w.count("the key turned with the car standing: the engine is off"), 1, "the log says so, once")
  w.step(60, 1)
  ok(w.st.speed < 0.5 and not w.st.engine, "the throttle does nothing: " .. w.kmh())
  w.step(30, 0)
  turnKey(w, HALF, 30)
  w.step(60, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "a half turn starts it again")
  eq(w.st.starters, 2, "on the game's starter, as the first time")
  w.step(120, 1)
  ok(w.st.speed > 5, "and away: " .. w.kmh())
end)

test("off by hand, the other way round and with a quick turn: as the key's start takes them", function()
  local w = running()
  turnKey(w, -FULL, 40, 0)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "turned the other way: off")
  w.step(20, 0)
  turnKey(w, HALF, 30)
  w.step(150, 0)
  ok(w.st.engine, "started again")
  turnKey(w, FULL, 5)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "a full circle in six frames: off")
end)

test("half a circle doesn't switch it off: the thumb rolled round the rim from lock to lock, and back", function()
  local w = running()
  local offs = engine(false)
  local function roll(from, to, steps)
    for i = 0, steps do
      local a = from + (to - from) * i / steps
      fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
      w.step(1, 0)
    end
  end
  for _ = 1, 6 do
    fake.pad_state.lx, fake.pad_state.ly = 0, 0
    w.step(4, 0)
    fake.pad_state.lx, fake.pad_state.ly = -1, 0  -- full left, from the middle
    w.step(6, 0)
    roll(math.pi, 0, 12)             -- over the top to full right
    w.step(6, 0)
    roll(0, math.pi, 12)             -- and back the way it came
    w.step(6, 0)
    roll(math.pi, 2 * math.pi, 12)   -- under the bottom to full right
    w.step(6, 0)
    roll(2 * math.pi, math.pi, 12)   -- and back
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(5, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the engine runs")
  eq(engine(false), offs, "never asked off")
  eq(w.count("the key turned with the car standing"), 0, "nothing switched off")
  -- three quarters round, one way, isn't a full circle either
  turnKey(w, math.pi * 1.6, 40)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "three quarters of a circle: the engine runs")
end)

test("past the half the key's dial shows it turning back: lit, its dots going out as the stick goes on round",
function()
  local w = running()
  eq(dial(w), nil, "no dial while the engine runs")
  -- up to the half: nothing on the screen
  local seen = false
  turnWith(w, math.pi * 0.9, 20, 0, 0, function() seen = seen or dial(w) ~= nil end, true)
  ok(not seen, "under half a circle nothing shows")
  -- on to a little past the half: the dial, nearly all of its dots lit
  for i = 0, 6 do
    local a = -math.pi / 2 + math.pi * (0.9 + 0.2 * i / 6)
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.step(1, 0)
  end
  local first = dial(w)
  ok(first and first >= 11, "past the half the dial comes up lit: " .. tostring(first))
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the engine still runs")
  -- on round: fewer and fewer, never more
  local last, grew = first, false
  for i = 1, 20 do
    local a = -math.pi / 2 + math.pi * (1.1 + 0.8 * i / 20)
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.step(1, 0)
    local n = dial(w)
    ok(n ~= nil, "the dial stays up while the stick goes round")
    grew = grew or n > last
    last = n
  end
  ok(not grew, "the dots only go out")
  ok(last <= 2, "nearly all out just before the full circle: " .. last)
  ok(w.st.engine, "and the engine runs until the circle is full")
  -- the stick let go there: the dial goes, the engine runs
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(3, 0)
  eq(dial(w), nil, "let go: no dial")
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "and the engine runs")
  -- held out past the half, not moving: the dial goes after three seconds
  turnWith(w, math.pi * 1.2, 30, 0, 0, nil, true)
  ok(dial(w) ~= nil, "past the half again: the dial")
  w.step(200, 0)
  eq(dial(w), nil, "the stick held there: the dial goes")
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "and the engine runs")
end)

test("a moving car keeps its engine, whatever the stick does", function()
  local w = running()
  w.step(150, 1)
  ok(w.st.speed > 8, "driving: " .. w.kmh())
  local offs = engine(false)
  local seen = false
  for _ = 1, 6 do turnWith(w, math.pi * 4, 60, 0.6, 0, function() seen = seen or dial(w) ~= nil end) end
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the stick whirled at speed: the engine runs")
  -- rolling out, off the throttle, down to a walking pace
  for _ = 1, 40 do
    turnWith(w, math.pi * 4, 60, 0, 0, function() seen = seen or dial(w) ~= nil end)
    if w.st.speed < 1 then break end
  end
  ok(w.st.speed >= 0.5, "still rolling: " .. w.kmh())
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "whirled while it rolls out: the engine runs")
  eq(engine(false), offs, "never asked off")
  ok(not seen, "and the key's dial never came up")
end)

test("a pedal down keeps the engine: the throttle held, the brake held", function()
  local w = running()
  -- the throttle a little way in, the car held where it is (a burnout, a wall)
  turnWith(w, math.pi * 5, 80, 0.3, 0, function() w.st.speed = 0 end)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "turned with the throttle in: the engine runs")
  w.step(60, 0)
  -- the brake held, standing (the car held: the brake alone would back it up)
  turnWith(w, math.pi * 5, 80, 0, 1, function() w.st.speed = 0 end)
  w.st.speed = 0
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "turned with the brake held: the engine runs")
  -- a pedal touched in the middle of the turn drops it
  w.step(60, 0)
  turnWith(w, math.pi * 1.5, 30, 0, 0, nil, true)
  w.step(1, 0.5)
  w.st.speed = 0
  for i = 0, 20 do
    local a = -math.pi / 2 + math.pi * (1.5 + 0.7 * i / 20)
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.step(1, 0)
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the throttle touched halfway round: the engine runs")
  -- both let go, half a second, and it is the key again
  w.step(60, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF"), "the pedals out: off")
end)

test("a car that has only just stopped keeps its engine: half a second standing, the stick let go, then the turn",
function()
  local w = running()
  w.step(150, 1)
  -- stopped dead with the stick already going round (a slide's end): the turn began before it stood
  fake.pad_state.lx, fake.pad_state.ly = 0, -1
  w.st.speed = 0
  turnWith(w, math.pi * 4.2, 100)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "a turn begun as it stopped: the engine runs")
  -- stopped, the stick let go for a quarter of a second only, then turned
  w.step(150, 1)
  w.st.speed = 0
  w.step(12, 0)
  turnWith(w, FULL, 14, 0, 0, nil, true)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "turned a quarter of a second after stopping: the engine runs")
  -- (the stick still out: it has to be let go once the car has stood its half second)
  w.step(60, 0)
  turnWith(w, FULL, 40, 0, 0, nil, true)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the stick never let go: the engine runs")
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(3, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "let go, then turned: off")
end)

test("the turn that started the engine, carried on round, doesn't switch it off again", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "off as he gets in")
  turnWith(w, math.pi * 10, 300, 0, 0, nil, true)  -- five times round, never let go
  ok(not shows(w, "ENGINE OFF"), "started, and not switched off by the same turn going on")
  w.step(120, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the stick held out where it ended: the engine runs")
  eq(w.st.starters, 1, "one start")
  eq(w.count("the key turned with the car standing"), 0, "never switched off")
end)

test("the turn that switched it off, carried on round, doesn't start it again: the stick is let go in between",
function()
  local w = running()
  turnWith(w, math.pi * 8, 240, 0, 0, nil, true)  -- four times round, never let go
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "off at the first full circle, and still off")
  eq(w.st.starters, 1, "no second start")
  w.step(60, 0)
  ok(not w.st.engine, "the stick held out: off")
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(3, 0)
  turnKey(w, HALF, 30)
  w.step(60, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "let go, then half a turn: started")
end)

test("steering while standing keeps the engine: lock to lock, a held lock, a wobble at one side", function()
  local w = running()
  local offs = engine(false)
  local seen = false
  local function step(n) for _ = 1, n do w.step(1, 0) seen = seen or dial(w) ~= nil end end
  for _ = 1, 8 do  -- lock to lock, through the middle
    fake.pad_state.lx, fake.pad_state.ly = -1, 0 step(10)
    fake.pad_state.lx, fake.pad_state.ly = 0, 0 step(2)
    fake.pad_state.lx, fake.pad_state.ly = 1, 0 step(10)
    fake.pad_state.lx, fake.pad_state.ly = 0, 0 step(2)
  end
  for _ = 1, 8 do  -- thrown from one lock to the other in one frame
    fake.pad_state.lx, fake.pad_state.ly = -1, 0 step(6)
    fake.pad_state.lx, fake.pad_state.ly = 1, 0 step(6)
  end
  fake.pad_state.lx, fake.pad_state.ly = -1, 0
  step(200)  -- a held lock
  for _ = 1, 10 do  -- a wobble round the left side: a third of a circle and back
    for i = 0, 10 do
      local a = math.pi - math.pi / 3 + (math.pi * 2 / 3) * i / 10
      fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
      step(1)
    end
    for i = 10, 0, -1 do
      local a = math.pi - math.pi / 3 + (math.pi * 2 / 3) * i / 10
      fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
      step(1)
    end
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  step(5)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the engine runs")
  eq(engine(false), offs, "never asked off")
  ok(not seen, "and the key's dial never came up")
  -- a slow turn, a full circle over more than three seconds, isn't the key either
  turnKey(w, FULL, 220)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "a full circle in three and a half seconds: the engine runs")
end)

test("a car off its wheels keeps its engine: the stick whirled to rock it back over", function()
  local w = running()
  w.st.wheels = false
  w.step(60, 0)
  local seen = false
  for _ = 1, 5 do
    turnWith(w, math.pi * 4, 60, 0, 0, function() seen = seen or dial(w) ~= nil end)
    w.step(5, 0)
  end
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "on its roof: the engine runs")
  ok(not seen, "and no dial")
  w.st.wheels = true
  w.step(60, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF"), "on its wheels again: the key")
end)

test("with a menu or the phone on the screen the stick is theirs: the mod's menu, the phone, another mod's menu, " ..
  "a held menu of the game's", function()
  local w = running()
  -- the mod's own menu
  fake.press("F12")
  w.step(40, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(w.st.engine, "the mod's menu open: the engine runs")
  fake.press("F12")
  w.step(5, 0)
  ok(not shows(w, "ENGINE OFF"), "and the panel has the gear")
  -- the phone
  fake.phone_open = true
  w.step(40, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the phone up: the engine runs")
  fake.phone_open = false
  -- another mod's menu
  fake.event("menu_opened", "{}")
  w.step(40, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "another mod's menu: the engine runs")
  fake.event("menu_closed", "{}")
  -- the game's menu on a held arrow (its Quick Navigation)
  fake.pad_state.down = true
  w.step(40, 0)
  local seen = false
  turnWith(w, FULL, 40, 0, 0, function() seen = seen or dial(w) ~= nil end)
  ok(w.st.engine, "the game's held menu: the engine runs")
  ok(not seen, "and no dial over it")
  -- the arrow let go while the stick still goes round: the turn under the menu doesn't carry over
  fake.pad_state.lx, fake.pad_state.ly = 0, -1
  w.step(2, 0)
  fake.pad_state.down = false
  turnWith(w, math.pi * 4.2, 100)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "a turn begun under it: the engine runs")
  -- all closed, the car standing: the key again
  w.step(60, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "nothing on the screen: off")
end)

test("the keyboard's key (key_ignition) switches it off too, standing: once a press, not over and over while held",
function()
  local w = sim({noPad = true, config = H.with({ignition = true, key_ignition = '"K"'})})
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "off as he gets in")
  -- held down: it starts, and the same press doesn't switch it off again
  fake.key("K", true)
  w.step(250, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the key held: started, and left running")
  eq(w.st.starters, 1, "one start")
  fake.key("K", false)
  w.step(40, 0)
  -- pressed again, standing: off, and it stays off while the key is held
  fake.key("K", true)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "pressed again: off")
  w.step(250, 0)
  ok(not w.st.engine, "held: still off")
  eq(w.st.starters, 1, "no start of its own")
  fake.key("K", false)
  w.step(5, 0)
  fake.key("K", true) w.step(2, 0) fake.key("K", false)
  w.step(60, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "let go and pressed: started")
  -- while driving the key does nothing
  w.st.keyThrottle = true
  w.step(150, 0)
  ok(w.st.speed > 5, "driving: " .. w.kmh())
  fake.key("K", true) w.step(20, 0) fake.key("K", false)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "pressed at speed: the engine runs")
end)

test("off by hand on the game's own gearbox too", function()
  local w = H.sim({config = H.with({native_gears = true, ignition = true})})
  fake.pad_state = {lx = 0, ly = 0}
  w.step(2, 0)
  fake.enter(w.car)
  local six = '{"ok":true,"count":6,"gear":1,"rpm":0.1}'
  local function run(n) for _ = 1, n do fake.event("viceshift:gearbox", six) w.step(1, 0) end end
  local function turn(by, steps)
    for i = 0, steps do
      local a = -math.pi / 2 + by * i / steps
      fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
      run(1)
    end
    fake.pad_state.lx, fake.pad_state.ly = 0, 0
  end
  run(20)
  ok(w.label("ENGINE OFF") and not w.st.engine, "off as he gets in")
  turn(HALF, 30)
  run(150)
  ok(not w.label("ENGINE OFF") and w.st.engine, "half a turn starts it")
  turn(HALF, 30)
  run(2)
  ok(not w.label("ENGINE OFF") and w.st.engine, "half a turn more, standing, leaves it running")
  run(20)
  turn(FULL, 40)
  run(2)
  ok(w.label("ENGINE OFF") and not w.st.engine, "a full circle, standing, switches it off")
  run(20)
  turn(HALF, 30)
  run(60)
  ok(not w.label("ENGINE OFF") and w.st.engine, "and half a turn starts it again")
end)

test("a car the key never started can be switched off too: the one he sits in as the mod loads", function()
  local w = H.sim({config = H.with({ignition = true})})
  fake.pad_state = {lx = 0, ly = 0}
  fake.enter(w.car)
  w.step(60, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "the engine runs, no key was turned")
  eq(engine(false), 0, "never turned off")
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "standing, the stick turned a full circle: off")
  w.step(20, 0)
  turnKey(w, HALF, 30)
  w.step(60, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "and the key starts it")
end)

test("switched off by hand, then out and in again with the stick never let go: the key starts it as ever",
function()
  local w = running()
  turnWith(w, FULL, 40, 0, 0, nil, true)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF"), "off, the stick still out")
  fake.enter(nil)
  w.st.speed = 0
  w.step(5, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "got in again: off")
  -- on round from where the stick is
  for i = 0, 30 do
    local a = -math.pi / 2 + FULL + HALF * i / 30
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.step(1, 0)
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(60, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "a half turn starts it, with no letting go first")
end)

test("a stall after it was switched off by hand and started again: the key as ever", function()
  local w = running()
  turnKey(w, FULL, 40)
  w.step(20, 0)
  turnKey(w, HALF, 30)
  w.step(150, 0)
  ok(w.st.engine, "off and on again by hand")
  -- up to third and down to a crawl: it stalls
  w.step(200, 1)
  w.press("b") w.step(30, 1) w.press("b") w.step(60, 1)
  for _ = 1, 400 do
    w.step(1, 0, 1)
    if w.st.speed < 0.3 then break end
  end
  w.st.speed = 0
  w.step(60, 0.2)
  ok(shows(w, "STALLED") and not w.st.engine, "stalled in third")
  w.press("x") w.press("x")
  turnKey(w, HALF, 30)
  w.step(60, 0)
  ok(w.st.engine and not shows(w, "STALLED"), "the key starts it")
end)

test("on a bike the stick is the rider's: nothing switched off", function()
  local w = sim({bike = true})
  fake.enter(w.car)
  w.step(60, 0)
  local offs = engine(false)
  for _ = 1, 4 do turnKey(w, math.pi * 4, 60) w.step(40, 0) end
  eq(engine(false), offs, "the engine never asked off")
  ok(not shows(w, "ENGINE OFF"), "and the panel doesn't say so")
end)

test("ignition_off = false: the turn does nothing while the engine runs; the key's start is as it was", function()
  local w = sim({config = H.with({ignition = true, ignition_off = false})})
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "off as he gets in")
  turnKey(w, HALF, 30)
  w.step(150, 0)
  ok(w.st.engine, "started")
  local offs = engine(false)
  local seen = false
  for _ = 1, 4 do
    turnWith(w, math.pi * 4, 60, 0, 0, function() seen = seen or dial(w) ~= nil end)
    w.step(40, 0)
  end
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "turned again, standing: the engine runs")
  eq(engine(false), offs, "never asked off")
  ok(not seen, "and no dial")
end)

test("standing with the engine running costs the game nothing more: no engine calls until the key is turned",
function()
  local w = running()
  w.step(150, 0)
  local n = #fake.called(ENGINE)
  w.step(300, 0)
  fake.pad_state.lx = -1
  w.step(100, 0)
  fake.pad_state.lx = 0
  w.step(100, 0)
  turnWith(w, math.pi * 1.5, 30)
  w.step(20, 0)
  eq(#fake.called(ENGINE), n, "the engine isn't asked anything while it runs")
end)

test("the key page's Engine off by hand switch: there only with the key on; off, the turn does " ..
  "nothing; kept", function()
  local w = running()
  fake.press("F12")
  w.step(2, 0)
  ok(w.go("Cars >", "Key settings >"), "the key's page")
  w.step(2, 0)
  ok(w.label("Engine off by hand"), "has the switch")
  ok(w.click("Engine off by hand"), "switched off")
  w.step(3, 0)
  ok(w.store():find('"ignition_off":false', 1, true), "kept: " .. w.store())
  ok(w.click("Back") and w.click("Ignition start"), "the key switched off")
  w.step(3, 0)
  ok(not w.label("Key settings >"), "without the key there is nothing to switch off with")
  ok(w.click("Ignition start"), "and on again")
  w.step(3, 0)
  ok(w.go("Cars >", "Key settings >") and w.label("Engine off by hand"), "the switch is back")
  fake.press("F12")
  w.st.speed = 0  -- (the rig's clicks step with the throttle in)
  w.step(60, 0)
  ok(w.st.speed < 0.1, "standing: " .. w.kmh())
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(w.st.engine and not shows(w, "ENGINE OFF"), "switched off in the menu: the turn does nothing")
  fake.press("F12")
  w.step(2, 0)
  ok(w.go("Cars >", "Key settings >"), "the key's page again")
  w.step(2, 0)
  ok(w.click("Engine off by hand"), "switched on")
  w.step(3, 0)
  ok(w.store():find('"ignition_off":true', 1, true), "kept: " .. w.store())
  fake.press("F12")
  w.st.speed = 0
  w.step(60, 0)
  turnKey(w, FULL, 40)
  w.step(2, 0)
  ok(shows(w, "ENGINE OFF") and not w.st.engine, "and on again: the turn switches the engine off")
end)

-- ---- a car taken from its driver (the review of Dec 24: "Pull a driver out at a light and the running car goes dead
-- until you do the key turn") ----------------------------------------------------------------------------------------
-- The game calls the car the player's to use from the moment he goes for its door; while he gets in, the driver is
-- still at the wheel (the stand-in's st.other).

test("a car taken from its driver keeps its engine: no key to turn, and it drives off", function()
  local w = sim()
  w.st.other = {}    -- a driver at the wheel
  fake.enter(w.car)  -- the player goes for the door and pulls him out
  w.step(40, 0)
  eq(engine(false), 0, "nothing is asked of the engine while the driver is pulled out")
  w.st.other = nil   -- the player at the wheel
  w.step(10, 0)
  ok(not shows(w, "ENGINE OFF"), "the engine runs on: no ENGINE OFF")
  ok(not w.label("L"), "and no key's dial")
  eq(engine(false), 0, "the engine was never asked off")
  ok(w.logged("this car was taken from its driver (at the wheel): its engine stays on, with no key to turn"),
    "the log says so")
  w.step(120, 1)
  ok(w.st.speed > 5, "it drives off: " .. w.kmh())
  eq(w.count("stopped after an error"), 0, "no error")
end)

-- (in the game the car is the player's to use only as he sits in it: all that is seen before that is seen on foot)
test("a car taken from its driver is known on foot too: at the wheel, just gone from it, or pulled out", function()
  for _, how in ipairs({"at the wheel", "gone from the wheel", "pulled out", "last at the wheel"}) do
    fake.reset()
    local w = sim()
    local me = fake.natives["PLAYER::PLAYER_PED_ID"] and fake.natives["PLAYER::PLAYER_PED_ID"]() or nil
    local seat = fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"]
    fake.enter(nil)
    w.step(30, 0)
    local afoot, driver = true, 4711
    fake.natives["ENTITY::DOES_ENTITY_EXIST"] = function() return true end
    fake.natives["PED::GET_VEHICLE_PED_IS_ENTERING"] = function()
      return afoot and (how == "at the wheel" or how == "gone from the wheel") and w.car or 0
    end
    fake.natives["PED::IS_PED_JACKING"] = function() return afoot and how == "pulled out" end
    fake.natives["VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT"] = function()
      if how == "gone from the wheel" or (how == "last at the wheel" and not afoot) then return driver end
      return me or 0
    end
    fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, i)
      if afoot then return how == "at the wheel" and driver or nil end
      return seat(v, i)
    end
    w.step(60, 0)
    afoot = false
    fake.enter(w.car)
    w.step(10, 0)
    ok(not shows(w, "ENGINE OFF"), how .. ": the engine runs on")
    ok(w.logged("taken from its driver (" .. how .. ")"), how .. ": the log says how it is known")
  end
end)

test("the same car, got out of and into again with nobody at the wheel, has its key again", function()
  local w = sim()
  w.st.other = H.person()
  fake.enter(w.car)
  w.step(20, 0)
  w.st.other = nil
  w.step(10, 0)
  ok(not shows(w, "ENGINE OFF"), "taken from its driver: running")
  fake.enter(nil)
  w.step(5, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "out and in again by himself: the key")
  eq(w.count("this car was taken from its driver"), 1, "said for the one time it was taken")
end)

test("another car than the one with a driver in it has its key: he gave that one up", function()
  local w = sim()
  local other = fake.vehicle(0xB1, {x = 6, y = 0, z = 0}, 0)
  local seat = fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"]
  fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, i)  -- (the driver sits in the other car)
    if v == other then return i == -1 and 4711 or nil end
    return seat(v, i)
  end
  fake.enter(other)
  w.step(20, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "a parked car: the key")
  eq(w.count("this car was taken from its driver"), 0, "nobody was at its wheel")
end)

test("a driver who left the wheel long before the player took it doesn't count: the key as ever", function()
  -- (a ride beside the driver; he gets out, and a quarter of a minute later the player takes the wheel)
  local w = sim()
  w.st.other = H.person()
  fake.enter(w.car)
  w.step(20, 0)
  w.st.other, w.st.driver = nil, false  -- nobody at the wheel, the player still in the car
  w.step(900, 0)
  eq(engine(false), 0, "nothing asked of the engine meanwhile")
  w.st.driver = true
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "the key")
  eq(w.count("this car was taken from its driver"), 0, "not called taken")
  -- within ten seconds it is the same taking
  w = sim()
  w.st.other = H.person()
  fake.enter(w.car)
  w.step(20, 0)
  w.st.other, w.st.driver = nil, false
  w.step(300, 0)
  w.st.driver = true
  w.step(10, 0)
  ok(not shows(w, "ENGINE OFF"), "five seconds from the driver's last frame at the wheel: still a car taken")
end)

test("a car taken from its driver on the game's own gearbox, and with ignition off: nothing is asked of the engine",
function()
  for _, c in ipairs({{native_gears = true}, {ignition = false}}) do
    local base = {ignition = true}
    for k, v in pairs(c) do base[k] = v end
    local w = sim({config = H.with(base), pluginJson = c.native_gears and
      '{"version":2,"build":"1.6.0","hooked":true,"native":true}' or nil})
    w.st.other = H.person()
    fake.enter(w.car)
    w.step(20, 0)
    w.st.other = nil
    w.step(30, 0)
    eq(engine(false), 0, "never asked off")
    ok(not shows(w, "ENGINE OFF"), "no ENGINE OFF")
    eq(w.count("stopped after an error"), 0, "no error")
  end
end)

-- In his game the car is the player's to use only once he sits in it (Dec 24, install 35: he took five cars and the log
-- has none with a driver seen in it; his word: "after taking a car from its drivers ... the engine doesn't seem to"
-- run on). So this is the taking as his game plays it: he walks up, opens the door, pulls the driver out, climbs in,
-- all of it on foot for the mod, and sits. SAYS: which of the game's answers there are ("early": the car he goes for
-- from his first step, "door": only at its door, "pull": that he is pulling somebody out, "last": who sat there last).
local DRIVER = H.person()
local function take(w, says, how)
  how = how or {}
  local st, is = w.st, {}
  for _, s in ipairs(says) do is[s] = true end
  st.driver, st.other = true, not how.empty and DRIVER or nil
  if is.last and how.last ~= nil then
    st.last = how.last or nil
  elseif is.last then
    st.last = how.empty and DRIVER or nil
  end
  st.entering = is.early and "early" or nil
  w.step(60, 0)  -- walking up
  st.entering = is.early and is.door or is.door and "door" or is.early and "early" or nil
  st.jacking = is.pull and not how.empty
  w.step(20, 0)  -- at the door
  st.other = nil
  if is.last and not how.empty then st.last = DRIVER end
  w.step(50, 0)  -- the driver out of the seat, pulled clear
  st.jacking = false
  w.step(how.wait or 40, 0)  -- climbing in
  st.entering = nil
  fake.enter(w.car)
  w.step(10, 0)
end
local function runs(w, what)
  ok(not shows(w, "ENGINE OFF"), what .. ": the engine runs on, no ENGINE OFF")
  ok(not w.label("L"), what .. ": and no key's dial")
  eq(engine(false), 0, what .. ": the engine was never asked off")
  eq(w.count("stopped after an error"), 0, what .. ": no error")
  eq(w.count("DOES_ENTITY_EXIST failed"), 0, what .. ": the driver is one the game knows")
end

test("a car taken from its driver the way his game plays it: its engine runs on, whichever way the game tells",
function()
  for _, c in ipairs({
    {{"early", "door", "pull", "last"}, "pulled out"},
    {{"early"}, "at the wheel"}, {{"door"}, "at the wheel"}, {{"pull"}, "pulled out"},
    {{"last"}, "last at the wheel"}, {{"door", "pull"}, "pulled out"}, {{"pull", "last"}, "pulled out"}}) do
    fake.reset()
    local what = table.concat(c[1], ", ")
    local w = sim()
    take(w, c[1])
    runs(w, what)
    ok(w.logged("this car was taken from its driver (" .. c[2] .. "): its engine stays on, with no key to turn"),
      what .. ": the log says how it was known")
    w.step(120, 1)
    ok(w.st.speed > 5, what .. ": it drives off: " .. w.kmh())
  end
end)

test("the driver ran off before he got there: his engine still runs, and there is no key", function()
  for _, says in ipairs({{"early", "last"}, {"door", "last"}, {"last"}}) do
    fake.reset()
    local w = sim()
    take(w, says, {empty = true})
    runs(w, table.concat(says, ", "))
    ok(w.logged("this car was taken from its driver (" .. (#says == 2 and "gone from" or "last at") .. " the wheel)"),
      "the log")
  end
end)

test("a parked car has its key: nobody at the wheel, nobody pulled out, and nobody last, or himself, or one long gone",
function()
  for _, last in ipairs({"nobody", "himself", "gone"}) do
    fake.reset()
    local w = sim()
    take(w, {"early", "door", "last"}, {empty = true,
      last = last == "himself" and fake.player or last == "gone" and H.person(true) or false})
    ok(shows(w, "ENGINE OFF"), last .. " last at the wheel: the key")
    ok(engine(false) > 0, last .. ": the engine is off until it is turned")
    eq(w.count("this car was taken from its driver"), 0, last .. ": not called taken")
  end
end)

test("a game that tells none of it: the key, as before, and no error", function()
  local w = sim()
  take(w, {})
  ok(shows(w, "ENGINE OFF"), "the key")
  eq(w.count("stopped after an error"), 0, "no error")
  for _, name in ipairs({"PED::GET_VEHICLE_PED_IS_ENTERING", "PED::IS_PED_JACKING",
                         "VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT"}) do
    fake.reset()
    w = sim()
    fake.natives[name] = function() error("no such native") end
    take(w, {"early", "door", "pull"})
    eq(w.count("stopped after an error"), 0, name .. " failing: no error")
    runs(w, name .. " failing")
  end
end)

test("the driver of a car he only walked up to is not the one's he takes", function()
  local w = sim()
  local other = fake.vehicle(0xB1, {x = 6, y = 0, z = 0}, 0)
  local seat = fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"]
  fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, i)
    if v == other then return i == -1 and DRIVER or nil end
    return seat(v, i)
  end
  w.st.entering, w.st.enteringCar = "door", other
  w.step(60, 0)
  w.st.enteringCar = nil
  take(w, {"early", "door"}, {empty = true})
  ok(shows(w, "ENGINE OFF"), "a parked car: the key")
  eq(w.count("this car was taken from its driver"), 0, "nobody was at its wheel")
end)

test("the game takes the player himself for the last one at the wheel as he sits: the driver was seen on the way in",
function()
  -- (and straight from one car to another: the second one is asked after too)
  local w = sim()
  w.st.entering, w.st.enteringCar = "door", fake.vehicle(0xB1, {x = 6, y = 0, z = 0}, 0)
  w.step(60, 0)
  w.st.enteringCar, w.st.last, w.st.driver = nil, DRIVER, true  -- to the other car: its driver has just run off
  w.step(60, 0)
  w.st.entering, w.st.last = nil, fake.player
  fake.enter(w.car)
  w.step(10, 0)
  runs(w, "the second car")
  ok(w.logged("taken from its driver (gone from the wheel)"), "known on the way in")
end)

test("a driver pulled out of one car, and another, parked, got into: the key", function()
  local w = sim()
  local other = fake.vehicle(0xB1, {x = 6, y = 0, z = 0}, 0)
  w.st.entering, w.st.enteringCar, w.st.jacking = true, other, true
  w.step(60, 0)
  w.st.entering, w.st.enteringCar, w.st.jacking, w.st.driver = nil, nil, false, true
  w.step(60, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "nobody was at this one's wheel")
end)

test("a game that calls the car his from the door on, with the driver nowhere to be seen: pulling him out is enough",
function()
  local w = sim()
  w.st.driver = false  -- (nobody at the wheel, says the game)
  fake.enter(w.car)
  w.st.jacking = true
  w.step(40, 0)
  w.st.jacking, w.st.driver = false, true
  w.step(10, 0)
  runs(w, "his now")
  ok(w.logged("taken from its driver (pulled out)"), "the log")
end)

test("a driver pulled out, and the car got into only long after: the key", function()
  local w = sim()
  take(w, {"pull"}, {wait = 700})
  ok(shows(w, "ENGINE OFF"), "eleven seconds later: a car that stood there")
end)

test("what is asked of the game for it: ten questions a second on foot, none at the wheel, none with no ignition",
function()
  local NAMES = {"PED::GET_VEHICLE_PED_IS_ENTERING", "PED::IS_PED_JACKING", "VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT"}
  local function asked(seat)
    local n = seat and #fake.called("VEHICLE::GET_PED_IN_VEHICLE_SEAT") or 0
    for _, name in ipairs(NAMES) do n = n + #fake.called(name) end
    return n
  end
  local w = sim()
  local function rate(what)
    local n, t = asked(true), fake.now
    w.step(625, 0)
    local r = (asked(true) - n) / ((fake.now - t) / 1000)
    ok(r > 8 and r <= 10.1, what .. ": " .. r .. " a second")
  end
  rate("on foot")
  w.st.entering = "door"
  w.step(60, 0)
  w.st.entering = nil
  w.step(40, 0)
  rate("a car walked up to and given up")
  local n
  take(w, {"early", "door", "pull", "last"})
  n = asked()
  w.step(600, 1)
  eq(asked(), n, "at the wheel: none")
  fake.reset()
  w = sim({config = H.with({ignition = false})})
  n = asked()
  w.step(300, 0)
  take(w, {"early", "door", "pull", "last"})
  eq(asked(), n, "with the ignition off: none, on foot or getting in")
end)

-- ---- a dead engine (the review of Dec 24: "The key can start a wreck") ---------------------------------------------
-- What the game tells of an engine is believed once it has read as it must on a car that plainly runs: driven here
-- first, at speed on the throttle (HAND.keyProve). Then the player stands beside it.
local function proved(opts, reads)
  local w = sim(opts)
  for k, v in pairs(reads or {}) do w.st[k] = v end
  w.st.speed = 15
  fake.enter(w.car)
  w.step(30, 1)
  for _ = 1, 400 do  -- braked to a stop (the brake held on would back the car up)
    if w.st.speed < 0.3 then break end
    w.step(1, 0, 1)
  end
  w.st.speed = 0
  w.step(5, 0)
  ok(math.abs(w.st.speed) < 0.1, "(stopped)")
  fake.enter(nil)
  w.step(5, 0)
  return w
end
local DEAD = {
  {"its engine is destroyed", function(st) st.broken, st.health = true, -4000 end},
  {"its engine is destroyed", function(st) st.broken, st.health = true, 0 end},
  {"it is a wreck", function(st) st.broken, st.wreck = true, true end},
  {"it is under water", function(st) st.broken, st.wet = true, 0.8 end}}

test("what the game tells of an engine is read once, on a car that runs, and the log has it", function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  eq(w.count("a car that runs reads"), 0, "not while it stands with its engine off")
  turnKey(w, math.pi * 1.02, 30)
  w.step(200, 1)
  ok(w.st.speed > 8, "(driven: " .. w.kmh() .. ")")
  ok(w.logged("a car that runs reads engine health 1000, wreck false, under water 0.00: a dead engine is told " ..
    "by its health, a wreck, water, and isn't the key's to start"), "the log")
  w.step(400, 1)
  eq(w.count("a car that runs reads"), 1, "once a run")
  local n = #fake.called("VEHICLE::GET_VEHICLE_ENGINE_HEALTH")
  w.step(400, 1)
  eq(#fake.called("VEHICLE::GET_VEHICLE_ENGINE_HEALTH"), n, "and nothing is read while driving after that")
end)

test("a dead car got into has no key to turn, and the game is never asked to put its engine on", function()
  for _, c in ipairs(DEAD) do
    local w = proved()
    c[2](w.st)
    fake.enter(w.car)
    w.step(10, 0)
    ok(not shows(w, "ENGINE OFF") and not w.label("L"), c[1] .. ": no ENGINE OFF and no dial: nothing to start")
    ok(w.logged("got into a standing car: " .. c[1] .. ": no key to turn, its engine is the game's"),
      c[1] .. ": the log says why")
    eq(engine(false), 0, c[1] .. ": nor is it asked off: it is the game's")
    turnKey(w, math.pi * 1.02, 30)
    w.step(200, 1)
    eq(w.st.deadStarts, 0, c[1] .. ": never asked on")
    ok(w.st.speed < 0.5, c[1] .. ": the wreck stands: " .. w.kmh())
    eq(w.count("stopped after an error"), 0, c[1] .. ": no error")
  end
end)

test("a dead car that is the first one of the run doesn't teach the mod that its reading is a running car's", function()
  local w = sim()
  w.st.health, w.st.broken = 0, true  -- (before any car has been driven)
  fake.enter(w.car)
  w.step(60, 1)
  fake.enter(nil)
  w.step(5, 0)
  w.st.health, w.st.broken = 1000, false
  fake.enter(w.car)
  w.step(10, 0)
  if not w.st.engine then turnKey(w, math.pi * 1.02, 30) w.step(150, 0) end
  w.step(240, 1)
  ok(w.st.speed > 8, "a sound one is driven: " .. w.kmh())
  w.st.speed = 0
  w.st.health, w.st.broken = 0, true
  fake.enter(nil)
  w.step(5, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(w.logged("its engine is destroyed: no key to turn"), "a dead one after it is known for one")
end)

test("an engine that died while it was off: the key's turn starts nothing and gives the engine back to the game",
function()
  for _, c in ipairs(DEAD) do
    local w = proved()
    fake.enter(w.car)
    w.step(10, 0)
    ok(shows(w, "ENGINE OFF"), c[1] .. ": got into whole: the key")
    c[2](w.st)
    turnKey(w, math.pi * 1.02, 30)
    w.step(3, 1)
    eq(w.st.deadStarts, 0, c[1] .. ": the turn asks nothing on")
    ok(w.logged("the key turned: " .. c[1] .. ": nothing is started, and the engine is the game's from here"),
      c[1] .. ": the log says why")
    local a = lastEngine()
    ok(a[2] == false and a[3] == true and a[4] == false, c[1] .. ": left off, and the game free to start it")
    ok(not shows(w, "ENGINE OFF") and not w.label("L"), c[1] .. ": the panel and the dial let go of it")
    local offs = engine(false)
    w.step(200, 1)
    eq(w.st.deadStarts, 0, c[1] .. ": nor in the seconds after the turn")
    eq(engine(false), offs, c[1] .. ": and it isn't held off either")
    eq(w.count("stopped after an error"), 0, c[1] .. ": no error")
  end
end)

test("an engine that dies on the starter isn't put on when the starter's time is up", function()
  local w = proved({starterNever = true})  -- (a game whose own start doesn't bring the engine on by itself)
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  w.step(2, 1)
  eq(w.st.starters, 1, "the starter turns")
  w.st.broken, w.st.health = true, -200
  w.step(200, 1)
  eq(w.st.deadStarts, 0, "never put on at once after the starter's second and a half")
  local a = lastEngine()
  ok(a[2] == false and a[4] == false, "left off, the game free to start it")
  -- a whole one is, as before (the test above this section: on at once a second and a half after the turn)
  w = proved({starterNever = true})
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  w.step(200, 1)
  ok(w.st.engine and w.st.speed > 2, "a whole engine is put on, and drives: " .. w.kmh())
end)

test("a whole car is never taken for a dead one: the key, the stall and the hand's switch as ever after the reading",
function()
  local w = proved()
  w.st.health, w.st.wet = 180, 0.3  -- a battered engine, a car in a ford: neither is dead
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "the key")
  turnKey(w, math.pi * 1.02, 30)
  w.step(120, 1)
  ok(w.st.engine and w.st.speed > 2, "it starts and drives: " .. w.kmh())
  eq(w.count("no key to turn"), 0, "never called dead")
  eq(w.count("nothing is started"), 0, "at no turn")
end)

test("a reading that is wrong on a running car is left out for the run: the key isn't lost to it", function()
  -- a game whose call for the engine's health tells nothing (0), one that calls every car a wreck, one that says
  -- every car is under water: each read on a car that plainly runs
  for _, c in ipairs({
    {{health = 0}, "engine health 0, wreck false, under water 0.00: a dead engine is told by a wreck, water"},
    {{wreck = true}, "engine health 1000, wreck true, under water 0.00: a dead engine is told by its health, water"},
    {{wet = 1}, "engine health 1000, wreck false, under water 1.00: a dead engine is told by its health, a wreck"}}) do
    local w = proved(nil, c[1])
    ok(w.logged("a car that runs reads " .. c[2] .. ", and isn't the key's to start"), c[2])
    fake.enter(w.car)
    w.step(10, 0)
    ok(shows(w, "ENGINE OFF"), "the key is there as ever")
    turnKey(w, math.pi * 1.02, 30)
    w.step(120, 1)
    ok(w.st.engine and w.st.speed > 2, "and starts the car: " .. w.kmh())
  end
  -- all three wrong: nothing to go by
  local w = proved(nil, {health = 0, wreck = true, wet = 1})
  ok(w.logged("nothing tells a dead engine here: the key starts any car"), "none to go by: the log says so")
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "the key as ever")
end)

test("before a running car has been read nothing is believed: the key is as it was", function()
  local w = sim()
  w.st.health = -4000  -- (what would read as destroyed)
  fake.enter(w.car)
  w.step(10, 0)
  ok(shows(w, "ENGINE OFF"), "the first car of a run: the key")
  eq(#fake.called("VEHICLE::GET_VEHICLE_ENGINE_HEALTH"), 0, "and nothing was asked of the game for it")
  turnKey(w, math.pi * 1.02, 30)
  w.step(120, 1)
  ok(w.st.engine and w.st.speed > 2, "it starts: " .. w.kmh())
end)

-- ---- launch control and the starter (the review of Dec 24) ---------------------------------------------------------
-- From the key's turn the mod's own engine counts as running, while the game's is on its starter for a second and
-- a half more. Launch control armed and let go in that time spent its power on an engine that wasn't running.
test("launch control waits for the starter: both pedals held from the key's turn arm nothing until its time is up",
function()
  local w = sim()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  for i = 1, 85 do  -- 1.36 s
    w.step(1, 1, 1)
    if w.label("LAUNCH") then error("frame " .. i .. ": LAUNCH while the starter turns") end
  end
  ok(w.st.power <= 1.0001, "no launch power meanwhile: " .. w.st.power)
  w.step(45, 1, 1)
  ok(w.label("LAUNCH"), "armed once the starter's time is up and the pedals have been held their 0.4 s")
  w.step(2, 1)
  ok(w.st.power > 1.5, "the brake let go: the launch's power: " .. w.st.power)
  -- Starter sound off, the engine is on at the turn: launch control at once, as before
  w = simQuiet()
  fake.enter(w.car)
  w.step(10, 0)
  turnKey(w, math.pi * 1.02, 30)
  w.step(45, 1, 1)
  ok(w.label("LAUNCH"), "Starter sound off: armed 0.4 s after the turn")
end)
