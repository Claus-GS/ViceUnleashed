-- The camera keeps out of the world (cam_walls). claus, Dec 30: "just implement something so the camera doesn't clip
-- with the objects around the world". The look for walls is the plugin's, with the game's own rays (plugin/roomfx.h,
-- with tests of its own); this side says whether it is wanted and how high the vehicle's top is, and has the switch.
local H = dofile("tests/support/carsim.lua")
local PLUGIN = '{"version":2,"build":"1.7.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true,"brief":true,"glides":true,"bow":true,"smooth":true,"walls":true}'
local OLDER = PLUGIN:gsub(',"walls":true', "")
local NO_RAY = PLUGIN:gsub('"walls":true', '"walls":false')
local BOX = "ENTITY::VI_GET_ENTITY_BOUNDING_BOX"

-- the last whole word about the drift camera, as a table of its numbers
local function word()
  for i = #fake.emitted, 1, -1 do
    local e = fake.emitted[i]
    if e.name == "viceunleashed:chase" and e.json:find('"dist"', 1, true) then
      local v = {}
      for k, n in e.json:gmatch('"(%w+)":(%-?[%d%.]+e?[%+%-]?%d*)') do v[k] = tonumber(n) end
      return v
    end
  end
  return {}
end
local function tipShown(s)
  for _, d in ipairs(fake.draws) do
    if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return true end
  end
  return false
end
-- BOX: {width, length, metres from its middle to its back, lowest, highest}
local function drive(opts, changes, box)
  fake.reset()
  local c = {drift_cam = true}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts = opts or {}
  opts.config, opts.pluginJson = H.with(c), opts.pluginJson or PLUGIN
  local w = H.sim(opts)
  if box then
    fake.natives[BOX] = function(_, a, b)
      a:set_f32(0, -box[1] / 2) a:set_f32(4, -box[3]) a:set_f32(8, box[4])
      b:set_f32(0, box[1] / 2) b:set_f32(4, box[2] - box[3]) b:set_f32(8, box[5])
    end
  end
  fake.enter(w.car)
  w.step(90, 1)
  return w
end

test("the drift camera is told to keep out of the world, as the mod comes, and how high the car's top is", function()
  local w = drive(nil, nil, {1.9, 4.6, 2.3, -0.5, 0.85})
  ok(w.camOn(), "the drift camera is on")
  local m = word()
  eq(m.walls, 1, "wanted")
  ok(math.abs(m.top - 0.85) < 0.001, "the top of its box, from its middle: " .. tostring(m.top))
end)

test("a car the game says no size of: the top isn't said, and the plugin takes its own guess", function()
  local w = drive()
  ok(w.camOn(), "the drift camera is on")
  eq(word().walls, 1, "wanted all the same") eq(word().top, 0, "not known")
end)

test("a bike's top is its rider's head, a boat's is without its mast", function()
  local w = drive({bike = true}, {bike_view = 2})
  ok(w.camOn(), "the bike's drift camera")
  eq(word().top, 1.05, "a rider sits higher than the bike is")
  w = drive({name = "blade500"}, {boat_view = 2}, {4.2, 17, 8.5, -1, 2.6})
  ok(w.camOn(), "the boat camera")
  ok(math.abs(word().top - 2.6) < 0.001, "the boat's own top: " .. tostring(word().top))
  w = drive({name = "dinghy"}, {boat_view = 2}, {1.9, 4.6, 2.3, -0.4, 6})
  ok(w.camOn(), "a small boat's too")
  ok(math.abs(word().top - 4.6 * 0.3) < 0.001, "a mast is no roof: " .. tostring(word().top))
end)

test("the air camera's half hears it with the word on smooth switching, and again when it changes", function()
  local function smooth()
    for i = #fake.emitted, 1, -1 do
      local e = fake.emitted[i]
      if e.name == "viceunleashed:smooth" then return tonumber(e.json:match('"walls":(%d)')) end
    end
  end
  local w = drive()
  eq(smooth(), 1, "wanted, as the mod comes")
  fake.press("F12")
  w.step(3, 1)
  ok(w.go("Camera >", "Drift camera settings >"), "the drift camera's page")
  ok(w.click("Avoid walls"), "unticked")
  w.step(2, 1)
  eq(smooth(), 0, "said at once")
  drive(nil, {mod_on = false})
  eq(smooth(), 0, "the mod switched off: not wanted")
end)

