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
local function open(config, more)
  local w = C.sim({config = config or C.CONFIG, store = more})
  fake.enter(w.car)
  w.step(30, 1)
  fake.press("F12")
  w.step(3, 1)
  return w
end
-- every page, by the way to it, with everything on that opens one
local ALL = {{}, {"Cars >"}, {"Cars >", "Gear settings >"}, {"Cars >", "Gear settings >", "Clutch and stalling >"},
  {"Cars >", "Brakes and drift >"}, {"Cars >", "Drag racing >"}, {"Cars >", "Starting the car >"},
  {"Bikes >"}, {"Bikes >", "Wheelie settings >"}, {"Aircraft >"}, {"Boats >"}, {"Boats >", "Airboats >"},
  {"Boats >", "Airboats >", "360 settings >"}, {"Boats >", "Motorboats >"}, {"Screen >"}, {"Options >"},
  {"Options >", "Buttons >"}, {"Options >", "Buttons >", "Keyboard >"}, {"Camera >"}, {"Camera >", "Car camera >"},
  {"Camera >", "Bike camera >"}, {"Camera >", "Boat camera >"}, {"Camera >", "Drag wheelie camera >"},
  {"Camera >", "Swing and field of view >"}, {"Camera >", "Aircraft camera >"},
  {"Camera >", "Aircraft camera >", "Cruise >"}, {"Camera >", "Aircraft camera >", "Landing and speed >"},
  {"Camera >", "Aircraft camera >", "Movement >"}}
local INSIDE = {{"Camera >", "Car camera >", "Following >"}, {"Camera >", "Car camera >", "Head and position >"}}

test("the first page: what he is in, the places to go and how each stands, and no more", function()
  local w = open()
  local got = table.concat(w.rows(), "|")
  ok(got:find("Car: banshee|Cars: Manual|Bikes: Manual|Camera: Game's own|Aircraft: Stunts on|Boats: Airboats|Rally: 8 stages|Screen: Sunset|Options|" ..
    "Drag racing, gears, brakes, drifting, the key", 1, true), got)
  eq(w.hot(), "Cars: Manual", "in a car the cursor is on Cars")
end)

test("in an airboat: the line at the top says so, and the cursor is on Boats", function()
  local w = C.sim({config = C.CONFIG, name = "airgator"})
  fake.enter(w.car)
  w.step(30, 1)
  fake.press("F12")
  w.step(3, 1)
  ok(table.concat(w.rows(), "|"):find("Airboat: airgator", 1, true), table.concat(w.rows(), "|"))
  eq(w.hot(), "Boats: Airboats")
end)

