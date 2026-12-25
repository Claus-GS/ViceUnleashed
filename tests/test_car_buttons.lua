-- Buttons and keys changed from the menu (HAND.BTN: the Buttons page and its Keyboard page), and the quick switch
-- between automatic and manual (pad_toggle: R1 held, then L1). His ask, Dec 24: "Changing buttons from the menu, which
-- users ask for on a rival mod's page" and "a quick switch between automatic and manual".
-- What the game gets of the pad is the plugin's mask (w.st.hide): a button's bit set there is kept from the game.
local H = dofile("tests/support/carsim.lua")
local PLUGIN = '{"version":2,"build":"1.6.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true,"brief":true}'
local BIT = {a = 1 << 0, b = 1 << 1, x = 1 << 2, y = 1 << 3, ls = 1 << 7, rs = 1 << 8, lb = 1 << 9, rb = 1 << 10,
  up = 1 << 11, down = 1 << 12, left = 1 << 13, right = 1 << 14}

local function run(w, n, throttle)
  for _ = 1, n do
    fake.game_time = fake.game_time + 16
    w.step(1, throttle or 0.6)
  end
end
local function drive(changes, opts)
  fake.reset()
  opts = opts or {}
  opts.config, opts.pluginJson = H.with(changes or {}), opts.pluginJson or PLUGIN
  local w = H.sim(opts)
  fake.pad_state = {}
  fake.enter(w.car)
  run(w, 60)
  w.hand = 0.6
  return w
end
-- one button pressed for N frames and let go
local function tap(w, b, n)
  fake.pad_state[b] = true
  run(w, n or 3)
  fake.pad_state[b] = nil
  run(w, 3)
end
-- FIRST held, LAST tapped, both let go
local function pair(w, first, last)
  fake.pad_state[first] = true
  run(w, 4)
  fake.pad_state[last] = true
  run(w, 4)
  fake.pad_state[last] = nil
  run(w, 2)
  fake.pad_state[first] = nil
  run(w, 4)
end
local function key(w, k)
  fake.key(k, true) run(w, 2) fake.key(k, false) run(w, 2)
end
local function menu(w)
  fake.press("F12")
  run(w, 3)
end
local function press(w, label)
  local got = w.click(label)
  run(w, 2)
  return got
end
-- the menu's Buttons page (KEYS: its Keyboard page)
local function page(w, keys)
  menu(w)
  ok(press(w, "Buttons >"), "the menu has a Buttons row")
  run(w, 3)
  if keys then
    ok(press(w, "Keyboard >"), "and that page a Keyboard row")
    run(w, 3)
  end
