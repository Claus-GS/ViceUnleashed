-- The game's own gearbox (native_gears): the plugin says what it found, the mod holds the gear asked for through it,
-- and the mod's own gears come back when the plugin can't.
local H = dofile("tests/support/carsim.lua")

local function lastState()
  for i = #fake.emitted, 1, -1 do
    local e = fake.emitted[i]
    if e.name == "viceunleashed:state" then
      return tonumber(e.json:match('"gear":(%d+)')) or -1, tonumber(e.json:match('"native":(%d+)')) or -1,
        tonumber(e.json:match('"cap":([%d%.e%-]+)')) or -1
    end
  end
end

-- the player gets in; the mod waits a moment for the plugin's word about the new car
local function getIn(w)
  fake.enter(w.car)
  w.step(12, 0)
end

-- the plugin, as it answers: COUNT forward gears, the game in GEAR, revs RPM
local function answer(w, frames, json)
  for _ = 1, frames do fake.event("viceunleashed:gearbox", json) w.step(1, 0.5) end
end

test("the game's own gearbox: its gear count, the gear held through the plugin, no speed cap", function()
  local w = H.sim({config = H.with({native_gears = true})})
  getIn(w)
  local four = '{"ok":true,"count":4,"gear":1,"rpm":0.5}'
  answer(w, 10, four)
  local gear, native, cap = lastState()
  eq(native, 1, "asks the plugin for the game's gearbox")
  eq(gear, 1, "holds first")
  eq(cap, 0, "no speed cap of the mod's")
  ok(w.label("/4"), "the panel shows the car's own 4 gears")
  for _ = 1, 5 do w.press("b") answer(w, 3, four) end
  gear = lastState()
  eq(gear, 4, "shifted up to the car's top gear, and no further")
  w.press("x") answer(w, 3, four)
  eq((lastState()), 3, "down to third")
  answer(w, 40, '{"ok":true,"count":4,"gear":3,"rpm":0.99}')
  ok(w.label("LIMITER"), "the game's revs at the redline show as the limiter")
end)

test("when the plugin can't, the mod's own gears carry on", function()
  local w = H.sim({config = H.with({native_gears = true})})
  getIn(w)
  answer(w, 10, '{"ok":false,"why":"this car has no gears (electric)"}')
  local gear, native = lastState()
  eq(native, 1, "still asking")
  eq(gear, 0, "no gear held")
  ok(w.label("/6"), "the mod's own six gears")
  w.step(60 * 3, 1)
  ok(w.st.cap > 0, "and its own limiter")
end)

test("native_gears off (the default): nothing asked of the plugin", function()
  local w = H.sim()
  getIn(w)
  w.step(20, 1)
  local gear, native = lastState()
  eq(native, 0, "not asked")
  eq(gear, 0, "no gear held")
end)

test("coming to the game's gearbox mid-drive: the gear the game is in, not the mod's", function()
  local w = H.sim({config = H.with({native_gears = true})})
  getIn(w)
  w.st.speed = 30
  w.step(20, 0.5)  -- the mod's own gears meanwhile: the gear for the speed
  answer(w, 5, '{"ok":true,"count":7,"gear":5,"rpm":0.4}')
  eq((lastState()), 5, "fifth, as the game has it")
  ok(w.label("/7"), "of the car's own seven")
  -- the plugin goes quiet (the hook lost): the mod's own gears again, in the gear for the speed
  w.step(60, 0.5)
  local gear = lastState()
  eq(gear, 0, "no gear held any more")
  ok(w.label("/6") and tonumber(w.gear()) >= 2, "the mod's own six, in a gear that fits: " .. tostring(w.gear()))
end)

test("braking to a stop in a high gear drops to first (once), so the car stops and can back up", function()
  local w = H.sim({config = H.with({native_gears = true})})
  getIn(w)
  local six = '{"ok":true,"count":6,"gear":1,"rpm":0.3}'
  answer(w, 5, six)
  w.press("b") w.press("b")
  for _ = 1, 120 do fake.event("viceunleashed:gearbox", six) w.step(1, 1) end
  eq((lastState()), 3, "third, moving: " .. w.kmh())
  for _ = 1, 200 do
    fake.event("viceunleashed:gearbox", six)
    w.step(1, 0, 1)
    if w.st.speed < 0.3 then break end
  end
  for _ = 1, 3 do fake.event("viceunleashed:gearbox", six) w.step(1, 0, 1) end
  eq((lastState()), 1, "first as it comes to a stop on the brake")
  -- standing: shifting up isn't fought
  w.st.speed = 0
  for _ = 1, 5 do fake.event("viceunleashed:gearbox", six) w.step(1, 0, 0) end
  w.press("b")
  for _ = 1, 30 do fake.event("viceunleashed:gearbox", six) w.step(1, 0, 1) w.st.speed = 0 end
  eq((lastState()), 2, "second picked while standing on the brake stays")
  -- backing up shows R, and doesn't count as a stop to drop a gear at
  w.press("x")
  for _ = 1, 90 do fake.event("viceunleashed:gearbox", '{"ok":true,"count":6,"gear":0,"rpm":0.3}') w.step(1, 0, 1) end
  ok(w.st.speed < -1, "backing up: " .. w.kmh())
  eq(w.gear(), "R", "the panel shows R")
end)

