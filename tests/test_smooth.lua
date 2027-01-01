-- Smooth switching (cam_smooth): from one view to the next the picture glides. The glide is the plugin's
-- (plugin/glidefx.h, plugin/flight/ViceFlight.cpp, with tests of their own); this side says how long it takes, has
-- the row on the Camera page, and tells the plugin of another in-car view at once.
local H = dofile("tests/support/carsim.lua")
local PLUGIN = '{"version":2,"build":"1.7.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true,"brief":true,"glides":true,"bow":true,"smooth":true}'
local OLDER = PLUGIN:gsub(',"smooth":true', "")
local YES = '{"ok":true,"first":true}'

-- the events of that name since the test began, as tables of their numbers
local function said(name)
  local t = {}
  for _, e in ipairs(fake.emitted) do
    if e.name == "viceunleashed:" .. name then
      local v = {}
      for k, n in e.json:gmatch('"(%w+)":([%d%.e%-]+)') do v[k] = tonumber(n) end
      t[#t + 1] = v
    end
  end
  return t
end
local function last(name) local t = said(name) return t[#t] end
local function near(a, b, what) ok(type(a) == "number" and math.abs(a - b) < 0.002, string.format("%s: %s", what, a)) end
local function label(s)
  for _, d in ipairs(fake.draws) do
    if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return d end
  end
end
local function start(changes, plugin)
  local w = H.sim({config = H.with(changes or {}), pluginJson = plugin or PLUGIN})
  fake.enter(w.car)
  return w
end

test("smooth switching is on as the mod comes: the plugin is told how long a glide takes, and told again", function()
  local w = start()
  w.step(30, 0.6)
  local t = said("smooth")
  ok(#t >= 1 and #t <= 2, "said as the mod starts, not on every frame: " .. #t)
  eq(last("smooth").s, 0.45, "0.45 s as the mod comes")
  w.step(300, 0.6)
  local n = #said("smooth")
  ok(n >= 3 and n <= 6, "and every two seconds or so after that (a plugin put in later hears it): " .. n)
  -- a plugin that says hello (a new one, after its reload) is told at once
  fake.event("viceunleashed:plugin", PLUGIN)
  w.step(1, 0.6)
  eq(#said("smooth"), n + 1, "the plugin says hello: told in that frame")
end)

-- claus, Jan 1, 2:41 PM: "the reverse camera is too aggressive of a switch. It needs to be smoother."
test("the look behind where the game itself turns the view: the plugin is told how long it takes, there and back", function()
  local w = start({cam_smooth = 0.55})
  w.step(30, 0.6)
  near(last("smooth").behind, 0.9625, "one and three quarters of Smooth switching")
  near(last("smooth").ahead, 0.818, "the way back a little quicker")
  fake.reset()
  w = start({cam_smooth = 0.1})
  w.step(30, 0.6)
  near(last("smooth").behind, 0.5, "never under half a second")
  near(last("smooth").ahead, 0.5, "nor the way back")
  fake.reset()
  w = start({cam_smooth = 1.5})
  w.step(30, 0.6)
  near(last("smooth").behind, 1.6, "nor over 1.6 s")
  near(last("smooth").ahead, 1.36, "1.4 s back")
  fake.reset()
  w = start({cam_smooth = 0})
  w.step(30, 0.6)
  eq(last("smooth").behind, nil, "Smooth switching off: the game's own cut, as it was")
  eq(last("smooth").ahead, nil)
end)

test("numbers for the drift camera as it comes in go to the plugin by its names, for tuning while the game runs", function()
  local w = start()
  w.step(30, 0.6)
  eq(last("smooth").arrive, nil, "as the mod comes nothing is said of them: the plugin's own")
  eq(last("smooth").aturn, nil) eq(last("smooth").atimes, nil) eq(last("smooth").ashow, nil)
  fake.reset()
  w = start({cam_arrive_tune = '{base = 0.5, turn = 0.6, wrong = 3}'})
  w.step(30, 0.6)
  eq(last("smooth").arrive, 0.5, "how long its swing round the car takes at the least")
  eq(last("smooth").aturn, 0.6, "and how much longer for half a turn")
  eq(last("smooth").wrong, nil, "what is no number of it isn't said")
  eq(last("smooth").atimes, nil, "what isn't named isn't said") eq(last("smooth").ashow, nil)
  fake.reset()
  w = start({cam_arrive_tune = '{times = 1.5, show = 0}'})
  w.step(30, 0.6)
  eq(last("smooth").atimes, 1.5, "how many of Smooth switching's lengths the glide over to it takes as he gets in")
  eq(last("smooth").ashow, 0, "and whether the game's own picture is put right while it comes in")
  eq(last("smooth").arrive, nil)
  eq(last("smooth").s, 0.45, "with the rest of the word")
  fake.reset()
  w = start({cam_arrive_tune = '{base = "long", turn = 0}'})
  w.step(30, 0.6)
  eq(last("smooth").arrive, nil, "what is no number isn't said")
  eq(last("smooth").aturn, 0, "a 0 is said too")
  fake.reset()
  w = start({cam_arrive_tune = '3'})
  w.step(30, 0.6)
  eq(last("smooth").s, 0.45, "what is no table of numbers is passed over")
end)

test("smooth switching off in config.lua, or the mod off: the plugin is told 0, and glides nothing", function()
  local w = start({cam_smooth = 0})
  w.step(30, 0.6)
  eq(last("smooth").s, 0, "cam_smooth = 0")
  fake.reset()
  w = start({mod_on = false})
  w.step(30, 0.6)
  eq(last("smooth").s, 0, "the mod switched off: nothing of it runs")
end)

test("what config.lua may say: 0 to 1.5 seconds", function()
  local w = start({cam_smooth = 9})
  w.step(30, 0.6)
  eq(last("smooth").s, 1.5, "too long: held to a second and a half")
  fake.reset()
  w = start({cam_smooth = -1})
  w.step(30, 0.6)
  eq(last("smooth").s, 0, "less than nothing: off")
end)

test("the Camera page has it: a slider in steps of 0.05 s, told to the plugin as it moves, and kept", function()
  local w = start()
  w.step(30, 1)
  fake.press("F12")
  w.step(3, 1)
  ok(w.go("Camera >"), "the Camera page")
  ok(label("Smooth switching") and w.has("0.45 s"), "the row, with what it is")
  ok(not w.has("Restart the game"), "this plugin can: no word of a restart")
  w.key("UP", 2)  -- (round to the page's last rows)
  eq(w.hot(), "Smooth switching: 0.45 s", "the last but one")
  local n = #said("smooth")
  w.key("LEFT")
  eq(w.hot(), "Smooth switching: 0.4 s", "a step left")
  eq(last("smooth").s, 0.4, "told")
  ok(#said("smooth") > n, "at once")
  ok(w.store():find('"cam_smooth":0.4', 1, true), "kept: " .. w.store())
  w.key("LEFT", 8)
  eq(w.hot(), "Smooth switching: 0 s", "down to nothing: a cut, as before")
  eq(last("smooth").s, 0, "told")
  w.key("LEFT")
  eq(w.hot(), "Smooth switching: 0 s", "and no further")
  w.key("RIGHT", 40)
  eq(w.hot(), "Smooth switching: 1.5 s", "up to a second and a half, and no further")
end)

test("a plugin from before it: the row says the game has to be started again, unless it is off anyway", function()
  local w = start(nil, OLDER)
  w.step(30, 1)
  fake.press("F12")
  w.step(3, 1)
  ok(w.go("Camera >"), "the Camera page")
  ok(label("Restart the game for smooth switching"), "said under the title")
  w.key("UP", 2)
  w.key("LEFT", 9)
  eq(w.hot(), "Smooth switching: 0 s", "switched off")
  ok(not label("Restart the game for smooth switching"), "then there is nothing to restart for")
end)

test("another in-car view picked: the plugin hears of it with the press, not a fifth of a second later", function()
  local w = start({drift_cam = false, cam_inside = true})
  fake.pad_state = fake.pad_state or {}
  for i = 1, 60 do
    if i % 12 == 1 then fake.event("viceunleashed:view", YES) end
    w.step(1, 0.6)
  end
  eq(last("neck")["in"], 1, "the in-car view is on") eq(last("neck").view, 0, "from the seat")
  -- R1 held, and R3 pressed just after a word went out (so that the next would be 200 ms off)
  fake.pad_state.rb = true
  local n = #said("neck")
  repeat w.step(1, 0.6) until #said("neck") > n
  n = #said("neck")
  fake.pad_state.rs = true
  local frames = 0
  repeat
    w.step(1, 0.6)
    frames = frames + 1
  until last("neck").view == 1 or frames > 30
  ok(frames <= 2, "the hood view is asked for within two frames of the press: " .. frames)
  eq(#said("neck"), n + 1, "in one word")
  fake.pad_state.rb, fake.pad_state.rs = false, false
  w.step(2, 0.6)
  eq(#said("neck"), n + 1, "and then at its usual pace again")
  ok(w.store():find('"neck_view":2', 1, true), "kept: " .. w.store())
end)