end
-- the row that begins with NAME, whole
local function row(w, name)
  for _, t in ipairs(w.rows()) do if t:sub(1, #name + 2) == name .. ": " then return t end end
end
local function click(w, name) ok(press(w, assert(row(w, name), "no row " .. name)), name .. " pressed") run(w, 2) end
local function waits(w, name) local t = row(w, name) return t ~= nil and t:find("%(%d%)$") ~= nil end
-- the line at the page's foot
local function foot(w) return (w.foot()) end
local function said(w, text)
  return w.text(function(d) return d.text == text end) ~= nil
end
local function shift(w, b)
  local was = w.gear()
  tap(w, b)
  run(w, 20)
  return was, w.gear()
end
-- standing out of the menu, driving in 2nd or so
local function upWorks(w, b)
  local was, is = shift(w, b)
  return tonumber(was) ~= nil and tonumber(is) == tonumber(was) + 1
end
-- what the menu has kept for a setting, nil for nothing
local function kept(w, k)
  local t = fake.mod_vh.json.decode(w.store())
  if type(t) == "table" and type(t.menu) == "table" then return t.menu[k] end
end
local function claims()
  local t = {}
  for _, c in pairs(fake.key_claims) do t[#t + 1] = c.keys .. " " .. c.label end
  table.sort(t)
  return table.concat(t, ", ")
end

-- ---- the page ------------------------------------------------------------------------------------------------------

test("the Buttons page says what every button does; the Keyboard page the same for the keys; Back goes up a page",
  function()
  local w = drive({clutch = true})
  page(w)
  for _, l in ipairs({"Shift up: Circle", "Shift down: Square", "Clutch: L1", "This menu: R1 + D-pad right",
    "Next camera: R1 + R3", "Automatic/manual: R1 + L1", "Keyboard >", "Reset buttons", "Back"}) do
    ok(w.label(l), "on the page: " .. l)
  end
  ok(not w.label("Cars >"), "not the main page's rows")
  press(w, "Keyboard >")
  run(w, 3)
  for _, l in ipairs({"Shift up: PAGEUP", "Shift down: PAGEDOWN", "Clutch: none", "This menu: F12", "Next camera: none",
    "Automatic/manual: none", "Back"}) do
    ok(w.label(l), "on the keys' page: " .. l)
  end
  ok(not row(w, "Start the engine"), "no row for the engine's key without the ignition")
  press(w, "Back")
  run(w, 3)
  ok(w.label("Shift up: Circle"), "Back: the Buttons page")
  press(w, "Back")
  run(w, 3)
  ok(w.label("Reset all settings"), "Back: Options")
  press(w, "Back")
  run(w, 3)
  ok(w.label("Cars >"), "Back: the main page")
  -- without the clutch there is no row for it; with the ignition there is one for its key
  w = drive({clutch = false, ignition = true})
  page(w)
  ok(not row(w, "Clutch"), "no clutch: no row for its button")
  press(w, "Keyboard >")
  run(w, 3)
  ok(row(w, "Start the engine"), "the ignition on: its key's row")
end)

test("everything on the pages fits the window and the screen, waiting rows and warnings too", function()
  local w = drive({clutch = true, ignition = true})
  local function fits(what)
    for _, d in ipairs(w.texts()) do
      if d.x and d.x < 0.31 and d.y and (d.align or 0) == 0 and d.x > 0.03 and type(d.text) == "string" then
        ok(#d.text <= 50, what .. ": \"" .. d.text .. "\" is " .. #d.text .. " long")
        ok(d.y + d.size <= 1.0005, what .. ": below the screen: " .. d.text)
      end
    end
  end
  page(w)
  fits("the page")
  for _, name in ipairs({"Shift up", "Shift down", "Clutch", "This menu", "Next camera", "Automatic/manual"}) do
    click(w, name)
    ok(waits(w, name), name .. " waits")
    fits(name .. " waiting")
    fake.pad_state.rb = true
    run(w, 2)
    fits(name .. " with R1 held")
    fake.pad_state.a = true
    run(w, 2)
    fits(name .. " with Cross")
    fake.pad_state.rb, fake.pad_state.a = nil, nil
    run(w, 3)
    key(w, "ESCAPE")  -- (does nothing on the pad's page)
    run(w, 600)
    if not row(w, name) then page(w) end
  end
end)

-- ---- one button -----------------------------------------------------------------------------------------------------

test("press the row, press L3: L3 shifts up from then on, Circle doesn't, the game is kept from the new one; kept " ..
  "over a reload", function()
  local w = drive()
  ok(w.st.hide & BIT.b ~= 0 and w.st.hide & BIT.ls == 0, "before: Circle is kept from the game, L3 isn't")
  page(w)
  click(w, "Shift up")
  ok(waits(w, "Shift up"), "the row waits: " .. tostring(row(w, "Shift up")))
  tap(w, "ls")
  eq(row(w, "Shift up"), "Shift up: L3", "taken")
  eq(kept(w, "pad_up"), "ls", "and kept")
  menu(w)
  run(w, 10)
  ok(not w.label("Shift up: L3"), "the menu closed")
  ok(w.st.hide & BIT.ls ~= 0, "L3 is kept from the game now")
  ok(w.st.hide & BIT.b == 0, "and Circle is the game's again")
  ok(upWorks(w, "ls"), "L3 shifts up")
  local was, is = shift(w, "b")
  eq(is, was, "Circle shifts no more")
  fake.reload()
  run(w, 60)
  ok(upWorks(w, "ls"), "after a reload L3 still shifts up")
end)

test("the press that chose a button shifts nothing and does nothing else in the menu", function()
  local w = drive()
  local gear = w.gear()
  page(w)
  click(w, "Shift up")
  tap(w, "b")  -- Circle: what it was
  eq(row(w, "Shift up"), "Shift up: Circle", "Circle, as it was")
  ok(w.label("Keyboard >"), "Circle didn't leave the page")
  click(w, "Shift down")
  tap(w, "rs")
  eq(row(w, "Shift down"), "Shift down: R3", "another button for down")
  menu(w)
  run(w, 20)
  eq(w.gear(), gear, "no gear changed for any of it")
end)

test("with the pad alone: Cross on the row, then Circle and Square turned round in one press", function()
  local w = drive()
  -- L1 with the arrows isn't used: down to the Buttons row with the D-pad, Cross
  menu(w)
  for _ = 1, 6 do tap(w, "down", 1) end
  tap(w, "a", 2)
  tap(w, "down", 1)
  tap(w, "a", 2)
  run(w, 3)
  ok(row(w, "Shift up"), "the page is open, the cursor on its top row")
  fake.pad_state.a = true
  run(w, 5)
  ok(waits(w, "Shift up"), "Cross: it waits, and the Cross still held isn't taken for the button")
  ok(not said(w, "Cross is the handbrake"), "nor refused")
  fake.pad_state.a = nil
  run(w, 3)
  tap(w, "x")
  eq(row(w, "Shift up"), "Shift up: Square", "Square for up")
  eq(row(w, "Shift down"), "Shift down: Circle", "so Circle for down")
  ok(said(w, "Shift down is Circle now"), "and the page says so: " .. tostring(foot(w)))
  eq(kept(w, "pad_up"), "x", "both kept: up")
  eq(kept(w, "pad_down"), "b", "and down")
  menu(w)
  run(w, 5)
  ok(upWorks(w, "x"), "Square shifts up")
  local was, is = shift(w, "b")
  eq(tonumber(is), tonumber(was) - 1, "Circle shifts down")
end)

test("a button with work of its own in the game isn't taken, and the row says why and waits on; Triangle: none",
  function()
  local w = drive()
  page(w)
  click(w, "Shift up")
  tap(w, "a")
  ok(said(w, "Cross is the handbrake"), "Cross: " .. tostring(foot(w)))
  ok(waits(w, "Shift up"), "it waits on")
  ok(not w.label("Cars >"), "and Cross pressed no row")
  tap(w, "left")
  ok(said(w, "The arrows open the game's own menus"), "an arrow: " .. tostring(foot(w)))
  ok(waits(w, "Shift up"), "it waits on")
  tap(w, "y")
  eq(row(w, "Shift up"), "Shift up: none", "Triangle: no button")
  eq(kept(w, "pad_up"), "", "kept as none")
  menu(w)
  run(w, 5)
  local was, is = shift(w, "b")
  eq(is, was, "Circle shifts no more")
  ok(w.st.hide & BIT.b == 0, "and is the game's")
  -- a pair can be chosen while a shift button is none, and with it none
  page(w)
  click(w, "Next camera")
  pair(w, "ls", "rs")
  eq(row(w, "Next camera"), "Next camera: L3 + R3", "a pair, with no button for up")
  menu(w)
  -- and back again
  page(w)
  click(w, "Shift up")
  tap(w, "b")
  menu(w)
  run(w, 5)
  ok(upWorks(w, "b"), "given Circle again, it shifts")
end)

test("nothing pressed: after eight seconds the row is as it was; so it is with the menu closed or the game paused",
  function()
  local w = drive()
  page(w)
  click(w, "Shift down")
  run(w, 400)
  ok(waits(w, "Shift down"), "six seconds: it waits")
  run(w, 130)
  eq(row(w, "Shift down"), "Shift down: Square", "after eight it is as it was")
  ok(said(w, "Nothing pressed: as it was"), "and the page says so")
  tap(w, "ls")
  eq(row(w, "Shift down"), "Shift down: Square", "a button pressed after that is nobody's")
  click(w, "Shift down")
  menu(w)
  ok(not row(w, "Shift down"), "the menu's key closes the menu")
  tap(w, "ls")
  page(w)
  eq(row(w, "Shift down"), "Shift down: Square", "and ended the wait")
  click(w, "Shift down")
  fake.pad_state.start = true  -- (Options: the pause menu)
  run(w, 5)
  fake.pad_state.ls = true
  run(w, 5)
  fake.pad_state.start, fake.pad_state.ls = nil, nil
  run(w, 200)
  eq(kept(w, "pad_down"), nil, "a pause ended it as well")
  ok(w.st.hide & BIT.lb == 0 and w.st.hide & BIT.ls == 0, "and the buttons are the game's")
end)

test("while a row waits the game gets none of the buttons, until they are let go; L1 and R1 are its own otherwise",
  function()
  local w = drive()
  page(w)
  ok(w.st.hide & BIT.lb == 0, "the page open: L1 is the game's")
  click(w, "Shift up")
  for _, b in ipairs({"lb", "rb", "ls", "rs", "a", "b", "x", "y", "up", "down", "left", "right"}) do
    ok(w.st.hide & BIT[b] ~= 0, "waiting: " .. b .. " is kept from the game")
  end
  fake.pad_state.ls = true
  run(w, 5)
  eq(row(w, "Shift up"), "Shift up: L3", "taken at the press")
  ok(w.st.hide & BIT.ls ~= 0, "still held: still kept from the game")
  fake.pad_state.ls = nil
  run(w, 5)
  ok(w.st.hide & BIT.lb == 0, "let go: L1 is the game's again")
end)

-- ---- pairs ----------------------------------------------------------------------------------------------------------

test("a pair: hold one, press the other; the new one works and the old one doesn't", function()
  local w = drive()
  page(w)
  click(w, "Next camera")
  ok(row(w, "Next camera"):find("hold one, press another", 1, true), "it asks for two: " .. row(w, "Next camera"))
  fake.pad_state.ls = true
  run(w, 3)
  ok(row(w, "Next camera"):find("L3 + ...", 1, true), "the first one is said: " .. row(w, "Next camera"))
  fake.pad_state.rs = true
  run(w, 3)
  eq(row(w, "Next camera"), "Next camera: L3 + R3", "taken")
  fake.pad_state.ls, fake.pad_state.rs = nil, nil
  run(w, 3)
  eq(kept(w, "pad_view"), "ls+rs", "kept")
  menu(w)
  run(w, 5)
  pair(w, "rb", "rs")
  eq(w.count("the camera was switched"), 0, "R1 + R3 is nothing now")
  pair(w, "ls", "rs")
  eq(w.count("the camera was switched to drift"), 1, "L3 + R3 switches the view")
  -- one alone, let go, is no pair
  page(w)
  click(w, "Next camera")
  tap(w, "rb")
  ok(waits(w, "Next camera"), "R1 alone, let go: it waits on")
  tap(w, "y")
  eq(row(w, "Next camera"), "Next camera: none", "Triangle: none")
  menu(w)
  run(w, 5)
  pair(w, "ls", "rs")
  eq(w.count("the camera was switched"), 1, "and no pair switches the view now")
end)

test("both pressed in one frame are a pair too; an arrow is the last of its pair whichever came first", function()
  local w = drive()
  page(w)
  click(w, "Next camera")
  fake.pad_state.lb, fake.pad_state.rs = true, true
  run(w, 3)
  fake.pad_state.lb, fake.pad_state.rs = nil, nil
  run(w, 3)
  eq(row(w, "Next camera"), "Next camera: L1 + R3", "both at once")
  click(w, "Next camera")
  fake.pad_state.left = true
  run(w, 3)
  fake.pad_state.ls = true
  run(w, 3)
  fake.pad_state.left, fake.pad_state.ls = nil, nil
  run(w, 3)
  eq(row(w, "Next camera"), "Next camera: L3 + D-pad left", "the arrow is the one pressed last")
  click(w, "Next camera")
  fake.pad_state.left = true
  run(w, 3)
  fake.pad_state.up = true
  run(w, 3)
  ok(said(w, "Two arrows can't be held together"), "two arrows: " .. tostring(foot(w)))
end)

test("the menu's own pair: the new one opens the menu, and the press that chose it doesn't close it", function()
  local w = drive()
  page(w)
  click(w, "This menu")
  fake.pad_state.lb = true
  run(w, 3)
  fake.pad_state.rs = true
  run(w, 60)  -- (held a whole second, twice the menu's half)
  eq(row(w, "This menu"), "This menu: L1 + R3", "taken, and the menu is still open")
  fake.pad_state.lb, fake.pad_state.rs = nil, nil
  run(w, 3)
  menu(w)
  run(w, 3)
  fake.pad_state.rb, fake.pad_state.right = true, true
  run(w, 60)
  ok(not w.label("Cars >"), "the old pair opens nothing")
  fake.pad_state.rb, fake.pad_state.right = nil, nil
  run(w, 3)
  fake.pad_state.lb, fake.pad_state.rs = true, true
  run(w, 60)
  ok(w.label("Cars >"), "the new one opens the menu")
  fake.pad_state.lb, fake.pad_state.rs = nil, nil
  run(w, 3)
  fake.pad_state.lb, fake.pad_state.rs = true, true
  run(w, 60)
  ok(not w.label("Cars >"), "and closes it")
end)

test("pairs that can't be: a shift button in one, another's last button, the clutch as the first, the spawn point's",
  function()
  local w = drive({clutch = true, pad_clutch = '"ls"', spawn_point = true})
  page(w)
  local function refused(name, first, last, why)
    click(w, name)
    pair(w, first, last)
    ok(said(w, why), name .. " " .. first .. "+" .. last .. ": " .. why .. "; it said: " .. tostring(foot(w)))
    ok(waits(w, name), "and waits on")
    run(w, 600)
    ok(not waits(w, name), "till the time is up")
  end
  refused("Next camera", "rb", "b", "Circle shifts")
  refused("Next camera", "b", "rs", "Circle shifts")
  refused("Next camera", "ls", "rs", "L3 is the clutch")
  refused("Next camera", "lb", "up", "L1 with that arrow is the spawn point's")
  refused("Automatic/manual", "lb", "rs", "R3 is for next camera")
  refused("Automatic/manual", "rb", "right", "That pair is for this menu")
  refused("Automatic/manual", "rs", "right", "D-pad right is for this menu")
  refused("This menu", "rb", "lb", "That pair is for automatic/manual")
  refused("This menu", "lb", "rb", "That pair is for automatic/manual")
  eq(row(w, "Next camera"), "Next camera: R1 + R3", "all as they were")
  eq(row(w, "Automatic/manual"), "Automatic/manual: R1 + L1", "all as they were")
  eq(row(w, "This menu"), "This menu: R1 + D-pad right", "all as they were")
end)

test("ViceMenu's own pair is taken, with a word about it", function()
  local w = drive({pad_menu = '"rb+down"'})
  page(w)
  click(w, "Next camera")
  pair(w, "rb", "right")
  eq(row(w, "Next camera"), "Next camera: R1 + D-pad right", "taken")
  ok(said(w, "That pair opens ViceMenu too"), "with a warning: " .. tostring(foot(w)))
end)

test("R1 made a shift button: the page says the pairs begin with it; L1 or R3 made one: that pair goes off", function()
  local w = drive()
  page(w)
  click(w, "Shift up")
  tap(w, "rb")
  eq(row(w, "Shift up"), "Shift up: R1", "taken")
  ok(said(w, "R1 also begins a pair: it shifts then too"), "with a warning: " .. tostring(foot(w)))
  click(w, "Shift down")
  tap(w, "lb")
  eq(row(w, "Shift down"), "Shift down: L1", "L1 for down")
  eq(row(w, "Automatic/manual"), "Automatic/manual: R1 + L1 (off)", "R1 + L1 can't be a pair now")
  ok(said(w, "Automatic/manual: its pair is off, L1 shifts"), "and the page says so: " .. tostring(foot(w)))
  menu(w)
  run(w, 5)
  ok(upWorks(w, "rb"), "R1 shifts up")
  w.st.speed = 6  -- (slow enough for first)
  run(w, 2)
  local was, is = shift(w, "lb")
  eq(tonumber(is), tonumber(was) - 1, "L1 shifts down")
  eq(w.count("the gears were switched"), 0, "and nothing switches to automatic")
end)

-- ---- keys -----------------------------------------------------------------------------------------------------------

test("a key: press the row, press K: K shifts up and Page Up doesn't, here and for the other mods' page", function()
  local w = drive()
  page(w, true)
  click(w, "Shift up")
  ok(waits(w, "Shift up"), "the row waits")
  key(w, "K")
  eq(row(w, "Shift up"), "Shift up: K", "taken")
  eq(kept(w, "key_up"), "K", "kept")
  local c = claims()
  ok(c:find("75 shift up", 1, true) and not c:find("33 shift up", 1, true), "said to ViceHook: " .. c)
  menu(w)
  run(w, 3)
  local gear = tonumber(w.gear())
  ok(fake.press("K"), "K is bound")
  run(w, 20)
  eq(tonumber(w.gear()), gear + 1, "K shifts up")
  fake.press("PAGEUP")
  run(w, 20)
  eq(tonumber(w.gear()), gear + 1, "Page Up is nobody's")
  fake.reload()
  run(w, 60)
  ok(fake.press("K"), "after a reload K is still it")
end)

test("the keys of the game, the menu, Vodka and ViceHook aren't taken: F5 and F7 stay Vodka's", function()
  local w = drive()
  page(w, true)
  click(w, "Next camera")
  for _, c in ipairs({{"F5", "F5 is VODKA's own key"}, {"F7", "F7 is VODKA's own key"},
                      {"W", "The game drives with that key"},
    {"SPACE", "The game drives with that key"}, {"INSERT", "ViceHook has that key"},
    {"PAGEUP", "PAGEUP is for shift up"}}) do
    key(w, c[1])
    ok(said(w, c[2]), c[1] .. ": " .. tostring(foot(w)))
    ok(waits(w, "Next camera"), c[1] .. ": it waits on")
  end
  ok(not fake.press("F5") and not fake.press("F7"), "neither is bound")
  key(w, "V")
  eq(row(w, "Next camera"), "Next camera: V", "V is taken")
  menu(w)
  run(w, 3)
  fake.press("V")
  run(w, 5)
  eq(w.count("the camera was switched to drift with its key"), 1, "and switches the view")
end)

test("Delete: no key; Escape: as it was; the menu's own key ends the wait and leaves the menu open", function()
  local w = drive()
  page(w, true)
  click(w, "Shift up")
  key(w, "ESCAPE")
  eq(row(w, "Shift up"), "Shift up: PAGEUP", "Escape: as it was, and the page is still there")
  click(w, "Shift up")
  key(w, "DELETE")
  eq(row(w, "Shift up"), "Shift up: none", "Delete: no key")
  menu(w)
  local gear = w.gear()
  fake.press("PAGEUP")
  run(w, 20)
  eq(w.gear(), gear, "Page Up shifts no more")
  page(w, true)
  click(w, "This menu")
  key(w, "DELETE")
  ok(said(w, "The menu needs a key"), "the menu's key can't be none: " .. tostring(foot(w)))
  key(w, "F11")
  eq(row(w, "This menu"), "This menu: F11", "another key for it")
  ok(w.label("Back"), "the menu stays open")
  fake.press("F11")
  run(w, 3)
  ok(not w.label("Back"), "F11 closes it")
  fake.press("F12")
  run(w, 3)
  ok(not w.label("Cars >"), "F12 opens nothing")
  fake.press("F11")
  run(w, 3)
  ok(w.label("Cars >"), "F11 does")
end)

test("a key pressed for a row does nothing else: no shift, no menu; two shift keys change places", function()
  local w = drive()
  local gear = w.gear()
  page(w, true)
  click(w, "Shift up")
  fake.press("PAGEDOWN")  -- (its hotkey, which ViceHook runs at the same press)
  key(w, "PAGEDOWN")
  eq(row(w, "Shift up"), "Shift up: PAGEDOWN", "Page Down for up")
  eq(row(w, "Shift down"), "Shift down: PAGEUP", "so Page Up for down")
  eq(w.gear(), gear, "and no gear changed")
  menu(w)
  run(w, 3)
  fake.press("PAGEDOWN")
  run(w, 20)
  eq(tonumber(w.gear()), tonumber(gear) + 1, "Page Down shifts up")
end)

test("a key ViceHook has no name for isn't taken: the old one stays", function()
  local w = drive()
  page(w, true)
  click(w, "This menu")
  local real = fake.mod_vh.key_down
  fake.mod_vh.key_down = function(k) if k:upper() == "K" then error("unknown key") end return real(k) end
  key(w, "K")
  ok(said(w, "ViceHook can't use that key"), "said: " .. tostring(foot(w)))
  fake.mod_vh.key_down = real
  key(w, "ESCAPE")
  eq(row(w, "This menu"), "This menu: F12", "the old one")
  menu(w)
  ok(not row(w, "This menu"), "and it still works the menu")
end)

test("a key or pair another mod has said it uses is taken, with that mod's name in a line that fits", function()
  local w = drive()
  fake.key_claims[900] = {keys = "75", label = "a very long name of another mod's own key for its menu"}
  page(w, true)
  click(w, "Shift up")
  key(w, "K")
  eq(row(w, "Shift up"), "Shift up: K", "taken")
  local t = foot(w)
  ok(t and t:find("^Also used by ") and #t <= 50, "said, and cut to fit: " .. tostring(t))
end)

-- ---- back to config.lua ---------------------------------------------------------------------------------------------

test("Reset buttons asks once more, then every button and key is config.lua's; the other settings stay", function()
  local w = drive({pad_up = '"rs"', gears = 5})
  page(w)
  eq(row(w, "Shift up"), "Shift up: R3", "config.lua's")
  click(w, "Shift up")
  tap(w, "ls")
  press(w, "Keyboard >")
  run(w, 3)
  click(w, "Shift down")
  key(w, "K")
  w.go("Screen >")
  run(w, 3)
  press(w, "Drift score (cars)")
  run(w, 3)
  press(w, "Back")
  run(w, 3)
  local score = kept(w, "drift_score")
  ok(score ~= nil, "another setting changed too")
  press(w, "Buttons >")
  run(w, 3)
  ok(press(w, "Reset buttons"), "pressed once")
  run(w, 3)
  eq(row(w, "Shift up"), "Shift up: L3", "nothing yet")
  ok(press(w, "Sure? Press again"), "it asks: pressed again")
  run(w, 3)
  eq(row(w, "Shift up"), "Shift up: R3", "config.lua's button again, not the mod's own")
  eq(kept(w, "pad_up"), nil, "no value of the menu's left")
  eq(kept(w, "drift_score"), score, "the other setting is still there")
  press(w, "Keyboard >")
  run(w, 3)
  eq(row(w, "Shift down"), "Shift down: PAGEDOWN", "the key too")
  menu(w)
  run(w, 3)
  ok(upWorks(w, "rs"), "R3 shifts up")
  -- one press and a wait: nothing
  page(w)
  click(w, "Shift up")
  tap(w, "ls")
  press(w, "Reset buttons")
  run(w, 330)
  eq(row(w, "Shift up"), "Shift up: L3", "one press alone resets nothing")
  ok(w.label("Reset buttons"), "and it asks afresh the next time")
end)

test("the main page's Reset to config.lua takes the buttons back as well, and binds them again", function()
  local w = drive()
  page(w)
  click(w, "Shift up")
  tap(w, "ls")
  press(w, "Keyboard >")
  run(w, 3)
  click(w, "Shift up")
  key(w, "K")
  menu(w)
  menu(w)
  ok(press(w, "Reset all settings"), "reset, once")
  run(w, 3)
  press(w, "Sure? Press again")
  run(w, 5)
  menu(w)
  run(w, 3)
  ok(upWorks(w, "b"), "Circle shifts up again")
  local gear = tonumber(w.gear())
  fake.press("PAGEUP")
  run(w, 20)
  eq(tonumber(w.gear()), gear + 1, "and Page Up")
  fake.press("K")
  run(w, 20)
  eq(tonumber(w.gear()), gear + 1, "K is nobody's")
end)

-- ---- automatic / manual, R1 held and then L1 ------------------------------------------------------------------------

local function switched(w) return w.count("the gears were switched to") end

test("R1 held, then L1: the gears go to the automatic; again: to manual; the game never gets that L1", function()
  local w = drive({drift_cam = true})
  ok(tonumber(w.gear()), "manual: " .. tostring(w.gear()))
  fake.pad_state.rb = true
  run(w, 3)
  ok(w.st.hide & BIT.lb ~= 0, "R1 held: L1 is kept from the game before it is pressed")
  fake.pad_state.lb = true
  run(w, 1)
  eq(switched(w), 1, "at the press")
  ok(w.logged("the gears were switched to automatic with its button"), "to the automatic")
  for i = 1, 40 do
    run(w, 1)
    ok(w.st.hide & BIT.lb ~= 0, "held, frame " .. i .. ": kept from the game")
    ok(w.camOn(), "held, frame " .. i .. ": the drift camera doesn't stand aside for it")
  end
  eq(switched(w), 1, "held on: once")
  fake.pad_state.lb = nil
  run(w, 3)
  fake.pad_state.rb = nil
  run(w, 3)
  ok(w.st.hide & BIT.lb == 0, "let go: the game's again")
  eq(kept(w, "manual_cars"), false, "kept as the menu's own row keeps it")
  ok(w.st.hide & BIT.b == 0, "in the automatic Circle is the game's")
  pair(w, "rb", "lb")
  eq(switched(w), 2, "once more")
  ok(w.logged("the gears were switched to manual with its button"), "back to manual")
  eq(kept(w, "manual_cars"), true, "kept")
  run(w, 30)
  ok(upWorks(w, "b"), "and Circle shifts up")
  ok(w.st.hide & BIT.b ~= 0, "kept from the game again")
end)

test("L1 by itself is the game's; so is an L1 the game had before R1, and one with a weapon out or while aiming",
  function()
  local w = drive()
  tap(w, "lb", 10)
  eq(switched(w), 0, "L1 alone")
  ok(w.st.hide & BIT.lb == 0, "the game's")
  fake.pad_state.lb = true
  run(w, 3)
  fake.pad_state.rb = true
  run(w, 20)
  eq(switched(w), 0, "L1 first, then R1: the game had that L1")
  fake.pad_state.lb, fake.pad_state.rb = nil, nil
  run(w, 3)
  fake.natives["PLAYER::IS_PLAYER_FREE_AIMING"] = function() return true end
  fake.pad_state.rb = true
  run(w, 3)
  ok(w.st.hide & BIT.lb == 0, "aiming, R1 held (a shot): L1 stays the game's")
  fake.pad_state.lb = true
  run(w, 5)
  eq(switched(w), 0, "and switches nothing")
end)

test("not on foot, not with the menu, the phone or another mod's menu up, not over a pause", function()
  local w = drive()
  fake.phone_open = true
  run(w, 3)
  pair(w, "rb", "lb")
  eq(switched(w), 0, "the phone up")
  fake.phone_open = false
  fake.event("menu_opened", "{}")
  run(w, 3)
  pair(w, "rb", "lb")
  eq(switched(w), 0, "another mod's menu")
  fake.event("menu_closed", "{}")
  run(w, 3)
  menu(w)
  pair(w, "rb", "lb")
  eq(switched(w), 0, "the mod's own menu")
  menu(w)
  fake.paused = true
  run(w, 5)
  fake.pad_state.rb, fake.pad_state.lb = true, true
  run(w, 5)
  fake.paused = false
  run(w, 10)
  eq(switched(w), 0, "held through a pause")
  fake.pad_state.rb, fake.pad_state.lb = nil, nil
  run(w, 5)
  fake.enter(nil)
  run(w, 10)
  fake.pad_state.rb = true
  run(w, 5)
  eq(w.st.hide & BIT.lb, 0, "on foot L1 is the game's")
  fake.pad_state.lb = true
  run(w, 5)
  eq(switched(w), 0, "and switches nothing")
end)

test("the clutch on L1: L1 alone is the clutch, R1 coming down after it too; with R1 held first it switches the " ..
  "gears and is no clutch", function()
  local w = drive({clutch = true})
  for _ = 1, 3 do tap(w, "b") run(w, 20) end  -- (a high gear: far from its limiter)
  local function pulls()  -- the car gains speed on the throttle, or it coasts: the clutch is in
    local at = w.st.speed
    run(w, 20, 1)
    return w.st.speed > at
  end
  ok(pulls(), "it pulls")
  fake.pad_state.lb = true
  run(w, 3, 1)
  ok(not pulls(), "L1 alone: the clutch is in")
  fake.pad_state.rb = true
  run(w, 3, 1)
  ok(not pulls(), "R1 pressed after it: the clutch is still in")
  eq(switched(w), 0, "and nothing is switched")
  fake.pad_state.lb, fake.pad_state.rb = nil, nil
  run(w, 60, 1)
  ok(pulls(), "let go: it pulls again")
  fake.pad_state.rb = true
  run(w, 5, 1)
  fake.pad_state.lb = true
  run(w, 5, 1)
  eq(switched(w), 1, "R1 held, then L1: switched to the automatic")
  ok(pulls(), "and it pulls on")
  fake.pad_state.lb, fake.pad_state.rb = nil, nil
  run(w, 5)
  fake.pad_state.rb = true
  run(w, 5, 1)
  fake.pad_state.lb = true
  run(w, 5, 1)
  eq(switched(w), 2, "and back to manual, L1 still held")
  ok(pulls(), "that L1 is no clutch either")
  fake.pad_state.rb = nil
  run(w, 5, 1)
  ok(pulls(), "nor is it with R1 let go first")
  fake.pad_state.lb = nil
  run(w, 5, 1)
  fake.pad_state.lb = true
  run(w, 3, 1)
  ok(not pulls(), "pressed afresh, L1 is the clutch")
end)

test("pad_toggle in config.lua: none, another pair, and what it can't be; key_toggle does the same", function()
  local w = drive({pad_toggle = '""'})
  pair(w, "rb", "lb")
  eq(switched(w), 0, "none")
  ok(w.st.hide & BIT.lb == 0, "L1 is the game's")
  w = drive({pad_toggle = '"ls+rs"'})
  pair(w, "ls", "rs")
  eq(switched(w), 0, "ls+rs: R3 is the cameras'")
  ok(w.logged('pad_toggle "ls+rs": its last button is the cameras\' (pad_view)'), "and the log says so")
  w = drive({pad_toggle = '"rs+ls"'})
  pair(w, "rs", "ls")
  eq(switched(w), 1, "rs+ls")
  w = drive({pad_toggle = '"rb+x"'})
  ok(w.logged('pad_toggle "rb+x": its last button is a shift button'), "a shift button can't be it")
  pair(w, "rb", "x")
  eq(switched(w), 0, "nothing")
  w = drive({pad_toggle = '"rs+rb"'})
  ok(w.logged('pad_toggle "rs+rb": its buttons are the cameras\' (pad_view)'), "nor the view's two turned round")
  pair(w, "rs", "rb")
  eq(switched(w), 0, "nothing")
  w = drive({key_toggle = '"T"'})
  fake.press("T")
  run(w, 3)
  ok(w.logged("the gears were switched to automatic with its key"), "the key")
end)

-- ---- R1 at the wheel is the middle finger, with no weapon out ---------------------------------------------------------

-- What the game says of the weapon in his hand: OUT, one is out
local function hands(gun)
  fake.natives["WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH"] = function() return 0xAAAA end
  fake.natives["WEAPON::_GET_PED_CURRENT_HELD_WEAPON"] = function() return gun.out and 0x1234 or 0 end
  fake.natives["WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED"] = function() return false end
  fake.natives["WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX"] = function() return gun.out and 77 or 0 end
  fake.natives["PLAYER::GET_PLAYER_INDEX"] = function() return 0 end
  fake.natives["PLAYER::IS_PLAYER_FREE_AIMING"] = function() return gun.aims == true end
end

test("R1 with no weapon out is held back for the mod's pairs; with one out, or when the game doesn't say, never", function()
  local w = drive()
  local R1, MATES = 1 << 10, BIT.lb | BIT.rs | BIT.right  -- (the menu is on R1 + right in these tests)
  local gun = {}
  hands(gun)
  local says = fake.natives["WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED"]
  fake.natives["WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED"] = function() return nil end
  run(w, 20)
  eq(w.st.lead, 0, "the game says nothing of his hands: R1 is the game's")
  fake.natives["WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED"] = says
  run(w, 20)
  eq(w.st.lead, R1, "bare hands: held back") eq(w.st.mates, MATES, "for L1, R3 and the menu's arrow")
  fake.pad_state.rb = true
  gun.aims = true  -- (what the game may say while R1 is down)
  run(w, 60)
  eq(w.st.lead, R1, "a press is seen through as it began")
  fake.pad_state.rb, gun.aims = nil, nil
  run(w, 20)
  gun.out = true
  run(w, 20)
  eq(w.st.lead, 0, "a weapon out: a shot doesn't wait")
  gun.out, gun.aims = nil, true
  run(w, 20)
  eq(w.st.lead, 0, "aiming: nor then")
  gun.aims = nil
  run(w, 20)
  eq(w.st.lead, R1, "put away")
  fake.pad_state.down = true
  run(w, 3)
  eq(w.st.lead, 0, "an arrow's menu up: Quick Navigation has R1")
  fake.pad_state.down = nil
  run(w, 3)
  eq(w.st.lead, R1, "gone")
  fake.phone_open = true
  run(w, 3)
  eq(w.st.lead, 0, "the phone out")
  fake.phone_open = false
  run(w, 3)
  eq(w.st.lead, R1, "put away")
  fake.enter(nil)
  run(w, 5)
  eq(w.st.lead, 0, "on foot R1 is the game's")
end)