test("the key works on the game's gearbox too", function()
  local w = H.sim({config = H.with({native_gears = true, ignition = true})})
  fake.pad_state = {lx = 0, ly = 0}
  w.step(2, 0)
  getIn(w)
  local six = '{"ok":true,"count":6,"gear":1,"rpm":0.1}'
  for _ = 1, 20 do fake.event("viceunleashed:gearbox", six) w.step(1, 0) end
  ok(w.label("ENGINE OFF") and not w.st.engine, "off as he gets in")
  for i = 0, 30 do
    local a = -math.pi / 2 + math.pi * 1.1 * i / 30
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    fake.event("viceunleashed:gearbox", six) w.step(1, 0)
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  for _ = 1, 50 do fake.event("viceunleashed:gearbox", six) w.step(1, 0) end
  ok(not w.label("ENGINE OFF") and w.st.engine, "half a turn starts it")
end)

test("native_gears on with a plugin that can't work the game's gearbox: said once, the mod's own gears", function()
  local w = H.sim({config = H.with({native_gears = true})})
  getIn(w)
  w.step(30, 1)
  eq(w.count("can't work the game's own gearbox"), 1, "said once")
  ok(w.label("/6"), "the mod's own six gears")
end)

test("a plugin that can work the game's gearbox: nothing said", function()
  local w = H.sim({config = H.with({native_gears = true}),
    pluginJson = '{"version":2,"build":"1.5.0","hooked":true,"native":true}'})
  getIn(w)
  w.step(30, 1)
  eq(w.count("can't work the game's own gearbox"), 0, "nothing said")
end)

test("a new car: the last car's gear isn't taken for it", function()
  local w = H.sim({config = H.with({native_gears = true})})
  getIn(w)
  w.st.speed = 30
  answer(w, 5, '{"ok":true,"count":7,"gear":5,"rpm":0.4}')
  eq((lastState()), 5, "fifth in the first car")
  fake.enter(nil)
  w.st.speed = 0
  w.step(3, 0)
  fake.enter(w.car)
  fake.event("viceunleashed:gearbox", '{"ok":true,"count":7,"gear":5,"rpm":0.4}')  -- still on its way: the last car's
  w.step(2, 0)
  eq((lastState()), 0, "not held on the last car's word")
  w.step(12, 0)
  for _ = 1, 5 do fake.event("viceunleashed:gearbox", '{"ok":true,"count":6,"gear":1,"rpm":0.1}') w.step(1, 0) end
  eq((lastState()), 1, "first, as the game has this one")
  ok(w.label("/6"), "this car's own six gears")
end)

test("the menu with a car of more gears than the mod's own: it says so, and nothing breaks", function()
  local w = H.sim({config = H.with({native_gears = true})})
  getIn(w)
  local nine = '{"ok":true,"count":9,"gear":1,"rpm":0.3}'
  answer(w, 5, nine)
  for _ = 1, 8 do w.press("b") answer(w, 2, nine) end
  eq((lastState()), 9, "ninth")
  w.each = function() fake.event("viceunleashed:gearbox", nine) end
  fake.press("F12")
  answer(w, 5, nine)
  ok(w.go("Cars >", "Gear settings >"), "the gears' page")
  answer(w, 5, nine)
  ok(w.has("The game's own 9 gears"), "the menu's line says whose gears they are")
  ok(not w.logged("stopped after an error"), "no error")
  fake.press("F12")
  answer(w, 5, nine)
  eq(w.gear(), "9", "still driving in ninth")
end)

test("the driving add-ons work on the game's gearbox too: brake strength", function()
  local function stop(strength)
    fake.reset()
    local w = H.sim({config = H.with({native_gears = true, brake_strength = strength})})
    getIn(w)
    local six = '{"ok":true,"count":6,"gear":3,"rpm":0.5}'
    for _ = 1, 240 do fake.event("viceunleashed:gearbox", six) w.step(1, 1) end
    local from, pushes = w.st.speed, w.st.pushes
    for _ = 1, 40 do fake.event("viceunleashed:gearbox", six) w.step(1, 0, 1) end
    ok(not w.logged("until the mod is loaded again"), "the pushes aren't taken for going wrong")
    return from - w.st.speed, w.st.pushes - pushes
  end
  local plain, pushes0 = stop(1.0)
  local strong, pushes = stop(2.0)
  eq(pushes0, 0, "at 1.0 the brake is the game's alone")
  ok(pushes > 10 and strong > plain + 2, string.format("at 2.0 it slows harder: %.1f against %.1f m/s lost", strong,
    plain))
end)

