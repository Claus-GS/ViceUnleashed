-- The kickstart: a motorbike or a quad the rider gets on has its engine off until it is kicked over, the left stick
-- taken from its top to its bottom in one quick stroke.
local H = dofile("tests/support/bikesim.lua")
H.onR3()

local function state() return fake.mod_vh.exports.state().bike end

-- the dice the mod rolls for how many kicks a bike takes: the tests say how they fall
local random = math.random
local function dice(v) math.random = function() return v end end  -- luacheck: ignore 122
local function fair() math.random = random end  -- luacheck: ignore 122

-- A bike the rider walks up to and gets on (a sim starts with the rider already on it): off it, Triangle on the
-- controller, and on it.
local function getOn(opts, roll)
  dice(roll or 0)
  local w = H.sim(opts)
  fake.enter(nil)
  w.step(3)
  w.press("y", 3)
  fake.enter(w.bike)
  w.step(3)
  fair()
  return w
end

-- the left stick at its top, then down to its bottom over FRAMES frames, on the throttle
local function stroke(w, frames, throttle)
  throttle = throttle or 0.6
  fake.pad_state.ly = 1
  w.step(4, throttle)
  for i = 1, frames do
    fake.pad_state.ly = 1 - 2 * i / frames
    w.step(1, throttle)
  end
  w.step(2, throttle)
end

