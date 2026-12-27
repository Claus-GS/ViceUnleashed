-- A stage's conditions (the time of day, the road by itself, rally_world.lua) and the camera's row on its page.
local C = dofile("tests/support/carsim.lua")
local D = dofile("tests/support/drive.lua")
package.path = "mod/?.lua;" .. package.path

local function state() return fake.mod_vh.exports.state() end
local function logged(s)
  for _, l in ipairs(fake.logs) do if tostring(l):find(s, 1, true) then return true end end
  return false
end
local function car(changes)
  D.files()
  local w = D.on(C.sim({config = C.with(changes or {})}))
  fake.enter(w.car)
  w.step(40, 0)
  return w
end
local function start(w, name)
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", "Time attack >") and w.click(name) and w.click("Start"), "started")
  w.step(3, 0)
end
local function lights(w)
  local n = 0
  while state().rally ~= "run" and n < 60 * 20 do w.step(1, 0) n = n + 1 end
  eq(state().rally, "run", "the lights went out")
end
local function clock(w) return w.st.hour * 60 + w.st.minute end

test("the camera is changed on a stage's own page, and the run goes on", function()
  local w = car()
  start(w, "Strip Mine")
  w.stage("ac-strip-mine")
  lights(w)
  fake.press("F12")
  w.step(3, 0)
  local before = w.store()
  ok(w.click("Camera"), "the row: " .. table.concat(w.rows(), "|"))
  w.step(3, 0)
  ok(w.store() ~= before and w.store():find("drift_cam", 1, true), "kept: " .. w.store())
  eq(state().rally, "run", "still running")
end)

test("time of day and road: the clock held, the rain gone at the green light, all of it given back", function()
  for _, how in ipairs({"leave", "reload"}) do
    fake.reset()
    local w = car({rally_time_attack = '"night"', rally_road_attack = '"wet"', rally_weather_attack = '"sunny"'})
    start(w, "Strip Mine")
    eq(clock(w), 23 * 60 + 30, how .. ": night")
    eq(w.st.clockHeld, true, how .. ": the clock stands")
    eq(w.st.rainSet, 1.0, how .. ": rain, to wet the road")
    w.stage("ac-strip-mine")
    lights(w)
    ok(w.st.rainSet < 0, how .. ": the rain is the weather's own again")
    w.st.minute = 31
    w.follow(15, function(at) return at > 40 end)
    eq(w.st.minute, 30, how .. ": a clock that runs on is put back")
    if how == "leave" then
      fake.press("F12") w.step(3, 0) w.click("Leave the stage") w.click("Sure? Press again")
    else
      fake.reload()
    end
    w.step(5, 0)
    eq(clock(w), 13 * 60 + 37, how .. ": the time as it was")
    eq(w.st.clockHeld, false, how .. ": and running")
    eq(w.st.weather, 77, how .. ": the weather too")
  end
end)

test("left before the lights: the rain that wets the road is stopped too", function()
  local w = car({rally_road_attack = '"soaked"', rally_weather_attack = '"clear"'})
  start(w, "Strip Mine")
  eq(w.st.rainSet, 1.0, "it rains")
  fake.press("F12") w.step(3, 0) w.click("Leave the stage") w.click("Sure? Press again")
  w.step(3, 0)
  ok(w.st.rainSet < 0 and state().rally == "idle", "stopped")
end)

test("which roads make rain, under which sky", function()
  -- the road, the sky, the rain made for it
  for _, c in ipairs({{"keep", "sunny"}, {"dry", "rain"}, {"soaked", "rain"}, {"damp", "clear", 0.3}, {"keep", "keep"}}) do
    fake.reset()
    local w = car({rally_road_attack = '"' .. c[1] .. '"', rally_weather_attack = '"' .. c[2] .. '"'})
    start(w, "Strip Mine")
    local what = c[1] .. " under " .. c[2]
    eq(w.st.rainSet, c[3], what .. ": rain")
    eq(w.st.hour, nil, what .. ": the clock isn't touched")
    w.stage("ac-strip-mine")
    lights(w)
    fake.press("F12") w.step(3, 0)
    ok(w.click("Leave the stage") and w.click("Sure? Press again"), "left")
    eq(w.st.clockHeld, nil, what .. ": nor stopped")
  end
end)

test("a wet road's time is a record of its own, and the log says what the grip did", function()
  local w = car({rally_road_attack = '"wet"'})
  start(w, "Mountainside")
  w.stage("ac-mountainside")
  lights(w)
  w.follow(28, function() return state().rally ~= "run" end)
  eq(state().rally, "done", "the finish")
  ok(w.store():find("ac-mountainside~wet", 1, true), "under the road's key")
  local side
  for _, l in ipairs(fake.logs) do side = side or tostring(l):match("road wet: at most ([%d.]+) m/s2 in corners") end
  ok(tonumber(side) and tonumber(side) > 2, "in the log: " .. tostring(side))
  ok(not logged("failed") and not logged("can't be changed"), "and no call the game doesn't have")
end)

