-- The one menu: short, a page for each thing, and nothing on a page that isn't its own.
local C = dofile("tests/support/carsim.lua")
local B = dofile("tests/support/bikesim.lua")

local function label(s)
  for _, d in ipairs(fake.draws) do
    if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return d end
  end
end
local function has(s)
  for _, d in ipairs(fake.draws) do if type(d.text) == "string" and d.text:find(s, 1, true) then return true end end
  return false
end
-- the rows of the page that is up, from the top (the texts at the window's left edge)
local function page()
  local t, left = {}, nil
  for _, d in ipairs(fake.draws) do
    if d.kind == "text" and (d.align or 0) == 0 and d.x < 0.2 then
      left = left or d.x
      if math.abs(d.x - left) < 0.02 then t[#t + 1] = d.text end
    end
  end
  return t
end
local function open(config, more)
  local w = C.sim({config = config or C.CONFIG, store = more})
  fake.enter(w.car)
  w.step(30, 1)
  fake.press("F12")
  w.step(3, 1)
  return w
end
-- every page, by the way to it, with everything on that opens one
local ALL = {{}, {"Cars >"}, {"Cars >", "Gear settings >"}, {"Cars >", "Brakes and drifting >"}, {"Bikes >"},
  {"Bikes >", "Wheelie help >"}, {"Camera >"}, {"Camera >", "In-car view settings >"},
  {"Camera >", "In-car view settings >", "Following >"}, {"Camera >", "In-car view settings >", "Head and position >"},
  {"Screen and rumble >"}, {"Cars >", "Key settings >"}, {"Buttons >"}, {"Buttons >", "Keyboard >"}}

test("the first page: what he is in, the places to go, and no more", function()
  open()
  local want = {"ViceUnleashed (everything)", "Car: banshee", "Cars >", "Bikes >", "Rally >", "Camera >",
    "Screen and rumble >", "Buttons >",
    "Reset all settings", "Close (Circle)"}
  local got = page()
  for i, s in ipairs(want) do eq(got[i], s, "row " .. i) end
  ok(#got <= #want + 1, "and the line at the foot: " .. #got)
end)

test("what belongs to a car is only on the Cars page, what belongs to a bike only on the Bikes page", function()
  local w = open()
  w.go("Cars >")
  for _, s in ipairs({"Turn the key to start", "Manual gears", "Race mode"}) do ok(label(s), "cars: " .. s) end
  for _, s in ipairs({"Kick", "heelie", "hop", "Hop"}) do ok(not has(s), "cars: no " .. s) end
  w.go("Bikes >")
  for _, s in ipairs({"Kick to start", "Manual gears", "Wheelies and stoppies", "Bunny hop"}) do
    ok(label(s), "bikes: " .. s)
  end
  for _, s in ipairs({"key", "Race", "rift", "amera"}) do ok(not has(s), "bikes: no " .. s) end
end)

test("the same switch on the two pages is two switches: a car's gears and a bike's", function()
  local w = open(C.with({kickstart = true}))
  w.go("Bikes >")
  ok(w.click("Kick to start"), "the kick off")
  w.go("Bikes >")
  fake.mouse_state = nil
  w.key("DOWN")  -- (the cursor is on the first row)
  w.key("RETURN")
  ok(w.store():find('"manual_bikes":false', 1, true) and not w.store():find("manual_cars", 1, true), w.store())
  ok(w.store():find('"kickstart":false', 1, true) and not w.store():find("ignition", 1, true), "the key's is its own")
  fake.press("F12")
  w.step(3, 1)
  ok(w.gear(), "the car is still in manual")
end)

test("looking through every page changes nothing, every page fits the screen, and every row says what it does", function()
  local w = open(C.with({cam_inside = true, clutch = true, ignition = true}))
  for _, way in ipairs(ALL) do
    ok(w.go(table.unpack(way)), "to " .. (way[#way] or "the first page"))
    local low = 0
    for _, d in ipairs(fake.draws) do
      if d.kind == "rect" and d.x < 0.1 and d.w > 0.2 then low = math.max(low, d.y + d.h) end
    end
    ok(low > 0.1 and low <= 0.75, (way[#way] or "first") .. " ends at " .. low)
    -- down through its rows with the keys: each one the cursor is on has a line at the foot
    w.key("UP", 1)
    local rows = page()
    for i = 1, #rows do
      w.key("DOWN")
      local t = page()
      local foot = t[#t]
      ok(foot and #foot >= 6 and foot ~= "Back" and foot ~= "Close (F12)", (way[#way] or "first") .. ", " .. i ..
        " down: \"" .. tostring(foot) .. "\"")
      ok(#foot <= 54, "short enough for the window: " .. foot)
    end
  end
  eq(w.store(), "", "nothing kept")
end)

test("Back, Escape and Circle's way out: the cursor is on the row that led there", function()
  local w = open()
  fake.mouse_state = nil
  local function foot() local t = page() return t[#t] end
  w.key("DOWN", 2)
  eq(foot(), "The kickstart, gears, wheelies, the bunny hop", "on Bikes")
  w.key("RETURN")
  w.step(2, 1)
  ok(label("BIKES"), "in")
  eq(foot(), "Hold the throttle: left stick up, then down", "the cursor on its first row")
  w.key("ESCAPE")
  w.step(3, 1)
  eq(foot(), "The kickstart, gears, wheelies, the bunny hop", "out: on Bikes again")
  w.key("DOWN", 2)
  eq(foot(), "The game's own, the drift camera or in-car", "and it goes on from there")
end)

test("the camera is one row: two of them can't be on at once", function()
  local w = open()
  w.go("Camera >")
  ok(label("Camera: Game's own"), "as it comes")
  w.key("RIGHT")
  ok(label("Camera: Drift camera") and label("Drift camera settings >"), "one step right, and its settings")
  w.step(60, 1)
  ok(w.camOn(), "it is there")
  w.key("RIGHT")
  ok(label("Camera: In-car view") and label("In-car view settings >"), "the next")
  ok(w.store():find('"drift_cam":false', 1, true) and w.store():find('"cam_inside":true', 1, true), w.store())
  w.key("RIGHT")
  ok(label("Camera: In-car view"), "no further")
  w.key("LEFT", 2)
  ok(label("Camera: Game's own") and not has("settings >"), "and back")
end)

test("the line at the top says what the vehicle is taken for and why its engine is off", function()
  local w = C.sim({config = C.with({ignition = true, kickstart = true})})
  fake.pad_state = {lx = 0, ly = 0}
  fake.press("F12")
  w.step(3, 0)
  ok(label("On foot: get in a car or on a bike"), "on foot")
  fake.press("F12")
  w.step(3, 0)
  fake.enter(w.car)
  w.step(5, 0)
  fake.press("F12")
  w.step(3, 0)
  ok(label("Car: banshee, engine off: turn the key"), "a car")
  fake.reset()
  w = B.sim({config = B.BOTH})
  fake.enter(nil)
  w.step(3)
  w.press("y", 3)
  fake.enter(w.bike)
  w.step(3)
  fake.press("F12")
  w.step(3)
  ok(label("Motorbike: akuma, engine off: kick it over"), "a bike")
end)

test("Reset asks once, then puts everything back, on both sides at once", function()
  local w = open(nil, '{"menu":{"gears":4,"units":"mph","hop":false,"wheelie_difficulty":9}}')
  ok(w.click("Reset all settings"), "pressed")
  ok(label("Sure? Press again") and w.store():find('"gears":4', 1, true), "asked; nothing lost yet")
  ok(w.click("Sure? Press again"), "pressed again")
  ok(not w.store():find('"menu"', 1, true), w.store())
  ok(fake.noted("every setting is back at its default"), "said")
  fake.press("F12")
  w.step(5, 1)
  ok(w.label("/6"), "six gears again")
end)

test("the pad's buttons, held, open it and close it, and closing it so moves no setting", function()
  local w = C.sim()
  fake.enter(w.car)
  w.step(30, 1)
  fake.pad_state.rb = true
  w.step(3, 1)
  fake.pad_state.right = true
  w.step(35, 1)
  ok(w.menuUp(), "open")
  fake.pad_state.rb, fake.pad_state.right = false, false
  w.step(3, 1)
  w.go("Screen and rumble >")
  w.step(3, 1)
  ok(label("Gear panel: Sunset"), "the cursor on a slider")
  fake.pad_state.right = true
  w.step(2, 1)
  fake.pad_state.rb = true
  w.step(35, 1)
  ok(not w.menuUp(), "shut")
  fake.pad_state.rb, fake.pad_state.right = false, false
  w.step(3, 1)
  ok(not w.store():find('"panel_style":2', 1, true), "the slider is as it was: " .. w.store())
end)

test("the settings of the two old mods under their new names: each has its own", function()
  local w = C.sim({config = C.with({gear_panel = false, balance_dial = true, panel_scale = 0.7, dial_scale = 1.4})})
  w.step(2)
  ok(not w.logged("unknown setting"), "all known")
  fake.enter(w.car)
  w.step(30, 1)
  eq(#fake.draws, 0, "the gear panel off")
end)

test("config.lua has a line for every setting, and settings.lua the same starting value", function()
  local t = assert(load(B.BOTH))()
  fake.files["rally.lua"] = [[
    local SET = require("settings")
    for k, v in pairs(SET.DEFAULTS) do
      vh.log("default " .. k .. " = " .. (type(v) == "table" and "table" or tostring(v)))
    end
    return {frame = function() end, stop = function() end}
  ]]
  C.sim()
  local n = 0
  for _, l in ipairs(fake.logs) do
    local k, v = tostring(l):match("default ([%w_]+) = (.*)")
    if k and k ~= "balance_assist" and k ~= "balance_difficulty" then  -- (under wheelie_difficulty: said there)
      n = n + 1
      ok(t[k] ~= nil, "config.lua has no " .. k)
      local mine = type(t[k]) == "table" and "table" or tostring(t[k])
      ok(mine == v or tonumber(mine) and tonumber(mine) == tonumber(v), k .. ": " .. mine .. " and " .. v)
    end
  end
  ok(n > 90, "looked at " .. n)
end)