test("getting out lets the held gear go at once, with no button hidden and no cap to take off either", function()
  local w = H.sim({config = H.with({native_gears = true, block_buttons = false})})
  getIn(w)
  local six = '{"ok":true,"count":6,"gear":1,"rpm":0.5}'
  answer(w, 10, six)
  w.press("b") answer(w, 3, six)
  eq((lastState()), 2, "second held")
  fake.enter(nil)
  w.step(1, 0)
  eq((lastState()), 0, "no gear held the moment the player is out")
end)

-- ---- each car's own gear count, on the mod's own gears (car_gears) ------------------------------------------------

-- every "native" the mod sent the plugin since the emitted list was last emptied, in order
local function natives()
  local t = {}
  for _, e in ipairs(fake.emitted) do
    if e.name == "viceunleashed:state" then t[#t + 1] = tonumber(e.json:match('"native":(%d+)')) end
  end
  return t
end

test("car_gears: the car is asked about as the player sits down, and the mod's gears are spread over its own count",
  function()
    local w = H.sim({config = H.with({car_gears = true})})
    getIn(w)
    local gear, native = lastState()
    eq(native, 1, "the plugin is asked to look at the car's gearbox")
    eq(gear, 0, "and to hold no gear: the game's gearbox is only read")
    ok(w.label("/6"), "the menu's six gears meanwhile")
    answer(w, 2, '{"ok":true,"count":4,"gear":1,"rpm":0.2}')
    ok(w.label("/4"), "the car's own four gears")
    w.step(30, 0.5)
    gear, native = lastState()
    eq(native, 0, "asked once: the plugin is left alone again")
    eq(gear, 0, "no gear held")
    w.step(60 * 4, 1)
    ok(w.st.cap > 0, "the mod's own limiter works the gears: " .. tostring(w.st.cap))
    for _ = 1, 6 do w.press("b") w.step(40, 1) end
    ok(w.label("4") and w.label("/4"), "the top gear is the car's fourth")
  end)

test("car_gears: a model's count is asked for once a run", function()
  local w = H.sim({config = H.with({car_gears = true})})
  getIn(w)
  answer(w, 2, '{"ok":true,"count":7,"gear":1,"rpm":0.2}')
  ok(w.label("/7"), "seven gears")
  fake.enter(nil)
  w.step(30, 0)
  fake.emitted = {}
  getIn(w)
  ok(w.label("/7"), "seven at once, the second time in")
  for _, n in ipairs(natives()) do eq(n, 0, "and nothing asked of the plugin") end
end)

test("car_gears: a car with no gearbox to read keeps the menu's gears, and is not asked about again", function()
  local w = H.sim({config = H.with({car_gears = true})})
  getIn(w)
  answer(w, 2, '{"ok":false,"why":"this car has no gears (electric)"}')
  ok(w.label("/6"), "the menu's six gears")
  w.step(30, 0.5)
  local _, native = lastState()
  eq(native, 0, "the asking is over")
  ok(w.logged("own gear count can't be read"), "the log says why")
end)

test("car_gears: no answer (an older plugin): the menu's gears, the asking ends by itself", function()
  local w = H.sim({config = H.with({car_gears = true})})
  getIn(w)
  w.step(60 * 4, 0.5)
  local _, native = lastState()
  eq(native, 0, "given up after a moment")
  ok(w.label("/6"), "the menu's six gears")
end)

test("car_gears off (the default): the car is never asked about, the gears are the menu's", function()
  local w = H.sim()
  getIn(w)
  w.step(30, 0.5)
  for _, n in ipairs(natives()) do eq(n, 0, "nothing asked") end
  -- a word from the plugin all the same (another mod's doing, a late one): the gears stay
  answer(w, 2, '{"ok":true,"count":4,"gear":1,"rpm":0.2}')
  ok(w.label("/6"), "six gears still")
end)

test("car_gears: a car got into with the gears left to the game is asked about once they are the mod's", function()
  local w = H.sim({config = H.with({car_gears = true, manual_cars = false})})
  getIn(w)
  w.step(60 * 5, 0.5)  -- five seconds on the game's automatic: nothing is sent meanwhile, the asking waits
  fake.press("F12")
  w.step(2, 0.5)
  ok(w.click("Manual gears"), "manual switched on in the menu")
  fake.press("F12")
  w.step(3, 0.5)
  local _, native = lastState()
  eq(native, 1, "asked now")
  answer(w, 2, '{"ok":true,"count":8,"gear":1,"rpm":0.2}')
  ok(w.label("/8"), "the car's own eight gears")
end)
