-- The rally side in the one mod: its stages driven from the menu to the finish with the gears, the key, the kick and
-- the wheelies at the same car or bike, and none of them in another's way.
local C = dofile("tests/support/carsim.lua")
local B = dofile("tests/support/bikesim.lua")
local D = dofile("tests/support/drive.lua")

local function state() return fake.mod_vh.exports.state() end
local function logged(s)
  for _, l in ipairs(fake.logs) do if tostring(l):find(s, 1, true) then return true end end
  return false
end
-- everything on the screen, the layers' own drawings with them
local function drawn()
  local out = {}
  local function add(list, dx, dy)
    for _, d in ipairs(list) do
      if d.kind == "layer" then add(fake.layers[d.layer] or {}, dx + (d.dx or 0), dy + (d.dy or 0))
      else out[#out + 1] = {d = d, x = (d.x or 0) + dx, y = (d.y or 0) + dy} end
    end
  end
  add(fake.draws, 0, 0)
  return out
end
local function sees(s)
  for _, e in ipairs(drawn()) do
    if type(e.d.text) == "string" and e.d.text:find(s, 1, true) then return e end
  end
end
local function car(changes, store)
  D.files()
  local w = D.on(C.sim({config = C.with(changes or {}), store = store}))
  fake.enter(w.car)
  w.step(40, 0)
  return w
end
-- from the menu to the start of a stage: MODE is the row of the rally page, NAME how the stage's row begins
local function start(w, mode, name)
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", mode .. " >"), "to the list")
  ok(w.click(name), "the stage is on the list: " .. name)
  ok(w.click("Start"), "started")
  w.step(3, 0)
  ok(not w.menuUp(), "the menu is gone")
end
local function lights(w)
  local n = 0
  while state().rally ~= "run" and n < 60 * 20 do w.step(1, 0) n = n + 1 end
  eq(state().rally, "run", "the lights went out")
end

test("a time attack from the menu to the finish, with the gears at work all the way", function()
  local w = car()
  start(w, "Time attack", "Mountainside")
  w.stage("ac-mountainside")
  lights(w)
  ok(sees("Mountainside"), "the clock's title")
  local off = false
  w.follow(28, function()
    if sees("OFF THE ROUTE") or sees("WRONG WAY") then off = true end
    return state().rally ~= "run"
  end)
  ok(not off, "never off the route")
  eq(state().rally, "done", "the finish")
  ok(w.store():find("ac-mountainside", 1, true) and w.store():find("rally_records", 1, true), "the time is kept")
  ok(state().gear, "still in manual")
  w.stopCar()
  w.step(90, 0)
  ok(w.menuUp() and sees("Result"), "the car stands: the result's page is up")
  ok(w.click("Done"), "done")
  w.step(5, 0)
  eq(state().rally, "idle", "over")
  ok(not state().menu, "and the menu shut")
end)

test("every stage that comes with the mod is on the list and runs from its lights to its finish", function()
  local n = 0
  for _, s in ipairs({{"ac-strip-mine", "Strip Mine"}, {"ac-log-jam", "Log Jam"}, {"ac-farm-tour", "Farm Tour"},
    {"ac-golf-tour", "Golf Tour"}, {"ac-landfill", "Landfill"}, {"ac-red-canyon-run", "Red Canyon Run"},
    {"ac-wetlands-circuit", "Wetlands Circuit"}}) do
    fake.reset()
    local w = car()
    start(w, "Stage", s[2])
    w.stage(s[1])
    lights(w)
    w.follow(60, function() return state().rally ~= "run" end)
    eq(state().rally, "done", s[2])
    n = n + 1
  end
  eq(n, 7, "all")
end)

test("a car whose key isn't turned: the lights wait for it", function()
  local w = car({ignition = true})
  fake.pad_state = {lx = 0, ly = 0}
  fake.enter(nil)
  w.step(30, 0)
  fake.enter(w.car)
  w.step(10, 0)
  ok(state().keyOff, "the engine is off")
  start(w, "Time attack", "Strip Mine")
  w.step(60 * 12, 0)
  eq(state().rally, "ready", "no lights")
  ok(sees("START THE ENGINE") and sees("half a circle"), "it says what to do")
  for a = 0, 200, 8 do  -- the half circle
    local r = math.rad(180 - a)
    fake.pad_state.lx, fake.pad_state.ly = math.cos(r), math.sin(r)
    w.step(1, 0)
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(60, 0)
  ok(w.st.engine and not state().keyOff, "started")
  lights(w)
end)

test("a bike: the lights wait for the kick, and the stage is ridden with a wheelie up", function()
  D.straight(217, B.sim({config = B.BOTH}).bike.pos.z)
  local road = fake.files["stage-custom-1.txt"]
  fake.reset()
  fake.files["stage-custom-1.txt"] = road
  local w = D.on(B.sim({config = B.with({rally_place_lift = 0}, B.BOTH)}))
  fake.enter(nil)
  w.step(3)
  w.press("y", 3)
  fake.enter(w.bike)
  w.step(6)
  ok(state().bike.kick and not state().bike.kick.started, "waiting for its kick")
  start(w, "Time attack", "Straight")
  w.step(60 * 5, 0)
  eq(state().rally, "ready", "no lights")
  ok(sees("START THE ENGINE") and sees("flick it down"), "it says what to do")
  for _ = 1, 3 do
    w.step(5, 0.6)
    for _, y in ipairs({0.5, 1, 1, 0, -1, -1, 0}) do
      fake.pad_state.lx, fake.pad_state.ly = 0, y
      w.step(1, 0.6)
    end
  end
  fake.pad_state.ly = 0
  w.step(20, 0)
  ok(w.st.engine, "kicked over")
  lights(w)
  w.rollTo(12, 1)
  w.step(100, 1, 0, 0, 1)  -- throttle, the stick back
  ok(w.pitch() > 8 and state().rally == "run", "a wheelie in a stage: " .. w.pitch())
  ok(sees("Straight"), "and the clock is there")
end)

test("the spawn point is out of a stage: L1 with the arrows sets none and goes to none, and the run goes on", function()
  local w = car()
  fake.pad_state = {lb = true, down = true}
  w.step(70, 0)
  fake.pad_state = {}
  w.step(5, 0)
  ok(sees("Spawn point set"), "set, before the stage")
  local point = w.store():match('"spawn":(%b{})')
  start(w, "Time attack", "Strip Mine")
  w.stage("ac-strip-mine")
  lights(w)
  w.follow(20, function(at) return at > 200 end)
  fake.pad_state.lb = true
  w.follow(20, function(at) return at > 205 end)
  eq(w.st.hide & (1 << 11 | 1 << 12), 0, "the arrows are the game's with L1 held")
  for _, arrow in ipairs({"up", "down"}) do
    local from = arrow == "up" and 205 or 240
    fake.pad_state[arrow] = true
    w.follow(20, function(at) return at > from + 25 end)  -- (longer than either needs)
    fake.pad_state[arrow] = false
    w.follow(20, function(at) return at > from + 35 end)
  end
  fake.pad_state.lb = false
  eq(state().rally, "run", "still running")
  eq(w.store():match('"spawn":(%b{})'), point, "the point is where it was")
  ok(not sees("Spawn point"), "and nothing is said of it")
end)

test("R1 + L3 puts the car back on the road in first gear, ten seconds dearer, and it neither bogs nor stalls", function()
  local w = car()
  start(w, "Stage", "Strip Mine")
  w.stage("ac-strip-mine")
  lights(w)
  w.follow(40, function(a) return a > 500 end)
  ok((state().gear or 0) >= 1, "driving")
  local function frame() w.follow(40, function() return true end) end
  while state().gear < 4 do
    fake.pad_state.b = true
    frame()
    frame()
    fake.pad_state.b = false
    frame()
  end
  fake.pad_state.rb, fake.pad_state.ls = true, true
  w.follow(40, function() return sees("BACK ON THE ROAD") ~= nil end)
  fake.pad_state.rb, fake.pad_state.ls = false, false
  ok(sees("BACK ON THE ROAD") and sees("+10 s"), "back, and what it cost")
  w.stopCar()
  w.step(20, 0)
  eq(state().gear, 1, "first gear")
  w.step(60, 1)
  ok(not sees("STALLED") and w.st.engine and w.st.speed > 3, "and away: " .. w.st.speed)
  eq(state().rally, "run", "the run goes on")
end)

test("the menu in a stage is one short page of the stage's own: no setting, no other page, no way to one", function()
  local w = car({ignition = true, starter_sound = false})
  start(w, "Time attack", "Strip Mine")
  lights(w)
  local store = w.store()
  for _, how in ipairs({"key", "pad"}) do
    if how == "key" then fake.press("F12") else
      fake.pad_state.rb, fake.pad_state.right = true, true
      w.step(45, 0)
      fake.pad_state.rb, fake.pad_state.right = false, false
    end
    w.step(3, 0)
    ok(w.menuUp() and w.label("Leave the stage") and w.label("Start the stage again"), how .. ": the stage's page: " ..
      table.concat(w.rows(), "|"))
    eq(w.hot(), "Carry on", how .. ": the first row does no harm")
    ok(w.label("Stage") and w.label("Strip Mine: the clock is running"), how .. ": which stage: " ..
      table.concat(w.rows(), "|"))
    for _, l in ipairs({"Cars >", "Bikes >", "Drift camera settings >", "Buttons >", "Rally >", "Championship >", "Rally settings >",
      "Options >", "Back"}) do
      ok(not w.label(l), how .. ": no " .. l)
    end
    fake.mouse_state = nil
    w.key("ESCAPE")
    w.step(3, 0)
    ok(not w.menuUp(), how .. ": Escape shuts it, and there is no page behind it")
  end
  eq(w.store(), store, "nothing was changed")
  fake.press("F12")
  w.step(3, 0)
  ok(w.click("Leave the stage"), "pressed")
  eq(state().rally, "run", "it asks first")
  ok(w.click("Sure? Press again"), "left")
  w.step(3, 0)
  eq(state().rally, "idle", "over")
  w.home()
  ok(w.label("Cars >"), "the whole menu again")
end)

test("in a stage only the shift buttons, the clutch and the game's own handbrake work: no gears switched, no " ..
  "engine off by hand; the cameras go on", function()
  local w = car({clutch = true, key_toggle = '"J"', key_view = '"K"', ignition = true, starter_sound = false})
  local function tryAll()
    for _, last in ipairs({"rs", "lb"}) do
      fake.pad_state.rb = true
      w.step(5, 0)
      fake.pad_state[last] = true
      w.step(5, 0)
      fake.pad_state[last] = false
      w.step(3, 0)
      fake.pad_state.rb = false
      w.step(10, 0)
    end
    fake.press("J")
    w.step(3, 0)
    fake.press("K")
    w.step(3, 0)
  end
  local function switched(what)
    local n = 0
    for _, l in ipairs(fake.logs) do if tostring(l):find(what .. " switched", 1, true) then n = n + 1 end end
    return n
  end
  start(w, "Time attack", "Strip Mine")
  w.stage("ac-strip-mine")
  lights(w)
  tryAll()
  eq(switched("were"), 0, "the gears were not switched")
  eq(switched("was"), 2, "the camera was, by its buttons and by its key")
  -- standing, pedals out: the stick a full circle
  w.stopCar()
  w.step(60, 0)
  for a = 0, 400, 8 do
    fake.pad_state.lx, fake.pad_state.ly = math.cos(math.rad(a)), math.sin(math.rad(a))
    w.step(1, 0)
  end
  fake.pad_state.lx, fake.pad_state.ly = 0, 0
  w.step(10, 0)
  ok(w.st.engine and not state().keyOff, "the engine runs on")
  -- what does work
  w.follow(20, function(at) return at > 100 end)
  local function press(b)
    fake.pad_state[b] = true
    w.follow(20, function() return true end)
    fake.pad_state[b] = false
    w.follow(20, function(at) return at end)
  end
  local gear = state().gear
  press("b")
  eq(state().gear, gear + 1, "Circle: up")
  press("x")
  eq(state().gear, gear, "Square: down")
  fake.pad_state.lb = true
  local at0
  w.follow(8, function(at) at0 = at0 or at return at > at0 + 5 end, 0, 0)
  ok(sees("CLUTCH"), "L1: the clutch")
  fake.pad_state.lb = false
  eq(w.st.hide & (1 << 10), 0, "R1 is the game's")
  -- the stage left: all of it is back
  fake.press("F12")
  w.step(3, 0)
  w.click("Leave the stage")
  w.click("Sure? Press again")
  w.home()
  fake.press("F12")
  w.step(10, 0)
  tryAll()
  eq(switched("were"), 2, "the gears' button and key")
  eq(switched("was"), 4, "the cameras' too")
end)

test("on the way to a stage's start nothing is locked yet", function()
  local w = car({rally_drive_attack = true})
  local line = w.stage("ac-strip-mine").line
  w.car.pos = {x = line[1] + 60, y = line[2] + 60, z = line[3]}
  w.step(3, 0)
  start(w, "Time attack", "Strip Mine")
  eq(state().rally, "travel", "driving there")
  fake.press("F12")
  w.step(3, 0)
  ok(w.label("Put me on the start line") and w.home() and w.label("Cars >"), "the whole menu")
end)

test("the stage's weather is given back: left, reloaded, or failed", function()
  for _, how in ipairs({"leave", "reload", "fail"}) do
    fake.reset()
    local w = car({rally_weather_attack = '"rain"'})
    start(w, "Time attack", "Strip Mine")
    ok(w.st.weather ~= nil and w.st.weather ~= 77, how .. ": rain")
    lights(w)
    if how == "leave" then
      fake.press("F12") w.step(3, 0) w.click("Leave the stage") w.click("Sure? Press again")
    elseif how == "reload" then
      fake.reload()
    else
      fake.natives["ENTITY::GET_ENTITY_COORDS"] = function() return nil end
    end
    w.step(5, 0)
    eq(w.st.weather, 77, how .. ": as it was")
    ok((w.st.weatherFree or 0) > 0, how .. ": and let go")
  end
end)

test("a page of the rally side that fails: that side stops and says so, the menu and the car go on", function()
  local h = assert(io.open("mod/rally.lua", "rb"))
  local text, n = h:read("a"):gsub('if ui%.sure%("leave"', 'if vh.broken then error("a broken row") end %0')
  h:close()
  eq(n, 1, "the row to break")
  fake.files["rally.lua"] = text
  local w = car({rally_weather_attack = '"rain"'})
  start(w, "Time attack", "Strip Mine")
  lights(w)
  fake.files["courses.lua"] = nil
  fake.press("F12")
  w.step(3, 0)
  fake.mod_vh.broken = true
  w.step(2, 0)
  fake.mod_vh.broken = nil
  w.step(3, 0)
  ok(logged("the rally side stopped after an error"), "said")
  ok(w.menuUp() and w.label("Cars >") and not w.label("Rally >"), "the menu, without its page")
  eq(w.st.weather, 77, "its weather given back")
  fake.press("F12")
  w.step(60, 1)
  ok(state().gear and w.st.speed > 3 and state().rally == nil, "the car drives on in manual")
end)

test("a rally from the championship: stage one, its result, the next, and given up", function()
  local w = car({rally_drive_rally = false})
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", "Championship >"), "the championship")
  ok(w.click("Redshaw's Hill Rally"), "a rally")
  ok(w.click("Start"), "start")
  w.stage("ac-strip-mine")
  lights(w)
  ok(sees("SS1"), "the first stage")
  w.follow(60, function() return state().rally ~= "run" end)
  w.stopCar()
  w.step(90, 0)
  ok(w.menuUp() and sees("Next: SS2"), "the menu has the next stage on top")
  ok(w.click("Standings >") and sees("After SS1 of 4"), "the standings")
  ok(w.store():find("rally_on", 1, true), "kept for next time")
  w.key("ESCAPE")
  w.step(3, 0)
  ok(w.label("Abandon the rally"), "back to the rally's page")
  w.click("Abandon the rally")
  w.click("Sure? Press again")
  ok(not w.store():find("rally_on", 1, true), "gone")
end)

test("a stage of your own: saved as a .txt, so the mod isn't loaded again in the middle of a drive", function()
  local w = car()
  w.stage("ac-mountainside")
  w.follow(20, function() return true end)
  w.st.speed = 0
  w.step(5, 0)
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", "Record your own stage >"), "the page")
  ok(w.click("Custom 1"), "a slot")
  w.follow(20, function(at) return at > 900 end)
  fake.pad_state.rb, fake.pad_state.ls = true, true
  w.follow(20, function() return state().rally == "idle" end)
  fake.pad_state.rb, fake.pad_state.ls = false, false
  for f in pairs(fake.files) do ok(not f:find("custom%-%d+%.lua"), "no .lua written: " .. f) end
  ok(fake.files["stage-custom-1.txt"], "saved")
  fake.press("F12")
  w.step(3, 0)
  w.go("Rally >", "Time attack >")
  ok(sees("Custom 1"), "and it is on the list at once")
end)

-- where the pieces of the display lie, by the boxes under their words
local function boxOf(word, wide)
  local e = sees(word)
  if not e then return nil end
  return {x = e.x, y = e.y, r = e.x + (wide or 0.1)}
end

test("on the screen together: the clock, the notes, the gear panel, a note of the mod's and the menu", function()
  local w = car()
  start(w, "Time attack", "Strip Mine")
  w.stage("ac-strip-mine")
  lights(w)
  w.follow(25, function(at) return at > 150 end)
  local clock, panel = boxOf("Strip Mine"), w.text(function(d) return d.text:sub(1, 1) == "/" end)
  ok(clock and panel and clock.y < 0.2 and panel.y > 0.75, "the clock at the top, the gears at the bottom")
  -- a line of the mod's own, while the notes are up, stands under them
  fake.event("vicerally:state", "{}")
  w.follow(25, function(at) return at > 175 end)
  local said = sees("Vice Rally is built into")
  ok(said and math.abs(said.y - 0.36) < 0.02, "under the notes")
  -- the menu lies where the clock is: the clock waits
  fake.press("F12")
  w.step(3, 0)
  local n = 0
  for _, e in ipairs(drawn()) do if e.d.text == "Strip Mine" and e.x < 0.3 and e.y < 0.05 then n = n + 1 end end
  eq(n, 0, "no clock under the menu")
  ok(#fake.text_styles < 90, "letter styles made: " .. #fake.text_styles .. " of the 256 all mods share")
end)

test("the pages of the rally side fit the window, and every row says what it does", function()
  local w = car()
  fake.press("F12")
  w.step(3, 0)
  local function look(name)
    local first, n = w.hot(), 0
    repeat
      local foot = w.foot()
      ok(foot and #foot >= 6 or w.hot() == nil, name .. ", " .. (w.hot() or "no row") .. ": no line: " .. tostring(foot))
      for _, d in ipairs(w.texts()) do
        if d.font and d.font >= 64 then
          ok(d.y + d.size <= 0.85, name .. ": too low: " .. d.text)
          ok(not d.text:find("%.%.$"), name .. ": cut short: " .. d.text)
        end
      end
      w.key("DOWN")
      n = n + 1
    until w.hot() == first or n > 40
    ok(n <= 40, name .. ": rows: " .. n)
  end
  local pages = {{}, {"Stage >"}, {"Time attack >"}, {"Championship >"}, {"Record your own stage >"},
    {"Rally settings >"}, {"Rally settings >", "Pace notes and voice >"}, {"Rally settings >", "Race rules >"}, {"Help >"}, {"Stage >", "Strip Mine"}, {"Championship >", "The season"},
    {"Championship >", "Animal Crackers Rally"}}
  for _, way in ipairs(pages) do
    ok(w.go("Rally >", table.unpack(way)), "to " .. (way[#way] or "Rally"))
    look(way[#way] or "Rally")
  end
end)

test("with no stage on the rally side asks nothing of the game and draws nothing", function()
  local w = car()
  local with = #w.calls(0)
  fake.reset()
  fake.files["rally.lua"] = "return {frame = function() end, stop = function() end}"
  w = car()
  eq(with, #w.calls(0), "the same calls as without it")
end)

test("a stage recorded with Vice Rally itself: its .lua file, copied over, is on the list", function()
  D.straight(90, 0)
  local road = fake.files["stage-custom-1.txt"]
  fake.reset()
  fake.files["stage-custom-1.lua"] = road
  local w = car()
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", "Stage >") and w.seek("Straight"), "listed")
end)

test("as it is shipped: R1 + D-pad up opens the menu, R1 + D-pad right is left to ViceMenu", function()
  D.files()
  local w = D.on(C.sim({config = C.SHIPPED}))
  fake.enter(w.car)
  w.step(40, 0)
  local function both(arrow)
    fake.pad_state = fake.pad_state or {}
    fake.pad_state.rb = true
    w.step(5, 0)
    fake.pad_state[arrow] = true
    w.step(45, 0)
    fake.pad_state.rb, fake.pad_state[arrow] = false, false
    w.step(5, 0)
  end
  both("right")
  ok(not w.menuUp(), "not on the right")
  both("up")
  ok(w.menuUp(), "opened")
  both("up")
  ok(not w.menuUp(), "and shut")
end)

test("the co-driver's voice that comes with the mod speaks the notes of a stage", function()
  local h = assert(io.open("voice/voice.lua", "rb"))
  local text = h:read("a")
  h:close()
  local lengths = load(text)().lengths
  fake.files["voice.lua"] = text
  for name in pairs(lengths) do fake.files["v-" .. name .. ".wav"] = "clip" end
  local w = car()
  ok(logged("the co-driver has 115 clips"), "they are all found")
  -- the clips play for as long as they are, from the first note at the lights on
  local said, since, corners, most = 0, {}, 0, 0
  local step = w.step
  function w.step(n, ...)
    for _ = 1, n or 1 do
      step(1, ...)
      local on = 0
      for id, s in pairs(fake.sounds) do
        local name = s.file:match("^v%-(.+)%.wav$")
        if name then
          on = on + 1
          if not since[id] then
            since[id], said = fake.now, said + 1
            if name:find("^%w+%-left$") or name:find("^%w+%-right$") then corners = corners + 1 end
          elseif fake.now - since[id] >= lengths[name] then fake.sounds[id] = nil end
        end
      end
      most = math.max(most, on)
    end
  end
  start(w, "Time attack", "Mountainside")
  w.stage("ac-mountainside")
  lights(w)
  w.follow(28, function() return state().rally ~= "run" end)
  eq(state().rally, "done", "the finish")
  ok(said > 20 and corners > 5, "the notes are spoken: " .. said .. " clips, " .. corners .. " corners")
  eq(most, 1, "one at a time")
end)

test("the headset sound is switched in the menu, and heard at once", function()
  local h = assert(io.open("voice/voice.lua", "rb"))
  local text = h:read("a")
  h:close()
  fake.files["voice.lua"] = text
  for name in pairs(load(text)().lengths) do
    fake.files["v-" .. name .. ".wav"], fake.files["h-" .. name .. ".wav"] = "clip", "clip"
  end
  local w = car()
  -- the kinds of clip that play in the next n frames, each clip over after half a second
  local function heard(n, each)
    local kinds, since = {}, {}
    for _ = 1, n do
      if each then each() else w.step(1, 0) end
      for id, s in pairs(fake.sounds) do
        local kind = s.file:match("^([vh])%-.+%.wav$")
        if kind then
          if not since[id] then since[id] = fake.now kinds[kind] = (kinds[kind] or 0) + 1
          elseif fake.now - since[id] > 500 then fake.sounds[id] = nil end
        end
      end
    end
    return kinds
  end
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", "Rally settings >", "Pace notes and voice >"), "to the settings")
  ok(w.click("Headset sound"), "on")
  local k = heard(200)
  ok(k.h == 4 and not k.v, "a few words through the headset")
  ok(w.click("Headset sound"), "off")
  k = heard(200)
  ok(k.v == 4 and not k.h, "and the same words as recorded")
  ok(w.click("Co-driver's voice"), "the voice off")
  w.step(3, 0)
  ok(not w.label("Headset sound"), "and there is nothing to switch")
  w.click("Co-driver's voice")
  w.step(3, 0)
  w.click("Headset sound")
  heard(200)
  ok(w.store():find("rally_voice_headset", 1, true), "it is kept")
  fake.press("F12")
  w.step(3, 0)
  start(w, "Time attack", "Mountainside")
  w.stage("ac-mountainside")
  lights(w)
  local n = 0
  local function drive() n = n + 1 w.follow(28, function() return true end) w.step(1) end
  k = heard(600, drive)
  ok((k.h or 0) > 3 and not k.v, "a stage's notes through the headset")
  -- and from the stage's own page: no words are said that could be a corner's
  w.stopCar()
  heard(400)
  fake.press("F12")
  w.step(3, 0)
  ok(w.click("Headset sound"), "on the stage's page")
  k = heard(60)
  ok(not (k.h or k.v), "nothing is said")
  eq(state().rally, "run", "and the stage goes on")
end)

test("a voice without headset clips has no headset switch", function()
  fake.files["voice.lua"] = 'return {ext = "wav", clips = {"left"}}'
  fake.files["v-left.wav"] = "clip"
  local w = car()
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", "Rally settings >", "Pace notes and voice >"), "to the settings")
  ok(w.label("Co-driver's voice") and not w.label("Headset sound"), "only the voice's own")
end)
