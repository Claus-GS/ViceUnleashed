-- With other mods: whose menu is open (ViceMenu's two events, ViceRally's, and this mod's own), and the bikes and
-- quads, whose engine is Vice Wheelie's kickstart's. His list, Dec 24: six motorbikes and four quads "are missing
-- from its list ... they get car gears"; "Bikes and quads should have the kickstart only"; "Vice Shift's own menu
-- sends no open or closed event, so other mods can't tell when it is open".
local H = dofile("tests/support/carsim.lua")
local ENGINE = "VEHICLE::SET_VEHICLE_ENGINE_ON"

local function run(w, n, throttle, brake)
  for _ = 1, n do
    fake.game_time = fake.game_time + 16
    w.step(1, throttle or 0.6, brake)
  end
end
local function drive(changes, opts)
  fake.reset()
  opts = opts or {}
  opts.config = H.with(changes or {})
  local w = H.sim(opts)
  fake.pad_state = {}
  fake.enter(w.car)
  run(w, 60)
  return w
end
local function key(w, k) fake.press(k) run(w, 3) end
local function tap(w, b)
  fake.pad_state[b] = true
  run(w, 3)
  fake.pad_state[b] = nil
  run(w, 20)
end
-- what the mod said about menus since the last look, in order: "opened", "closed", and "menu true / false"
local seen = 0
local function told()
  local t = {}
  for i = seen + 1, #fake.emitted do
    local e = fake.emitted[i]
    if e.name == "menu_opened" or e.name == "menu_closed" then
      ok(e.json:find('"by":"viceunleashed"', 1, true), "it says whose menu: " .. e.json)
      t[#t + 1] = e.name:sub(6)
    elseif e.name == "viceunleashed:menu" then
      t[#t + 1] = "menu " .. e.json:match('"open":(%a+)')
    end
  end
  seen = #fake.emitted
  return table.concat(t, ", ")
end
local function another(w, name, by) fake.event(name, by and '{"by":"' .. by .. '"}' or "{}") run(w, 2) end
local function shifts(w)
  local was = tonumber(w.gear())
  tap(w, "b")
  local is = tonumber(w.gear())
  tap(w, "x")
  return was ~= nil and is == was + 1
end

test("the mod's menu says when it opens and when it shuts, once each, with the mod's name; nothing while driving",
  function()
  seen = 0
  local w = drive()
  run(w, 120)
  eq(told(), "", "driving: nothing")
  key(w, "F12")
  eq(told(), "menu true, opened", "opened")
  run(w, 60)
  eq(told(), "", "open: nothing more")
  key(w, "F12")
  eq(told(), "menu false, closed", "shut")
  run(w, 60)
  eq(told(), "", "and nothing more")
  ok(shifts(w), "its own word about its menu doesn't stop its gears")
end)

test("shut with Circle: it is said once Circle has been let go, so the press is nobody else's", function()
  seen = 0
  local w = drive()
  key(w, "F12")
  told()
  fake.pad_state.b = true
  run(w, 20)
  ok(not w.label("Manual gears"), "the menu has shut")
  eq(told(), "", "Circle still down: not said yet")
  fake.pad_state.b = nil
  run(w, 2)
  eq(told(), "menu false, closed", "let go: said")
  -- opened and shut again with Circle down: nothing to say
  key(w, "F12")
  eq(told(), "menu true, opened", "opened again")
end)

test("a pause, the mod's unloading and an error shut the menu, and that is said too", function()
  seen = 0
  local w = drive()
  key(w, "F12")
  told()
  fake.pad_state.start = true
  run(w, 2)
  eq(told(), "menu false, closed", "Options pressed: shut")
  fake.pad_state.start = nil
  run(w, 200)
  key(w, "F12")
  eq(told(), "menu true, opened", "opened again")
  fake.reload()
  local t = told()
  ok(t:find("^menu false, closed"), "reloaded with the menu open: said to be shut: " .. t)
  run(w, 60)
  key(w, "F12")
  told()
  fake.mod_vh.draw.text = function() error("a broken window") end
  run(w, 2)
  ok(w.logged("stopped after an error"), "the mod has stopped")
  eq(told(), "menu false, closed", "and its menu is said to be shut")
end)

test("another's menu shut, or a mod loaded, while this one is open: it says once more that it is open", function()
  seen = 0
  local w = drive()
  key(w, "F12")
  told()
  another(w, "menu_opened")
  eq(told(), "", "ViceMenu opened: nothing to say")
  another(w, "menu_closed")
  eq(told(), "opened", "ViceMenu shut: this one is still open")
  another(w, "menu_closed", "vice-rally")
  eq(told(), "opened", "ViceRally's shut: the same")
  fake.event("mod_loaded", '{"mod":"another"}')
  run(w, 2)
  eq(told(), "opened", "a mod just loaded: the same")
  key(w, "F12")
  told()
  another(w, "menu_closed")
  fake.event("mod_loaded", '{"mod":"another"}')
  run(w, 2)
  eq(told(), "", "with this one shut there is nothing to say")
end)

test("shut while ViceMenu is open: other mods are told no menu is open only when ViceMenu shuts as well", function()
  seen = 0
  local w = drive()
  key(w, "F12")
  another(w, "menu_opened")
  told()
  key(w, "F12")
  eq(told(), "menu false", "its own event only")
  another(w, "menu_closed")
  eq(told(), "closed", "then the other")
end)

test("no shifting while another mod's menu is open, ViceRally's too; and no way to stay stuck on it", function()
  seen = 0
  local w = drive()
  for _ = 1, 2 do tap(w, "b") end
  ok(shifts(w), "driving, it shifts")
  another(w, "menu_opened", "vice-rally")
  ok(not shifts(w), "ViceRally's menu is open")
  another(w, "menu_closed", "vice-rally")
  ok(shifts(w), "shut: it shifts")
  -- ViceRally leaves "menu_closed" out when it takes another's menu for open: this mod's, opened over its own
  another(w, "menu_opened", "vice-rally")
  key(w, "F12")
  fake.event("vicerally:menu", '{"open":false}')
  run(w, 2)
  key(w, "F12")
  ok(shifts(w), "ViceRally's shut under this one, and then this one: it shifts")
  -- a mod that opened its menu and never says that it shut: the next menu that shuts ends it
  another(w, "menu_opened", "some-mod")
  ok(not shifts(w), "some mod's menu is open")
  another(w, "menu_opened")
  another(w, "menu_closed")
  ok(shifts(w), "ViceMenu opened and shut: it shifts")
  -- ViceMenu itself isn't ended by another's
  another(w, "menu_opened")
  another(w, "menu_opened", "vice-rally")
  another(w, "menu_closed", "vice-rally")
  ok(not shifts(w), "ViceMenu is still open")
  another(w, "menu_closed")
  ok(shifts(w), "all shut")
end)

-- ---- bikes and quads ------------------------------------------------------------------------------------------------

test("every motorbike and quad gets the bikes' gears by its name, though the game says it is no bike", function()
  for _, name in ipairs({"alvinov1", "nightblade2", "pulsebike", "ragno", "sfb1000", "sovereign107",  -- motorbikes
    "blazer", "blazer2", "blazer3", "blazer5",                                                        -- quads
    "sovereign", "nightblade", "sanchez", "blazer4", "nimbe", "aphid", "verus"}) do
    fake.reset()
    local w = H.sim({bike = false, name = name, config = H.with({ignition = true})})
    fake.pad_state = {}
    run(w, 30)
    fake.enter(w.car)
    run(w, 30, 0)
    ok(w.logged(name .. ", " .. (name:find("blaz") and "quad" or name == "verus" and "quad" or "motorbike") .. ", 5 gears"), name .. " has a bike's gears")
    eq(#fake.called(ENGINE), 0, name .. ": its engine is left alone as he gets on")
  end
  local c = drive({ignition = true}, {name = "banshee"})
  ok(c.logged("banshee, car (its doors), 6 gears"), "a car is a car")
end)

test("on a bike the engine is never touched: got on, stalled in too high a gear, a full circle of the stick",
  function()
  fake.reset()
  local w = H.sim({bike = false, name = "blazer5", config = H.with({ignition = true, ignition_off = true, lug = true,
    stall = true})})
  fake.pad_state = {}
  run(w, 30)
  fake.enter(w.car)
  run(w, 60, 0)
  ok(not w.label("ENGINE OFF"), "got on: no ENGINE OFF")
  -- a high gear at walking pace: the stall is the mod's own, with nothing to turn
  for _ = 1, 4 do tap(w, "b") end
  w.st.speed = 1
  local stalled = false
  for _ = 1, 200 do
    run(w, 1, 0.2)
    stalled = stalled or w.label("STALLED") ~= nil
  end
  ok(stalled, "it stalls")
  for _ = 1, 4 do tap(w, "x") end
  run(w, 90, 0.8)
  ok(not w.label("STALLED"), "in first it runs again by itself")
  ok(w.st.speed > 2, "and drives: " .. w.kmh())
  -- standing, both pedals out, the stick a full circle and more
  w.st.speed = 0
  run(w, 60, 0)
  for i = 0, 80 do
    local a = i / 40 * 2 * math.pi
    fake.pad_state.lx, fake.pad_state.ly = math.cos(a), math.sin(a)
    w.st.speed = 0
    run(w, 1, 0)
  end
  ok(not w.label("ENGINE OFF"), "the stick is the rider's")
  eq(#fake.called(ENGINE), 0, "the game was never asked about its engine")
end)