test("what belongs to a car is only on the Cars page, what belongs to a bike only on the Bikes page", function()
  local w = open()
  w.go("Cars >")
  for _, s in ipairs({"Starting the car", "Gears", "Race mode"}) do ok(label(s), "cars: " .. s) end
  -- (the one wheelie there is a car's own: Drag racing, seen as the page opens, with no scrolling)
  ok(label("Drag racing"), "cars: Drag racing in sight")
  for _, s in ipairs({"Kick", "Wheelies", "Wheelie s", "hop", "Hop"}) do ok(not has(s), "cars: no " .. s) end
  w.go("Bikes >")
  for _, s in ipairs({"Kick to start", "Gears", "Wheelies", "Bunny hop"}) do
    ok(w.seek(s), "bikes: " .. s)
  end
  for _, s in ipairs({"key", "Race", "rift", "amera"}) do ok(not has(s), "bikes: no " .. s) end
end)

test("the same switch on the two pages is two switches: a car's gears and a bike's", function()
  local w = open(C.with({kickstart = true}))
  w.go("Bikes >")
  ok(w.click("Kick to start"), "the kick off")
  w.go("Bikes >")
  fake.mouse_state = nil
  while not w.hot():find("^Gears") do w.key("DOWN") end
  w.key("RIGHT")
  ok(w.store():find('"manual_bikes":false', 1, true) and not w.store():find("manual_cars", 1, true), w.store())
  ok(w.store():find('"kickstart":false', 1, true) and not w.store():find("ignition", 1, true), "the key's is its own")
  fake.press("F12")
  w.step(3, 1)
  ok(w.gear(), "the car is still in manual")
end)

test("looking through every page changes nothing, every page fits the screen, and every row says what it does", function()
  local w = open(C.with({cam_inside = true, clutch = true, ignition = true, drag = true, boat = true, bike_view = 2, boat_view = 4}))
  local all = {table.unpack(ALL)}
  for _, way in ipairs(INSIDE) do all[#all + 1] = way end
  for _, way in ipairs(all) do
    ok(w.go(table.unpack(way)), "to " .. (way[#way] or "the first page"))
    -- down through its rows with the keys, once round: each one the cursor is on has a line at the foot
    local first, n = w.hot(), 0
    repeat
      local foot = w.foot()
      ok(foot and #foot >= 6, (way[#way] or "first") .. ", " .. tostring(w.hot()) .. ": " .. tostring(foot))
      for _, d in ipairs(fake.draws) do
        if d.kind == "text" and d.font >= 64 then
          ok(d.y + d.size <= 0.85, (way[#way] or "first") .. ": too low: " .. d.text)
          ok(not d.text:find("%.%.$"), (way[#way] or "first") .. ": cut short: " .. d.text)
        end
      end
      w.key("DOWN")
      n = n + 1
    until w.hot() == first or n > 30
    ok(n >= 2 and n <= 30, (way[#way] or "first") .. ": rows: " .. n)
  end
  eq(w.store(), "", "nothing kept")
end)

test("Back, Escape and Circle's way out: the cursor is on the row that led there", function()
  local w = open()
  fake.mouse_state = nil
  local foot = w.foot
  w.key("DOWN")
  eq(foot(), "Wheelies, the bunny hop, gears, the kick", "on Bikes")
  w.key("RETURN")
  w.step(2, 1)
  ok(label("Bikes") and label("Kick to start"), "in")
  eq(foot(), "You hold the balance yourself, on the dial", "the cursor on its first row")
  w.key("ESCAPE")
  w.step(3, 1)
  eq(foot(), "Wheelies, the bunny hop, gears, the kick", "out: on Bikes again")
  w.key("DOWN")
  eq(foot(), "Every camera, for cars, bikes, boats, aircraft", "and it goes on from there")
end)

test("the camera is one row: two of them can't be on at once", function()
  local w = open()
  w.go("Camera >", "Car camera >")
  ok(w.label("Camera: Game's own"), "as it comes")
  w.key("RIGHT")
  ok(w.label("Camera: Drift") and label("Fit to vehicle"), "one step right, and its settings")
  w.step(60, 1)
  ok(w.camOn(), "it is there")
  w.key("RIGHT")
  ok(w.label("Camera: In-car") and label("Preset"), "the next")
  ok(w.store():find('"drift_cam":false', 1, true) and w.store():find('"cam_inside":true', 1, true), w.store())
  w.key("RIGHT")
  ok(w.label("Camera: Game's own") and not label("Preset"), "and round")
  w.key("LEFT")
  ok(w.label("Camera: In-car"), "the other way")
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
  w.go("Screen >")
  w.step(3, 1)
  ok(w.hot() == "Dial: Sunset", "the cursor on a choice")
  fake.pad_state.right = true
  w.step(2, 1)
  fake.pad_state.rb = true
  w.step(35, 1)
  ok(not w.menuUp(), "shut")
  fake.pad_state.rb, fake.pad_state.right = false, false
  w.step(3, 1)
  ok(not w.store():find('"panel_style":2', 1, true), "the choice is as it was: " .. w.store())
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

test("as it is shipped, R1 and the up arrow: the game gets no up while R1 is held, so its phone never opens", function()
  local UP = 1 << 11
  local w = C.sim({config = C.SHIPPED})
  fake.pad_state = {}
  fake.enter(w.car)
  w.step(60, 0.5)
  eq(w.st.hide & UP, 0, "up alone is the game's")
  fake.pad_state.rb = true
  w.step(3, 0.5)
  ok(w.st.hide & UP ~= 0, "kept from it with R1 held, before the press")
  fake.pad_state.up = true
  for i = 1, 45 do
    w.step(1, 0.5)
    ok(w.st.hide & UP ~= 0, "held, frame " .. i)
    ok(#fake.draws > 0, "nothing is hidden for it, frame " .. i)
  end
  ok(w.menuUp(), "open")
  local on = w.hot()
  fake.pad_state.rb = false  -- (R1 let go first)
  w.step(5, 0.5)
  ok(w.st.hide & UP ~= 0, "up still held: still kept")
  fake.pad_state.up = false
  w.step(5, 0.5)
  eq(w.hot(), on, "and the cursor stayed where it was")
  fake.pad_state.rb = true
  w.step(3, 0.5)
  fake.pad_state.up = true
  w.step(45, 0.5)
  ok(not w.menuUp(), "shut the same way")
  fake.pad_state.up = false
  fake.pad_state.rb = false
  w.step(60, 0.5)
  eq(w.st.hide & UP, 0, "the arrow is the game's again")
end)

test("R1 and the up arrow at once, the arrow a little first: the plugin is told to wait for R1, and the menu opens", function()
  local UP, R1 = 1 << 11, 1 << 10
  local w = C.sim({config = C.SHIPPED})
  fake.pad_state = {}
  fake.enter(w.car)
  w.step(60, 0.5)
  eq(w.st.wait, UP, "a press of the arrow alone is held back a moment")
  eq(w.st.with, R1, "for R1 to come with it")
  fake.pad_state.up = true
  w.step(5, 0.5)
  eq(w.st.wait, UP, "while it is down as well")
  fake.pad_state.rb = true
  w.step(2, 0.5)
  ok(w.st.hide & UP ~= 0, "R1 there: the mod's")
  w.step(45, 0.5)
  ok(w.menuUp(), "open")
  eq(w.st.wait, 0, "nothing to wait for with the menu open")
  fake.pad_state.up, fake.pad_state.rb = false, false
  w.step(5, 0.5)
  fake.press("F12")
  w.step(60, 0.5)
  ok(not w.menuUp(), "shut")
  eq(w.st.wait, UP, "again")
  fake.phone_open = true
  w.step(3, 0.5)
  eq(w.st.wait, 0, "with the phone out its arrow is quick")
  fake.phone_open = false
  w.step(3, 0.5)
  eq(w.st.wait, UP, "put away")
end)

test("the up arrow alone is the phone: with the phone out R1 opens no menu over it", function()
  local w = C.sim({config = C.SHIPPED})
  fake.pad_state = {}
  fake.enter(w.car)
  w.step(60, 0.5)
  fake.pad_state.up = true
  w.step(10, 0.5)
  eq(w.st.hide & 1 << 11, 0, "the game has the arrow")
  fake.phone_open = true
  w.step(20, 0.5)
  fake.pad_state.rb = true
  for i = 1, 60 do
    w.step(1, 0.5)
    ok(not w.menuUp() and w.st.hide & 1 << 11 == 0, "the phone's, frame " .. i)
  end
end)

test("without its fonts, its pictures or rounded boxes the menu is there all the same, and every row works", function()
  local w = C.sim({config = C.CONFIG})
  fake.mod_vh.font = function() error("no fonts") end
  fake.mod_vh.texture = function() error("no pictures") end
  fake.enter(w.car)
  w.step(30, 1)
  fake.press("F12")
  w.step(3, 1)
  local seen = {}
  for _, d in ipairs(fake.draws) do
    if d.kind == "text" then seen[d.text] = d.font end
    ok(d.kind ~= "image", "no picture")
  end
  eq(seen.Cars, 1, "in the game's letters")
  ok(seen.Close and seen["Car: banshee"], "whole")
  w.key("DOWN", 2)
  w.key("RETURN")
  w.step(3, 1)
  w.key("RETURN")
  w.step(3, 1)
  w.key("RIGHT")
  ok(w.store():find('"drift_cam":true', 1, true), "worked: " .. w.store())
end)

test("Drag racing is a page of the Cars page: one switch, and the rest once it is on", function()
  local w = open()
  ok(w.go("Cars >", "Drag racing >"), "there, by its name")
  ok(label("Drag wheelies") and not label("Difficulty"), "off as it comes")
  w.click("Drag wheelies")
  for _, s in ipairs({"Difficulty", "Wheelie steering"}) do
    ok(w.seek(s), s)
  end
  ok(w.store():find('"drag":true', 1, true), w.store())
  w.go("Cars >", "Drag racing >")
  fake.mouse_state = nil
  ok(not label("Wheelie angle") and not label("umper"), "the car's lowest point sets the angle")
  w.key("DOWN", 1)
  w.key("RIGHT", 3)
  ok(w.label("Difficulty: 7"), "three up")
  ok(w.store():find('"drag_difficulty":7', 1, true), w.store())
end)

test("the wheelie angle on the Wheelie settings page is the bike's he is on, and a motorbike's in a car", function()
  for kind, key in pairs({motorbike = "balance_point", quad = "balance_point_quad", bicycle = "balance_point_bicycle",
    car = "balance_point"}) do
    fake.reset()
    local w = B.sim({kind = kind})
    w.step(5, 0)
    fake.press("F12")
    w.step(3, 0)
    ok(w.go("Bikes >", "Wheelie settings >"), kind .. ": the page")
    fake.mouse_state = nil
    local n = 0
    while not (w.hot() or ""):find("Wheelie angle", 1, true) and n < 20 do w.key("DOWN") n = n + 1 end
    ok(w.hot():find("Wheelie angle", 1, true), kind .. ": " .. tostring(w.hot()))
    w.key("RIGHT")
    local want = kind == "quad" and 31 or 33
    ok(w.store():find('"' .. key .. '":' .. want, 1, true), kind .. ": " .. w.store())
  end
end)

test("the automatic wheelie is picked on the Bikes page, and its settings leave out what it has no use for", function()
  local w = B.sim({})
  w.step(5, 0)
  fake.press("F12")
  w.step(3, 0)
  ok(w.go("Bikes >"), "the page")
  ok(w.has("You balance") and not w.has("With a dial"), "as it comes")
  fake.mouse_state = nil
  local n = 0
  while not (w.hot() or ""):find("Wheelies", 1, true) and n < 20 do w.key("DOWN") n = n + 1 end
  w.key("LEFT")
  ok(w.has("Automatic") and w.has("Hold the stick back: it balances itself"), "picked")
  ok(w.store():find('"wheelie_auto":true', 1, true), "kept")
  ok(w.click("Wheelie settings >"), "its settings")
  ok(w.has("Wheelie angle") and w.has("Wheelie steering"))
  for _, s in ipairs({"medium speed", "Wheelie speed", "Difficulty", "Flip over", "Wheelie start assist"}) do ok(not w.has(s), "no " .. s) end
end)

test("no page of settings has to be scrolled, whatever is switched on", function()
  local function look(config, ride)
    fake.reset()
    local w
    if ride then
      w = B.sim({config = config})
      w.step(5, 0)
    else
      w = C.sim({config = config})
      fake.enter(w.car)
      w.step(30, 1)
    end
    fake.press("F12")
    w.step(3, 1)
    local all = {table.unpack(ALL)}
    for _, way in ipairs(INSIDE) do all[#all + 1] = way end
    for _, way in ipairs(all) do
      -- (the keyboard's keys are a plain list; a page there is only with something on may not be there now)
      if way[#way] ~= "Keyboard >" and w.go(table.unpack(way)) then
        for _, d in ipairs(fake.draws) do
          ok((d.kind == "gradient" and d.from or d.color) ~= 0x8A4A80FF, (way[#way] or "the first page") .. " scrolls: " ..
            table.concat(w.rows(), "|"))
        end
      end
    end
  end
  look(C.with({cam_inside = true, clutch = true, ignition = true, drag = true, car_gears = false, lug = true}))
  look(C.with({drift_cam = true, clutch = true, ignition = true, drag = true, bike_view = 2, boat_view = 2}))
  look(B.BOTH, true)
end)

-- his word (Dec 31): "I don't like how so many things are repeated in so many different menus"
test("nothing is in two places: a page has one way to it, and all that is a camera's is under Camera", function()
  local w = open(C.with({drag = true, boat = true, drift_cam = true, bike_view = 2, boat_view = 2}))
  -- (a page's own Camera or Distance row is that camera's own; a setting all share stands once)
  local shared = {["Field of view"] = 0, ["Swing speed"] = 0, ["Avoid walls"] = 0, ["Smooth switching"] = 0,
    ["Bike camera"] = 0, ["Boat camera"] = 0, ["Car camera"] = 0, ["Aircraft camera"] = 0,
    ["Drag wheelie camera"] = 0}
  for _, way in ipairs(ALL) do
    ok(w.go(table.unpack(way)), "to " .. tostring(way[#way]))
    local title = way[#way] and way[#way]:sub(1, -3)
    for _, r in ipairs(w.rows()) do
      local name = r:gsub(": .*$", "")
      if shared[name] and name ~= title then shared[name] = shared[name] + 1 end
      if way[1] and way[1] ~= "Camera >" and way[1] ~= "Options >" then
        ok(not name:find("amera"), table.concat(way, " ") .. ": a camera's row: " .. r)
      end
    end
  end
  for name, n in pairs(shared) do eq(n, 1, name .. ": once") end
end)

test("Back from a camera's page is the Camera page, on its row", function()
  local w = open(C.with({drag = true}))
  for _, r in ipairs({"Car camera >", "Bike camera >", "Drag wheelie camera >", "Aircraft camera >"}) do
    ok(w.go("Camera >", r), r)
    w.key("ESCAPE")
    w.step(2, 1)
    ok(label("Smooth switching") and w.hot():find(r:sub(1, -3), 1, true), "on its row: " .. tostring(w.hot()))
  end
end)

-- his word (Jan 1): "I want the dial, and then I want score ... You know, just minimize it"
test("the Screen page is two rows: the dial, and the score of whatever he drives", function()
  local w = open()
  ok(w.go("Screen >"), "the page")
  for _, s in ipairs({"Balance dial", "Drift score", "Wheelie length", "Speed in", "Rumble"}) do
    ok(not label(s), "no row for " .. s)
  end
  w.key("LEFT")
  eq(w.hot(), "Dial: Off")
  ok(w.store():find('"gear_panel":false', 1, true) and w.store():find('"balance_dial":false', 1, true), w.store())
  w.key("RIGHT")
  eq(w.hot(), "Dial: Sunset")
  ok(w.store():find('"gear_panel":true', 1, true) and w.store():find('"balance_dial":true', 1, true), w.store())
  ok(w.click("Score"), "the score off")
  ok(w.store():find('"drift_score":false', 1, true) and w.store():find('"wheelie_length":false', 1, true), w.store())
  ok(w.click("Score"), "and on")
  ok(w.store():find('"drift_score":true', 1, true) and w.store():find('"wheelie_length":true', 1, true), w.store())
  ok(w.go("Options >") and label("Speed in") and label("Rumble"), "the other two are under Options")
end)

-- claus, Jan 1: "Let's just try and simplify the menu as much as we can": a switch and its slider are one row
test("one row each for the rumble, the gears, the hop and too high a gear; all the way left is off", function()
  local w = open()
  local function to(name)
    for _ = 1, 12 do if (w.hot() or ""):find("^" .. name) then return end w.key("DOWN") end
    error("no row " .. name .. ": " .. table.concat(w.rows(), "|"))
  end
  local function kept(s) ok(w.store():find(s, 1, true), s .. " in " .. w.store()) end
  ok(w.go("Options >"), "options") to("Rumble")
  w.key("LEFT", 14) eq(w.hot(), "Rumble: Off") kept('"limiter_buzz":false')
  w.key("RIGHT", 2) eq(w.hot(), "Rumble: 0.5") kept('"limiter_buzz":true') kept('"buzz_strength":0.5')
  ok(w.go("Cars >", "Gear settings >"), "gears") to("Number of gears")
  w.key("LEFT", 10) eq(w.hot(), "Number of gears: Each car's own") kept('"car_gears":true')
  w.key("RIGHT", 3) eq(w.hot(), "Number of gears: 4") kept('"car_gears":false') kept('"gears":4')
  ok(w.go("Cars >", "Gear settings >", "Clutch and stalling >"), "the clutch's page") to("Too high a gear")
  for _ = 1, 3 do if not w.hot():find("No effect", 1, true) then w.key("RIGHT") end end
  kept('"lug":false')
  w.key("RIGHT") eq(w.hot(), "Too high a gear: Bogs") kept('"lug":true') kept('"stall":false')
  w.key("RIGHT") eq(w.hot(), "Too high a gear: Bogs and stalls") kept('"stall":true')
  ok(w.go("Bikes >"), "bikes") to("Bunny hop")
  w.key("LEFT", 40) eq(w.hot(), "Bunny hop: Off") kept('"hop":false')
  w.key("RIGHT") kept('"hop":true') ok(w.hot() ~= "Bunny hop: Off", w.hot())
end)

test("claus's own store: every page opens, nothing of it is changed by looking, and the score in the air is off", function()
  local h = io.open("mod/config.lua", "rb") local real = h:read("a") h:close()
  local own = '{"menu":{"drift_score":false,"wheelie_length":false,"stunt_limit":false,"stunt_height":30,' ..
    '"hop":true,"car_gears":true,"stunt_gforce":40,"neck_view":3,"_version":"1.7.0/2"}}'
  local w = C.sim({config = real, store = own})
  fake.enter(w.car) w.step(30, 1) fake.press("F12") w.step(3, 1)
  for _, way in ipairs({{"Options >"}, {"Aircraft >"}, {"Bikes >"}, {"Cars >", "Gear settings >"}, {"Screen >"}}) do
    ok(w.go(table.unpack(way)), way[#way]) w.step(2, 1)
  end
  w.go("Options >") ok(w.label("Rumble: 3"), table.concat(w.rows(), "|"))
  for _, s in ipairs({'"drift_score":false', '"stunt_height":30', '"stunt_limit":false', '"car_gears":true'}) do
    ok(w.store():find(s, 1, true), s .. ": " .. w.store())
  end
end)