test("numbers for tuning it while the game runs go to the plugin with the word on smooth switching", function()
  local function smooth()
    for i = #fake.emitted, 1, -1 do
      local e = fake.emitted[i]
      if e.name == "viceunleashed:smooth" then return e.json end
    end
    return ""
  end
  drive()
  local plain = smooth()
  for _, k in ipairs({"skin", "clear", "thin", "lead", "askin", "athin", "alead", "tin", "tout", "thold", "kinds"}) do
    ok(not plain:find('"' .. k .. '"', 1, true), "as the mod comes nothing is said of " .. k .. ": the plugin's own")
  end
  drive(nil, {cam_walls_tune = '{skin = 0.5, tout = 0.6, kinds = 4294967039, athin = 0, wrong = 3, thin = "x", lead = 0.2, alead = 0}'})
  local said = smooth()
  local function num(k) return tonumber(said:match('"' .. k .. '":(%-?[%d%.]+e?[%+%-]?%d*)')) end
  eq(num("skin"), 0.5, "how far off a wall")
  ok(math.abs(num("tout") - 0.6) < 1e-9, "how long the way out takes")
  ok(said:find('"kinds":4294967039', 1, true), "which kinds of thing count, as a whole number")
  eq(num("athin"), 0, "a 0 is said too (nothing is a post)")
  ok(math.abs(num("lead") - 0.2) < 1e-9, "how far ahead the drift camera looks")
  eq(num("alead"), 0, "and the air camera (0: not at all)")
  ok(not said:find("wrong", 1, true) and not said:find('"thin"', 1, true), "what is no number of it isn't")
  eq(num("walls"), 1, "with the rest of the word") ok(math.abs(num("s") - 0.45) < 1e-9, "all of it")
end)

test("switched off: the plugin is told so, in the word it has anyway", function()
  local w = drive(nil, {cam_walls = false})
  ok(w.camOn(), "the drift camera is on")
  eq(word().walls, 0, "not wanted")
end)

test("the switch is on the drift camera's page, the plugin is told at once, and it is kept", function()
  local w = drive()
  fake.press("F12")
  w.step(3, 1)
  ok(w.go("Camera >", "Drift camera settings >"), "the drift camera's page")
  w.key("UP")  -- (round to the page's last row)
  eq(w.hot(), "Avoid walls", "the page's last row")
  eq(word().walls, 1, "on as the mod comes")
  ok(tipShown("Every camera of the mod's stays out of walls, roofs and the ground"), "what it does, under the page")
  ok(w.click("Avoid walls"), "unticked")
  w.step(3, 1)
  eq(word().walls, 0, "the plugin is told")
  ok(w.store():find('"cam_walls":false', 1, true), "kept: " .. w.store())
  ok(w.click("Avoid walls"), "ticked again")
  w.step(3, 1)
  eq(word().walls, 1, "and on again")
end)

test("a plugin from before it, or a ViceHook without a ray: the row's own tip says what to do", function()
  local w = drive({pluginJson = OLDER})
  fake.press("F12")
  w.step(3, 1)
  ok(w.go("Camera >", "Drift camera settings >"), "the drift camera's page")
  w.key("UP")
  eq(w.hot(), "Avoid walls")
  ok(tipShown("Restart the game once: the plugin in its memory is an older one"), "an older plugin: restart")
  ok(w.click("Avoid walls"), "unticked")
  w.step(3, 1)
  ok(tipShown("Every camera of the mod's stays out of walls, roofs and the ground"),
    "switched off: nothing to restart for")
  w = drive({pluginJson = NO_RAY})
  fake.press("F12")
  w.step(3, 1)
  ok(w.go("Camera >", "Drift camera settings >"), "the drift camera's page")
  w.key("UP")
  ok(tipShown("Needs ViceHook 0.32 or newer"), "no ray in this ViceHook: said")
end)

test("the bike's and the boat's camera pages say where the switch is", function()
  local w = drive({bike = true}, {bike_view = 2})
  fake.press("F12")
  w.step(3, 1)
  ok(w.go("Camera >", "Bike camera >"), "the bike camera's page")
  ok(tipShown("Swing, field of view, walls: the drift camera's"), "said on the page")
end)
