-- The two halves on one base: a car has the key and nothing of a bike's, a bike has the kick and nothing of a car's,
-- and neither half can stop, start, push or hide anything that is the other's.
local C = dofile("tests/support/carsim.lua")
local CARS = C.with({ignition = true, kickstart = true})  -- (as the mod comes)
local B = dofile("tests/support/bikesim.lua")

local function both(changes) return B.with(changes, B.BOTH) end
local function state() return fake.mod_vh.exports.state() end
local function text(s)
  for _, d in ipairs(fake.draws) do
    if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return true end
  end
  return false
end
local function logged(s)
  for _, l in ipairs(fake.logs) do if tostring(l):find(s, 1, true) then return true end end
  return false
end
-- gets on or in after standing beside it, the controller in his hands
local function getIn(w, vehicle)
  fake.enter(nil)
  w.step(3)
  w.press("y", 3)
  fake.enter(vehicle)
  w.step(6)
end
-- the left stick round the rim, half a circle over the top: the key
local function turnKey(w)
  for i = 0, 40 do
    local a = math.pi * (1 - 1.1 * i / 40)
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.step(1, 0)
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(40, 0)
end
-- the left stick to its top and then its bottom in one stroke: the kick
local function kick(w)
  for _ = 1, 3 do  -- (a bike takes one to three)
    w.step(5, 0.6)
    for _, y in ipairs({0.5, 1, 1, 0, -1, -1, 0}) do
      fake.pad_state.lx, fake.pad_state.ly = 0, y
      w.step(1, 0.6)
    end
    local k = state().bike.kick
    if not k or k.started then break end
  end
  fake.pad_state.ly = 0
  w.step(5, 0)
end

local BIKES = {"akuma", "sanchez", "alvinov1", "nightblade2", "pulsebike", "ragno", "sfb1000", "sovereign107", "nimbe", "aphid"}
local QUADS = {"verus", "blazer", "blazer2", "blazer3", "blazer5"}

test("a side-by-side is a car, whatever the game says of it: the key, never the kick", function()
  local w = B.sim({name = "blast", gameSaysBike = true, config = B.BOTH})
  getIn(w, w.bike)
  local s = state()
  eq(s.kind, "car") ok(not s.bike.kick, "no kick")
end)