test("the grip: the tyres' hold comes to the road's share, in corners and under braking, and nothing else", function()
  car()
  local was = vh
  vh = fake.mod_vh
  package.loaded.core = {TAG = "test"}
  package.loaded.rally_sums, package.loaded.rally_world = nil, nil
  local world, rally = require("rally_world"), require("rally_sums")
  local v, pushes, most
  fake.natives["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] = function(_, _, p)
    v.x, v.y, pushes = v.x + p.x, v.y + p.y, pushes + 1
    most = math.max(most, math.sqrt(p.x * p.x + p.y * p.y))
  end
  -- a body at SPEED that its tyres pull SIDE to the right and ON forwards (m/s2): what is left of both
  local function run(road, kind, dt, frames, speed, side, on)
    v, pushes, most = {x = 0, y = speed}, 0, 0
    local g = world.grip(rally.ROAD_BY_ID[road], kind)
    local turned, lost, n, x, y = 0, 0, 0, 3000, -5000
    local function low(a) return string.unpack("f", string.pack("f", a)) end  -- (as exact as the game's)
    for i = 1, frames do
      local s, h = math.sqrt(v.x * v.x + v.y * v.y), math.atan(v.x, v.y)
      local ux, uy = v.x / s, v.y / s
      v.x, v.y = v.x + (side * uy + on * ux) * dt / 1000, v.y + (on * uy - side * ux) * dt / 1000
      x, y = x + v.x * dt / 1000, y + v.y * dt / 1000
      world.gripTick(g, fake.player_vehicle, dt, low(x), low(y), low(math.sqrt(v.x * v.x + v.y * v.y)))
      if i > frames / 2 then
        local d = math.atan(v.x, v.y) - h
        if d < -math.pi then d = d + 2 * math.pi end
        turned = turned + d * s * 1000 / dt
        lost, n = lost + (s - math.sqrt(v.x * v.x + v.y * v.y)) * 1000 / dt, n + 1
      end
    end
    return turned / n, lost / n
  end
  for _, dt in ipairs({7, 16, 33}) do
    for _, road in ipairs({"damp", "wet", "soaked"}) do
      local want, what = rally.ROAD_BY_ID[road].grip, road .. ", " .. dt .. " ms: "
      local side = run(road, "car", dt, 120, 25, 8, 0) / 8
      ok(math.abs(side - want) < 0.03, what .. side .. " of the turn, not " .. want)
      local _, lost = run(road, "car", dt, 2000 // dt, 40, 0, -8)
      ok(lost / 8 > want - 0.02 and lost / 8 < want + 0.09, what .. lost / 8 .. " of the braking")
      local bike = run(road, "motorbike", dt, 120, 25, 8, 0) / 8
      ok(bike > side + 0.02 and bike < 1, what .. "a bike keeps more")
      for _, c in ipairs({{25, 0, 0}, {25, 0, 5}, {25, 0, -1}, {1.5, 1, 0}}) do
        run(road, "car", dt, 40, table.unpack(c))
        ok(most < 0.002, what .. most .. ": straight on, gathering speed, coasting, crawling: nothing")
      end
      run(road, "car", dt, 40, 25, 300, 0)
      eq(pushes, 0, what .. "a hit isn't a tyre")
    end
  end
  eq(world.grip(rally.ROAD_BY_ID.dry, "car"), nil, "a dry road takes nothing")
  eq(world.grip(rally.ROAD_BY_ID.keep, "car"), nil, "nor one as it is")
  vh = was
end)

test("the sums of the conditions: the road by itself, the rally's day and its roads", function()
  local rally = dofile("mod/rally_sums.lua")
  eq(rally.slow("rain", "keep", "keep"), 1.08, "the weather with its road, as before")
  eq(rally.slow("keep", "keep", "keep", true), 1.08, "the game's own rain")
  eq(rally.slow("keep", "keep", "keep", false), 1, "nothing")
  eq(rally.slow(nil, nil, nil), 1, "a rally saved by an older version")
  ok(rally.slow("rain", "dry", "keep") < rally.slow("clear", "wet", "keep"), "a dry road in the rain is the quicker")
  ok(rally.slow("rain", "soaked", "night") > rally.slow("rain", "soaked", "noon"), "the dark")
  for n = 1, 9 do
    local day, roads, again = rally.day(n), rally.roads(1234, n), rally.roads(1234, n)
    for i = 1, n do
      ok(rally.TIME_BY_ID[day[i]].h and rally.ROAD_BY_ID[roads[i]].key, "known ones")
      eq(roads[i], again[i], "the same again")
    end
    eq(day[n + 1], nil, "one for each")
    if n > 1 then eq(day[1], "morning", "from the morning") eq(day[n], "night", "to the night") end
  end
end)

test("a rally keeps each stage's time of day and road, and the clock is given back when it is given up", function()
  local w = car({rally_drive_rally = false, rally_time_rally = '"day"', rally_road_rally = '"random"'})
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Rally >", "Championship >", "Animal Crackers Rally") and w.click("Start"), "started")
  w.step(5, 0)
  eq(w.st.hour, 9, "the first stage in the morning")
  ok(w.store():find('"night"', 1, true), "the last at night")
  lights(w)
  fake.press("F12") w.step(3, 0)
  ok(w.click("Retire from this stage") and w.click("Sure? Press again"), "retired")
  w.step(3, 0)
  eq(w.st.clockHeld, false, "between the stages the clock runs")
  if not w.menuUp() then fake.press("F12") w.step(3, 0) end
  ok(w.go("Rally >", "This rally >"), "the rally's page")
  ok(w.click("Abandon the rally") and w.click("Sure? Press again"), "given up")
  w.step(3, 0)
  eq(clock(w), 13 * 60 + 37, "the time as it was")
end)