-- The kick's display, as it is on the screen just now: the word KICK, the line under it, and the lever's way, a row
-- of small dots with the lever on it, a bigger dot. Of the lever: where it is on the row, from 1 at its top to -1 at
-- its bottom, its colour, and how far it is off the row sideways.
local WHITE, DIM, GREEN, RED = 0xFFFFFFFF, 0xFFFFFFA0, 0x6CF08AFF, 0xFF3B30FF
local function display(w)
  local v = {kick = w.text(function(d) return d.text == "KICK" end),
    line = w.text(function(d) return d.font == 3 end), row = {}}
  for _, d in ipairs(fake.draws) do
    if d.kind == "gradient" then
      local dot = {x = d.x + d.w / 2, y = d.y + d.h / 2, h = d.h, color = d.from}
      if d.from == 0xFFFFFFB0 then v.row[#v.row + 1] = dot else v.lever = dot end
    end
  end
  table.sort(v.row, function(a, b) return a.y < b.y end)
  if v.lever and #v.row > 1 then
    local top, bottom = v.row[1], v.row[#v.row]
    v.at = 1 - 2 * (v.lever.y - top.y) / (bottom.y - top.y)
    v.off = math.abs(v.lever.x - top.x)
  end
  return v
end
local function near(a, b) return a ~= nil and math.abs(a - b) < 0.02 end

test("a bike the mod loads on is running: only one the rider gets on needs a kick", function()
  local w = H.sim()
  w.step(30, 1)
  eq(state().kick, nil, "no kickstart on the bike he is riding")
  ok(w.speed() > 2, "and it drives: " .. w.speed())
  ok(w.st.engine, "the engine was left alone")
  eq(w.st.engineCalls, 0, "not once asked for")
end)

test("getting on, the engine is off whatever is pressed; the throttle brings up the kick's display", function()
  local w = getOn()
  ok(state().kick, "a kickstart is waiting")
  ok(not w.st.engine, "the engine is off")
  ok(not state().kick.shown and not w.has("KICK"), "nothing shown until the throttle is touched")
  w.step(90, 1)
  ok(w.speed() < 0.5, "full throttle and the bike stands: " .. w.speed())
  ok(not w.st.engine, "still off")
  ok(state().kick.shown, "the display is up")
  local v = display(w)
  ok(v.kick and v.kick.color == WHITE and v.kick.font == 2, "the word KICK, white, in Bahnschrift")
  ok(v.line and v.line.text == "LEFT STICK UP, THEN DOWN" and v.line.color == DIM,
    "and under it what to do: " .. tostring(v.line and v.line.text))
  eq(state().kick.word, "LEFT STICK UP, THEN DOWN")
  ok(v.kick.y < v.line.y, "the line is under the word")
  ok(not w.has("L3"), "no L3 ring")
  for _, d in ipairs(fake.draws) do ok(d.kind ~= "poly", "and no arrow") end
end)

test("the lever goes straight from the top to the bottom with the left stick", function()
  local w = getOn()
  w.step(20, 1)
  local v = display(w)
  eq(#v.row, 9, "its way is a row of nine dots")
  for i, d in ipairs(v.row) do
    ok(math.abs(d.x - v.row[1].x) < 1e-9, "one straight under the other: dot " .. i)
    if i > 1 then ok(d.y > v.row[i - 1].y, "from the top down") end
  end
  ok(v.row[1].x > v.kick.x, "right of the word")
  ok(v.row[#v.row].y + v.lever.h / 2 < v.line.y, "and over the line under it")
  ok(near(v.at, 0) and v.off < 1e-9 and v.lever.color == WHITE, "the stick at rest: the lever in the middle: " ..
    tostring(v.at))
  fake.pad_state.ly = 1
  w.step(3, 1)
  v = display(w)
  ok(near(v.at, 1) and v.off < 1e-9, "the stick up: the lever at the top: " .. tostring(v.at))
  eq(state().kick.lever, 1)
  fake.pad_state.ly = 0.5
  w.step(1, 1)
  v = display(w)
  ok(near(v.at, 0.5) and v.off < 1e-9, "half way up: half way up the row: " .. tostring(v.at))
  -- (slowly down, so that it is no kick)
  for i = 1, 40 do
    fake.pad_state.ly = 0.5 - 1.5 * i / 40
    w.step(1, 1)
    ok(display(w).off < 1e-9, "never off the row sideways")
  end
  v = display(w)
  ok(near(v.at, -1), "the stick down: the lever at the bottom: " .. tostring(v.at))
  -- and left or right moves nothing
  fake.pad_state.ly, fake.pad_state.lx = 0, 1
  w.step(3, 1)
  v = display(w)
  ok(near(v.at, 0) and v.off < 1e-9, "the stick to the side: the lever in the middle, on its row")
  fake.pad_state.lx = 0
end)

test("until it is kicked over there is no wheelie and no hop, and nothing is kept from the game", function()
  local w = getOn()
  w.step(10, 1)
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end  -- full throttle, the stick pulled back
  eq(state().wheelie, nil, "no wheelie")
  eq(w.st.turnPushes, 0, "nothing pushed")
  w.press("rs", 20, 0.5)
  w.step(20, 0.5)
  eq(w.st.hops, 0, "no hop")
  eq(w.st.hide, 0, "and no button kept from the game")
end)

test("one quick stroke of the left stick, top to bottom, is a kick: the engine starts", function()
  local w = getOn(nil, 0)
  eq(state().kick.need, 1)
  w.step(5, 0.6)
  stroke(w, 4)
  ok(w.st.engine, "kicked over: the engine runs")
  eq(w.st.dips, 1, "and the bike dipped under the kick")
  local v = display(w)
  ok(v.kick.color == GREEN and v.lever.color == GREEN and near(v.at, -1), "KICK and the lever green, at the bottom")
  ok(v.line.text == "STARTED" and v.line.color == GREEN, "and it says STARTED: " .. v.line.text)
  eq(state().kick.word, "STARTED")
  fake.pad_state.ly = 0
  w.step(10, 1)
  ok(near(display(w).at, -1), "the lever stays down while it says so")
  w.step(50, 1)
  ok(not w.has("KICK") and not w.has("STARTED"), "the display is gone within a second")
  w.step(60, 1)
  eq(state().kick, nil, "and the kickstart is over")
  ok(w.speed() > 3, "it drives: " .. w.speed())
  ok(w.st.hide ~= 0, "the hop button is the mod's again")
  -- the dice the other way: three kicks
  fake.reset()
  w = getOn(nil, 0.99)
  eq(state().kick.need, 3)
  w.step(5, 0.6)
  stroke(w, 4)
  ok(not w.st.engine, "one kick isn't enough this time")
  eq(state().kick.done, 1)
  local line = display(w).line
  ok(line.text == "AGAIN" and line.color == DIM, "it asks for another: " .. line.text)
  ok(display(w).kick.color == WHITE, "KICK still white")
  w.step(60, 0.6)
  eq(display(w).line.text, "LEFT STICK UP, THEN DOWN", "and then says how once more")
  stroke(w, 4)
  ok(not w.st.engine, "nor two")
  stroke(w, 4)
  ok(w.st.engine, "the third starts it")
end)

test("a slow push of the stick is no kick, and nothing counts before the throttle has the dial up", function()
  local w = getOn(nil, 0)
  stroke(w, 4, 0)
  ok(not w.st.engine and state().kick.done == 0, "no dial, no kick")
  fake.pad_state.ly = 0
  w.step(5, 0.6)
  stroke(w, 40)
  ok(not w.st.engine, "a slow stroke doesn't start it")
  eq(state().kick.done, 0)
  local v = display(w)
  ok(v.line.text == "HARDER" and v.line.color == RED, "too slow: HARDER, in red: " .. v.line.text)
  ok(v.kick.color == WHITE and v.lever.color == WHITE, "the rest as it was")
  stroke(w, 5)
  ok(w.st.engine, "a quick one does")
end)

test("the kick goes from the top to the bottom: the stick thrown up from the bottom is no kick", function()
  local w = getOn(nil, 0)
  w.step(5, 0.6)
  fake.pad_state.ly = -1
  w.step(4, 0.6)
  fake.pad_state.ly = 1
  w.step(3, 0.6)
  ok(not w.st.engine, "up is no kick")
  eq(state().kick.done, 0)
  ok(near(display(w).at, 1), "the lever is at the top")
  fake.pad_state.ly = -1
  w.step(3, 0.6)
  ok(w.st.engine, "and down from there is")
end)

test("invert_stick turns the lever round with the rest of the stick", function()
  local w = getOn({config = H.with({invert_stick = true})}, 0)
  w.step(5, 0.6)
  fake.pad_state.ly = -1
  w.step(4, 0.6)
  fake.pad_state.ly = 1
  w.step(3, 0.6)
  ok(w.st.engine, "started")
end)

test("three kicks on an unlucky new bike, and it starts on the third", function()
  local w = getOn(nil, 0.99)
  eq(state().kick.need, 3)
  w.step(5, 0.6)
  for i = 1, 2 do
    stroke(w, 4)
    ok(not w.st.engine, "not on kick " .. i)
  end
  stroke(w, 4)
  ok(w.st.engine, "on the third")
end)

test("a quad is kicked over too; bicycles have no engine to kick", function()
  local w = getOn({kind = "quad"}, 0)
  ok(state().kick and not w.st.engine, "a quad waits for its kick")
  w.step(5, 0.6)
  stroke(w, 4)
  ok(w.st.engine, "and starts")
  fake.reset()
  w = getOn({kind = "bicycle"})
  eq(state().kick, nil)
  eq(w.st.engineCalls, 0, "nothing asked of a bicycle")
end)

test("kickstart = false leaves the game's own start", function()
  local w = getOn({config = H.with({kickstart = false})})
  eq(state().kick, nil)
  ok(w.st.engine, "the engine is the game's")
  eq(w.st.engineCalls, 0, "never asked for")
  w.step(60, 1)
  ok(w.speed() > 3)
end)

test("turning the mod off on a bike that wasn't started leaves no engine held: it runs", function()
  local w = getOn()
  ok(not w.st.engine)
  fake.press("F12")
  w.step(3)
  fake.key("RETURN", true) w.step(1) fake.key("RETURN", false) w.step(1)  -- the top row: ViceUnleashed (everything)
  fake.press("F12")
  w.step(10)
  ok(w.st.engine, "the mod off: the engine runs, the game as it comes")
  eq(state().kick, nil)
  local calls = w.st.engineCalls
  w.step(60, 1)
  eq(w.st.engineCalls, calls, "and it is asked for no more")
  ok(w.speed() > 3, "it drives")
end)

test("getting off a bike that wasn't started leaves its engine off, and free to start by itself", function()
  local w = getOn()
  w.step(30, 1)
  ok(not w.st.engine)
  fake.enter(nil)
  w.step(5)
  ok(not w.st.engine, "it wasn't started, and isn't as he walks away")
  ok(w.st.engineAuto, "but the game may start it")
  local calls = w.st.engineCalls
  w.step(60)
  eq(w.st.engineCalls, calls, "nothing is held")
end)

test("the menu has the kickstart's switch: turned off while the engine waits, it starts; and it is kept", function()
  local w = getOn()
  ok(not w.st.engine)
  fake.press("F12")
  w.step(3)
  ok(w.has("engine off: kick it over"), "the line under the top says why it stands")
  ok(w.go("Bikes >") and w.has("Kick to start"), "the row is there, on the bikes' page")
  ok(w.has("Hold the throttle: left stick up, then down"), "the foot of the menu says how")
  fake.key("RETURN", true) w.step(1) fake.key("RETURN", false) w.step(1)
  w.step(3)
  ok(w.st.engine, "switched off: the engine runs")
  eq(state().kick, nil)
  ok(w.store():find('"kickstart":false', 1, true), "kept in store.json")
  fake.press("F12")
  w.step(3)
  -- and from then on a bike he gets on starts as the game starts it
  fake.enter(nil)
  w.step(5)
  w.press("y", 3)
  fake.enter(w.bike)
  w.step(5)
  eq(state().kick, nil, "no kick asked for")
  ok(w.st.engineAuto, "the engine is the game's")
end)

test("a game that takes the call and keeps the engine running: the kickstart gives up and says so", function()
  local w = getOn({engineStuck = true})
  ok(state().kick, "it waits for a kick")
  w.step(200, 1)
  eq(state().kick, nil, "the bike drove off on the throttle: given up")
  ok(w.logged("the engine didn't stay off"), "and the log says why")
  ok(w.speed() > 4)
end)

-- a started bike, ridden a little and brought to a stop
local function started()
  local w = getOn(nil, 0)
  w.step(5, 0.6)
  stroke(w, 4)
  ok(w.st.engine, "started")
  fake.pad_state.ly = 0
  w.step(120, 0.5)
  w.step(150, 0, 1)
  return w
end
local function offAndOn(w)
  fake.enter(nil)
  w.step(60)
  w.press("y", 3)
  fake.enter(w.bike)
  w.step(3)
end

test("every time he gets on there is a kick: once on a bike he has been on, up to three on a new one", function()
  -- however he got off: the exit button tapped, held, or thrown off (the game doesn't say if a bike was left running)
  for _, how in ipairs({"tap", "hold", "thrown"}) do
    local w = started()
    if how == "tap" then w.press("y", 3) w.press("y", 3) elseif how == "hold" then w.press("y", 40) end
    dice(0.99)
    offAndOn(w)
    fair()
    ok(state().kick, how .. ": a kick again")
    ok(not w.st.engine, how .. ": the engine is off")
    eq(state().kick.need, 1, how .. ": only once, been on it before")
    ok(w.logged("been on it before"), "the log says why")
    fake.reset()
  end
end)

test("a new bike takes one to three kicks, at random", function()
  for roll, want in pairs({[0] = 1, [0.5] = 2, [0.99] = 3}) do
    getOn(nil, roll)
    eq(state().kick.need, want, "dice " .. roll)
    fake.reset()
  end
  getOn(nil, 1)
  eq(state().kick.need, 3, "never more than three")
end)

test("a bike taken from its rider wants its kick too", function()
  dice(0)
  local w = H.sim()
  fake.enter(nil)
  w.step(3)
  w.press("y", 30)
  local seat = fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"]
  local other = {}
  fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function() return other end
  fake.enter(w.bike)
  w.step(2)
  fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = seat
  w.step(5)
  fair()
  ok(state().kick, "a kick")
end)

test("kicked over, the engine is kept running for a second and a half, then it is the game's", function()
  local w = getOn(nil, 0)
  w.step(5, 0.6)
  stroke(w, 4)
  ok(w.st.engine, "started")
  -- the game's own start, asked for by the throttle all the while, takes the engine down once more
  w.st.engine = false
  w.step(1, 0.6)
  ok(w.st.engine, "the mod has it running again at once")
  ok(w.st.engineAuto, "with the game free to start it")
  w.step(100, 0.6)  -- past the second and a half
  eq(state().kick, nil, "the kickstart is over")
  local calls = w.st.engineCalls
  w.step(120, 0.6)
  eq(w.st.engineCalls, calls, "and the engine is asked for no more")
  w.st.engine = false
  w.step(30, 0.6)
  ok(not w.st.engine, "what the game does with it from there is the game's")
end)

test("with no lean keys a rider on the keyboard has the game's own start, controller or none", function()
  -- a controller is plugged in but nobody has touched it; the keys ride the bike
  dice(0)
  local none = {config = H.with({key_lean_back = '""'})}
  local w = H.sim(none)
  fake.enter(nil)
  w.step(1000)  -- a quarter of a minute and more with the controller untouched
  fake.natives["PAD::IS_CONTROL_PRESSED"] = function(_, control)
    return control == fake.mod_vh.joaat("INPUT_VEH_ACCELERATE")
  end
  fake.enter(w.bike)
  w.step(5)
  eq(state().kick, nil, "no kick asked for")
  ok(w.st.engine, "the engine runs")
  eq(w.st.engineCalls, 0, "and was never asked for")
  -- no controller at all
  fake.reset()
  w = H.sim(none)
  w.st.noPad = true
  fake.enter(nil)
  w.step(5)
  fake.enter(w.bike)
  w.step(5)
  fair()
  eq(state().kick, nil, "none with no controller")
  ok(w.st.engine)
end)

test("a bike that is rolling as he gets on is left running", function()
  dice(0)
  local w = H.sim()
  w.rollTo(10)
  fake.enter(nil)
  w.step(3, 1)
  w.press("y", 3, 1)
  fake.enter(w.bike)
  w.step(5, 1)
  fair()
  ok(w.speed() > 3, "rolling: " .. w.speed())
  eq(state().kick, nil, "no kickstart on a bike under way")
  ok(w.st.engine)
end)

test("the kickstart says in the log what it does, and never floods it", function()
  local w = getOn(nil, 0.5)
  ok(w.logged("kickstart: akuma takes 2 kicks (a new bike)"), "how many it takes")
  w.step(5, 0.6)
  stroke(w, 4)
  ok(w.logged("kickstart: kick 1 of 2"), "each kick")
  stroke(w, 4)
  ok(w.logged("kick 2 of 2") and w.logged(": started"), "and the start")
  for _ = 1, 60 do
    offAndOn(w)
    w.step(5, 0.6)
    stroke(w, 4)
  end
  local lines = 0
  for _, l in ipairs(fake.logs) do if tostring(l):find("kickstart:", 1, true) then lines = lines + 1 end end
  ok(lines <= 80, "no more than eighty lines in a run: " .. lines)
end)

test("the first time ever, a rider who sits on the throttle is told whose kickstart it is; never again", function()
  local w = getOn()
  w.step(100, 1)
  ok(not fake.noted("kickstart"), "not at once")
  w.step(100, 1)
  eq(fake.last_note(), "ViceUnleashed kickstart: the R1 + D-pad right menu turns it off")
  ok(#fake.last_note() <= 70, "short enough for a note's one line")
  local notes = #fake.notes
  w.step(400, 1)
  eq(#fake.notes, notes, "once")
  ok(w.store():find('"hints":{"kick":true}', 1, true), "and kept: " .. w.store())
  -- the game started again, with that store
  local store = w.store()
  fake.reset()
  w = getOn({store = store})
  w.step(400, 1)
  ok(state().kick and not w.st.engine, "it waits for its kick")
  ok(not fake.noted("kickstart"), "and says nothing: he has been told")
  -- a rider who kicks it over at once is never told
  fake.reset()
  w = getOn(nil, 0)
  w.step(5, 0.6)
  stroke(w, 4)
  w.step(300, 1)
  ok(not fake.noted("kickstart"), "no need")
  -- with no key for the menu the note names the pad's buttons, and with neither the config file
  fake.reset()
  w = getOn({config = H.with({key_menu = '""'})})
  w.step(200, 1)
  eq(fake.last_note(), "ViceUnleashed kickstart: the R1 + D-pad right menu turns it off")
  fake.reset()
  w = getOn({config = H.with({key_menu = '""', pad_menu = '""'})})
  w.step(200, 1)
  eq(fake.last_note(), "ViceUnleashed kickstart: config.lua turns it off")
end)

test("a bike that is gone from under him ends the kickstart, and is no mark against it", function()
  local w = getOn()
  ok(state().kick, "waiting")
  w.bike.deleted = true
  w.step(5, 1)
  eq(state().kick, nil, "over")
  ok(not w.logged("no kickstart again") and not w.logged("none on this bike"), "and not given up on")
end)

test("the menu open while the engine waits: its buttons are kept from the game, the hop's is not", function()
  local w = getOn()
  w.step(10)
  eq(w.st.hide, 0, "waiting for its kick: nothing kept")
  fake.press("F12")
  w.step(3)
  eq(w.st.hide, 1 | 2 | 4 | 8 | (1 << 11) | (1 << 12) | (1 << 13) | (1 << 14), "the D-pad and the face buttons")
  fake.press("F12")
  w.step(3)
  eq(w.st.hide, 0, "and none again when it shuts")
end)

test("the kick's stroke, and the stick thrown back up after it, is no hop; once the engine runs a flick is", function()
  local w = getOn()
  w.step(5, 0.6)
  stroke(w, 4)
  ok(state().kick.started, "started")
  fake.pad_state.ly = 1  -- straight from the bottom to the top again
  w.step(6, 0.6)
  eq(w.st.hops, 0, "no hop as the bike starts")
  fake.pad_state.ly = 0
  w.step(150, 0.6)
  fake.pad_state.ly = -1
  w.step(4, 0.6)
  fake.pad_state.ly = 1
  w.step(4, 0.6)
  eq(w.st.hops, 2, "later a flick hops")
end)

-- ---- on the keyboard

local function keyRider(roll, opts)
  dice(roll or 0)
  opts = opts or {}
  opts.store = '{"hints":{"keys":true,"kick":true}}'
  local w = H.sim(opts)
  w.st.noPad = true
  fake.enter(nil)
  w.step(70)
  fake.enter(w.bike)
  w.step(3)
  fair()
  return w
end
local function keyStroke(w, gap, held)
  fake.key("T", true)
  w.step(held or 4, 1)
  fake.key("T", false)
  w.step(gap, 1)
  fake.key("Z", true)
  w.step(3, 1)
  fake.key("Z", false)
  w.step(2, 1)
end

test("on the keyboard the lean keys are the lever: T, then Z, and it runs", function()
  local w = keyRider()
  ok(state().kick, "a kick is asked for")
  w.step(20, 1)
  ok(w.speed() < 1, "the engine is off")
  eq(display(w).line.text, "PRESS T, THEN Z", "the display says the keys")
  keyStroke(w, 5)
  ok(state().kick and state().kick.started, "started")
  w.step(120, 1)
  ok(w.speed() > 5, "and rides: " .. w.speed())
end)

test("T held and Z pressed over it is a kick too; Z then T, or too slow, is none", function()
  local w = keyRider(0.99)
  w.step(5, 1)
  fake.key("T", true)
  w.step(20, 1)
  fake.key("Z", true)
  w.step(3, 1)
  fake.key("Z", false)
  fake.key("T", false)
  w.step(2, 1)
  eq(state().kick.done, 1, "over it")
  w.step(60, 1)
  fake.key("Z", true)
  w.step(3, 1)
  fake.key("Z", false)
  fake.key("T", true)
  w.step(3, 1)
  fake.key("T", false)
  eq(state().kick.done, 1, "the wrong way round")
  w.step(60, 1)
  keyStroke(w, 40)
  eq(state().kick.done, 1, "too slow")
  eq(state().kick.word, "FASTER", "and told so")
end)

test("the display goes by whose hands it is in: a lean key the keys', a touch of the controller the stick's", function()
  local w = getOn()
  w.step(10, 1)
  eq(display(w).line.text, "LEFT STICK UP, THEN DOWN", "the controller's")
  fake.key("T", true)
  w.step(2, 0)
  eq(display(w).line.text, "PRESS T, THEN Z", "a lean key")
  fake.key("T", false)
  w.step(2, 1)
  eq(display(w).line.text, "LEFT STICK UP, THEN DOWN", "the trigger")
end)

test("off the bike or the kickstart switched off, the keyboard's engine is given back", function()
  local w = keyRider(0, {config = H.with({kickstart = false})})
  eq(state().kick, nil, "switched off")
  w.step(30, 1)
  ok(w.speed() > 1, "it just goes")
end)