test("every bike and quad, those Vice Shift took for cars too: a kick, never the key", function()
  for i, list in ipairs({BIKES, QUADS}) do
    for _, name in ipairs(list) do
      fake.reset()
      -- (the game's own word is no help: it said "no bike" of a Sanchez)
      local w = B.sim({name = name, gameSaysBike = false, config = B.BOTH})
      getIn(w, w.bike)
      local s = state()
      eq(s.kind, i == 1 and "motorbike" or "quad", name)
      ok(not w.st.engine and s.bike.kick, name .. ": the engine waits for its kick")
      eq(s.keyOff, false, name .. ": no key holds it")
      ok(not text("L"), name .. ": and no key's dial")
      turnKey(w)
      ok(not w.st.engine, name .. ": half a circle doesn't start it")
      kick(w)
      ok(w.st.engine, name .. ": the kick does")
      w.step(120, 1)
      ok(w.speed() > 5, name .. ": it drives")
    end
  end
end)

test("a car: the key, never the kick, the hop or a wheelie", function()
  for _, name in ipairs({"banshee", "newcar2027"}) do
    fake.reset()
    local w = C.sim({name = name, config = CARS})
    local up = 0
    local push = fake.natives["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"]
    fake.natives["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] = function(e, k, v, ...)
      if v.z ~= 0 then up = up + 1 end
      return push(e, k, v, ...)
    end
    getIn(w, w.car)
    local s = state()
    eq(s.kind, "car", name)
    ok(not w.st.engine and s.keyOff, name .. ": the engine is off for the key")
    ok(text("L") and not text("KICK"), name .. ": the key's dial, not the kick's")
    eq(s.bike.kick, nil, name .. ": no kick")
    kick(w)
    ok(not w.st.engine, name .. ": a kick's stroke doesn't start it")
    turnKey(w)
    w.step(100, 0)  -- (the starter turns first)
    ok(w.st.engine and not state().keyOff, name .. ": the half circle does")
    w.step(200, 1)
    ok(w.st.speed > 5, name .. ": it drives")
    -- the stick flicked from its bottom to its top: a bike's hop
    for _, y in ipairs({-1, -1, 0, 1, 1, 0}) do fake.pad_state.ly = y w.step(1, 0.5) end
    w.step(30, 0.5)
    fake.pad_state.ly = -1
    w.step(60, 1)
    eq(up, 0, name .. ": nothing lifts it")
    s = state().bike
    ok(not s.kind and not s.wheelie and not s.shown, name .. ": the bikes' half has nothing to do with it")
  end
end)

test("a vehicle that could be either: its engine is left to the game, until its wheels or its lean say", function()
  local w = C.sim({name = "mystery", config = CARS})
  fake.natives["VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS"] = function() return 0 end
  fake.natives["VEHICLE::GET_VEHICLE_MODEL_NUMBER_OF_SEATS"] = function() return 2 end
  fake.natives["ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME"] = function() return -1 end
  getIn(w, w.car)
  w.step(60, 0)
  ok(w.st.engine, "the engine runs")
  ok(state().sure == false and state().bike.kick == nil and not state().keyOff, "neither the key nor the kick")
  ok(logged("mystery has no doors, two seats at most"), "the log says what to do")
  w.step(120, 1)
  eq(w.gear() ~= nil, true, "it has the gears all the same")
  -- a buggy: a front left and a front right wheel, and no handlebars
  fake.reset()
  w = C.sim({name = "mystery", config = CARS})
  fake.natives["VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS"] = function() return 0 end
  fake.natives["VEHICLE::GET_VEHICLE_MODEL_NUMBER_OF_SEATS"] = function() return 2 end
  fake.natives["ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME"] = function(_, b)
    return (b == C.joaat("wheel_lf") or b == C.joaat("wheel_rf")) and 4 or -1
  end
  getIn(w, w.car)
  ok(state().sure and state().keyOff, "four wheels: a car, with its key")
  -- and named in config.lua
  fake.reset()
  w = B.sim({name = "mystery", gameSaysBike = false, config = B.BOTH:gsub('%-%- "newbike",', '"mystery",')})
  getIn(w, w.bike)
  ok(state().kind == "motorbike" and state().bike.kick, "bike_models: a motorbike, with its kick")
end)

test("boats, aircraft and bicycles: no key, no kick, no gears", function()
  for _, name in ipairs({"dinghy", "maverick", "bmx", "wheelchair"}) do
    fake.reset()
    local w = C.sim({name = name, config = CARS})
    getIn(w, w.car)
    w.step(60, 1)
    ok(w.st.engine and w.st.powerSets == 0 and w.st.cap == 0 and w.st.hide == 0, name .. " is left alone")
    eq(state().gear, nil, name .. ": no gears")
  end
end)

test("stalled: a car by the key again, a bike by one kick, and with the kickstart off it cranks by itself", function()
  local w = C.sim({config = CARS})
  getIn(w, w.car)
  turnKey(w)
  for _ = 1, 3 do w.press("b") end
  w.step(80, 0.2)
  ok(not w.st.engine and state().keyOff, "a car in fourth from a standstill: stalled, the engine off")
  eq(state().bike.kick, nil, "no kick")
  fake.reset()
  w = B.sim({config = B.BOTH})
  getIn(w, w.bike)
  kick(w)
  w.step(120, 0)
  ok(w.st.engine, "a bike, kicked over")
  for _ = 1, 3 do w.press("b") end
  eq(state().gear, 4, "in fourth")
  w.step(60, 0.2)
  local k = state().bike.kick
  ok(k and k.need == 1 and not w.st.engine, "stalled: it waits for one kick")
  eq(state().keyOff, false, "no key")
  kick(w)
  ok(w.st.engine, "kicked over")
  eq(state().gear, 1, "and in first, or it would stall again")
  w.step(200, 1)
  ok(w.speed() > 5 and state().bike.kick == nil, "it drives")
  fake.reset()
  w = B.sim({config = both({kickstart = false})})
  w.step(30)
  for _ = 1, 3 do w.press("b") end
  w.step(60, 0.2)
  eq(state().bike.kick, nil, "the kickstart off: nothing to kick")
  ok(w.st.engine, "and the engine is never touched")
end)

test("from a bike into a car and back, in one run: each has its own start every time", function()
  local w = B.sim({config = B.BOTH})
  fake.models[0xCA] = {name = "banshee", kind = "vehicle"}
  local car = fake.vehicle(0xCA, {x = 5, y = 0, z = 0}, 0)
  local engine = {[w.bike] = true, [car] = true}
  local N = fake.natives
  N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v) if v == fake.player_vehicle then return fake.player end end
  N["VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS"] = function(v) return v == car and 2 or 0 end
  N["PED::IS_PED_ON_ANY_BIKE"] = function() return fake.player_vehicle == w.bike end
  N["VEHICLE::SET_VEHICLE_ENGINE_ON"] = function(v, on) engine[v] = on if v == w.bike then w.st.engine = on end end
  for round = 1, 3 do
    getIn(w, w.bike)
    ok(not engine[w.bike] and state().bike.kick and not state().keyOff, round .. ": the bike waits for its kick")
    kick(w)
    ok(engine[w.bike], round .. ": and runs")
    w.step(60, 0, 1)
    getIn(w, car)
    ok(not engine[car] and state().keyOff and not state().bike.kick, round .. ": the car waits for its key")
    turnKey(w)
    ok(engine[car] and not state().keyOff, round .. ": and runs")
  end
  -- off the bike before it was kicked over, straight into the car
  getIn(w, w.bike)
  getIn(w, car)
  ok(state().keyOff and not state().bike.kick, "the kick left undone doesn't follow him into the car")
  turnKey(w)
  ok(engine[car], "which starts by its key")
end)

test("one gate to the engine: neither half can turn off the other's, whatever it thinks", function()
  fake.files["rally.lua"] = [[
    local C = require("core")
    vh.on("test:off", function(_, v)
      vh.log("asked: " .. tostring(C.engine(v.who, C.seat() and select(2, C.seat()), false, false)))
    end)
    return {frame = function() end, stop = function() end}
  ]]
  local w = C.sim()
  fake.enter(w.car)
  w.step(30, 0)
  fake.event("test:off", '{"who":"kick"}')
  w.step(2, 0)
  ok(logged("asked: false") and w.st.engine, "a kick for a car's engine: refused, and it runs")
  fake.reset()
  fake.files["rally.lua"] = [[
    local C = require("core")
    vh.on("test:off", function(_, v)
      vh.log("asked: " .. tostring(C.engine(v.who, select(2, C.seat()), false, false)))
    end)
    return {frame = function() end, stop = function() end}
  ]]
  w = B.sim({config = B.BOTH})
  w.step(30, 0)
  fake.event("test:off", '{"who":"key"}')
  w.step(2, 0)
  ok(logged("asked: false") and w.st.engine, "the key for a bike's: refused as well")
end)

test("a car's drifting and cameras stay off a bike", function()
  local w = B.sim({config = both({drift_cam = true, cam_inside = true, kickstart = false})})
  w.step(30)
  w.rollTo(15)
  fake.pad_state.lx = 0.8
  w.step(120, 1, 0.5)
  for _, e in ipairs(fake.emitted) do
    ok(e.name ~= "viceunleashed:chase" or e.json:find('"on":0', 1, true), "no drift camera")
    ok(e.name ~= "viceunleashed:neck" or e.json:find('"in":0', 1, true), "no in-car view")
  end
  ok(not text("LEFT FOOT"), "no left-foot braking")
  ok(not w.st.badPush, "and no push but the wheelie's own")
end)

-- the two together on a bike: gears under a wheelie
local function wheelie(w)
  if w.speed() < 8 then w.rollTo(8) end
  local guard = 0
  while not (state().bike.wheelie and state().bike.needle) and guard < 150 do
    w.step(1, 1, 0, 0, 1)
    guard = guard + 1
  end
  return state().bike.wheelie == "wheelie"
end

test("a wheelie with manual gears: shifting in it leaves it up, and its dial and the gear panel both show", function()
  local w = B.sim({config = B.BOTH})
  w.step(30)
  ok(wheelie(w), "up")
  local gear = state().gear
  for i = 1, 90 do
    local s = state().bike
    local err = (s.spot or 0) - (s.needle or 0)
    w.step(1, math.max(0, math.min(1, 0.6 + 2 * err)), 0, 0, 0.3)
    if i == 30 then
      fake.pad_state.b = true
    elseif i == 33 then
      fake.pad_state.b = false
    end
  end
  eq(state().bike.wheelie, "wheelie", "still up")
  eq(state().gear, gear + 1, "a gear higher")
  local hasGear, hasMetres = text(tostring(gear + 1)), false
  for _, d in ipairs(fake.draws) do if tostring(d.text):match("^%d+ m$") then hasMetres = true end end
  ok(hasGear and hasMetres, "the panel and the dial")
end)

test("the gear panel, the key's dial, the balance dial and a wheelie's length never lie over each other", function()
  -- (as config.lua places them: each part's own corner, in shares of a 16:9 screen)
  local t = assert(load(B.BOTH))()
  local dialRight = t.dial_x + (30 + 16) / 1080 / (16 / 9)
  local lengthBottom = t.dial_y + (30 + 24 + 45 + 14) / 1080
  ok(dialRight < t.panel_x, "the dial ends left of the panel: " .. dialRight)
  ok(lengthBottom < t.panel_y, "the length ends above it: " .. lengthBottom)
end)

test("the buttons of both halves go to the plugin as one word", function()
  local w = B.sim({config = both({pad_hop = '"rs"'})})
  w.step(60, 0.3)
  local gears, hop = (1 << 1) | (1 << 2), 1 << 8
  eq(w.st.hide, gears | hop, "Circle and Square for the gears, R3 for the hop")
  local n = w.st.states
  w.step(60, 0.3)
  ok(w.st.states - n <= 8, "a few times a second, not once for each half: " .. (w.st.states - n))
  fake.press("F12")
  w.step(3)
  eq(w.st.hide, gears | hop | 1 | (1 << 3) | (0xF << 11), "the menu's with them while it is open")
  fake.press("F12")
  w.step(3)
  fake.enter(nil)
  w.step(5)
  eq(w.st.hide, 0, "on foot: none")
  -- a hop on a shift button would shift and hop at once
  fake.reset()
  w = B.sim({config = both({pad_hop = '"b"'})})
  w.step(60, 0.3)
  ok(logged("pad_hop is a gear button too"), "said")
  w.press("b", 10, 0.3)
  w.step(20, 0.3)
  eq(w.st.hops, 0, "Circle only shifts")
end)

test("one half fails: it lets go of what it held, the player is told, and the other half goes on", function()
  fake.files["wheelie.lua"] = "error('broken')"
  local w = C.sim({config = CARS})
  getIn(w, w.car)
  ok(logged("the bike side stopped after an error"), "said in the log")
  ok(fake.noted("the bike side stopped"), "and on the screen")
  ok(state().keyOff, "the car still has its key")
  turnKey(w)
  w.step(200, 1)
  ok(w.st.speed > 5 and w.gear(), "and its gears")
  fake.press("F12")
  w.step(3, 0)
  ok(text("The bike side stopped: ViceHook.log says why"), "the menu says so too")
  ok(w.go("Bikes >") and w.go("Cars >"), "and still works")
  -- the cars' half
  fake.reset()
  fake.files["gears.lua"] = "error('broken')"
  w = B.sim({config = B.BOTH})
  getIn(w, w.bike)
  ok(logged("the car side and the gears stopped after an error"), "the other one: said")
  kick(w)
  ok(w.st.engine, "a bike still starts by its kick")
  ok(wheelie(w), "and wheelies")
  fake.press("F12")
  w.step(3, 0)
  for _, page in ipairs({"Cars >", "Bikes >", "Camera >", "Screen and rumble >"}) do ok(w.go(page), page) end
end)

test("an error in a frame of the bikes' half gives a waiting engine back", function()
  local w = B.sim({config = B.BOTH})
  getIn(w, w.bike)
  ok(not w.st.engine, "waiting for its kick")
  -- (the stick's reading breaks: only the bikes' half does sums with it here)
  fake.natives["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function() return {x = 0, y = "?", z = 1} end
  w.step(5, 0)
  ok(logged("the bike side stopped after an error"), "it stopped")
  ok(w.st.engine, "and the engine runs")
  w.step(120, 1)
  ok(w.speed() > 5, "he can ride on")
end)

test("Vice Shift or Vice Wheelie still installed: this mod does nothing at all and says which to take out", function()
  for event, name in pairs({["viceshift:state"] = "Vice Shift", ["vicewheelie:hello"] = "Vice Wheelie",
    ["vicebike:alive"] = "Vice Bike"}) do
    fake.reset()
    local w = C.sim({config = CARS})
    getIn(w, w.car)
    ok(not w.st.engine, "the key has the engine off")
    fake.event(event, "{}")
    w.step(3, 0)
    ok(w.st.engine, name .. ": the engine is given back at once")
    ok(fake.noted("take " .. name .. " out first"), name .. ": said on the screen")
    w.step(200, 1)
    ok(w.st.cap == 0 and w.st.hide == 0 and not w.gear(), name .. ": no gears, no buttons, no panel")
    fake.press("F12")
    w.step(3, 1)
    ok(text("Off: take " .. name .. " out, it is built in"), name .. ": and the menu says why")
  end
  -- only its plugin left behind: that does nothing by itself
  fake.reset()
  local w = C.sim({config = CARS})
  fake.event("viceshift:plugin", '{"version":2,"hooked":true}')
  getIn(w, w.car)
  ok(state().keyOff, "ViceShift.asi alone doesn't stop the mod")
  -- but it is in the way of the shift buttons: the plugin says so, and the player is told which file, not of SDL3
  fake.event("viceunleashed:plugin", '{"version":2,"build":"0.3.0","hooked":false,"family":true}')
  w.step(3, 0)
  ok(fake.noted("Take ViceShift.asi and ViceThrottle.asi out"), "said on the screen")
  fake.now = fake.now + 140000
  for _ = 1, 5 do w.press("b") w.step(10, 1) end
  ok(not fake.noted("SDL3 is required"), "nothing about SDL3")
end)

test("its own old version, Vice Throttle, still installed: this one stays off, and leaves the menu key to it", function()
  local function quiet(w, how)
    ok(w.st.engine and fake.noted("take Vice Throttle out, that is its old version"), how .. ": said on the screen")
    w.step(400, 1)
    ok(w.st.cap == 0 and w.st.hide == 0 and not w.gear(), how .. ": no gears, no buttons, no panel")
    fake.press("F12")
    w.step(3, 1)
    ok(not state().menu and not text("ViceUnleashed"), how .. ": no second menu over the old one's")
    ok(fake.noted("take Vice Throttle out, that is its old version"), how .. ": why, once more")
  end
  for _, word in ipairs({"hello", "state", "shown"}) do
    fake.reset()
    local w = C.sim({config = CARS})
    getIn(w, w.car)
    fake.event("vicethrottle:" .. word, "{}")
    w.step(3, 0)
    quiet(w, word)
  end
  -- it says nothing on foot: found on the list of running mods, loaded before this one or a while after
  for _, wait in ipairs({0, 60 * 10}) do
    fake.reset()
    local w = C.sim({config = CARS})
    fake.enter(nil)
    w.step(wait + 1, 0)
    fake.imports["vice-throttle"] = {state = function() end}
    w.step(60 * 3, 0)
    fake.enter(w.car)
    w.step(5, 0)
    quiet(w, "on the list after " .. wait)
    fake.imports["vice-throttle"] = nil
  end
  -- the menu open as it is found: shut
  fake.reset()
  local w = C.sim({config = CARS})
  getIn(w, w.car)
  fake.press("F12")
  w.step(3, 0)
  ok(state().menu, "open")
  fake.event("vicethrottle:state", "{}")
  w.step(3, 0)
  ok(not state().menu, "and shut")
end)

test("the whole mod off: nothing is touched, and it says so once to a player who gets in", function()
  local w = C.sim({config = C.with({mod_on = false}, CARS)})
  fake.enter(nil)
  w.step(80, 0)
  fake.enter(w.car)
  w.step(200, 1)
  ok(w.st.engine and w.st.powerSets == 0 and w.st.cap == 0 and w.st.hide == 0, "nothing")
  ok(fake.noted("ViceUnleashed is switched off: R1 + D-pad right opens its menu"), "said: " .. tostring(fake.last_note()))
end)

test("the rally side's place: its own frame, its own page, and a failure that stops nothing else", function()
  fake.files["rally.lua"] = [[
    local M = {tip = "The rally side", pages = {}}
    local row = require("menu").row
    M.pages.rally = {title = "RALLY", size = 3, draw = function() row.label("STAGES: " .. tostring(M.n ~= nil)) end}
    function M.frame() M.n = (M.n or 0) + 1 end
    function M.stop() vh.log("rally: let go") end
    vh.on("test:boom", function() M.frame = function() error("boom") end end)
    return M
  ]]
  local w = C.sim({config = CARS})
  getIn(w, w.car)
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >") and text("STAGES: true"), "a row on the first page, and its page")
  fake.press("F12")
  w.step(3, 0)
  fake.event("test:boom", "{}")
  w.step(3, 0)
  ok(logged("the rally side stopped after an error") and logged("rally: let go"), "stopped, and let go")
  ok(state().keyOff, "the car's key is as it was")
  turnKey(w)
  w.step(100, 0)
  ok(w.st.engine, "and starts it")
end)
