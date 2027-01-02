-- The in-car view (cam_inside): what the mod asks of the plugin and when, the menu's page of it, and the
-- drift camera out of its way while it is there, and back when it isn't. (The movement itself is the plugin's:
-- plugin/test/hook_test.cpp.)
local H = dofile("tests/support/carsim.lua")
local YES, WAIT, NO = '{"ok":true,"first":true}', '{"ok":true,"first":false}', '{"ok":false,"why":"another mod has it"}'
local PLUGIN = '{"version":2,"build":"1.6.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true,"brief":true}'

-- the "viceunleashed:neck" events since the test began
local function asked()
  local t = {}
  for _, e in ipairs(fake.emitted) do
    if e.name == "viceunleashed:neck" then
      local v = {}
      for k, n in e.json:gmatch('"(%w+)":([%d%.e%-]+)') do v[k] = tonumber(n) end
      t[#t + 1] = v
    end
  end
  return t
end
local function last() local t = asked() return t[#t] end

local function start(changes, opts)
  local c = {drift_cam = true, cam_inside = true}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts = opts or {}
  opts.config, opts.pluginJson = H.with(c), opts.pluginJson or PLUGIN
  local w = H.sim(opts)
  fake.enter(w.car)
  return w
end
local function kept(w, name)
  local n = tonumber(w.store():match('"' .. name .. '":(%-?[%d%.]+[eE%+%-%d]*)'))
  return n and tonumber(string.format("%.9g", n))
end
-- driving for N frames, the plugin answering ANSWER five times a second (nil: it says nothing)
local function drive(w, n, answer)
  for i = 1, n do
    if answer and i % 12 == 1 then fake.event("viceunleashed:view", answer) end
    w.step(1, 0.6)
  end
end

test("the in-car view is off as the mod comes: the plugin is asked for nothing", function()
  local w = H.sim({config = H.with({drift_cam = true}), pluginJson = PLUGIN})
  fake.enter(w.car)
  drive(w, 300)
  eq(#asked(), 0, "nothing sent")
  ok(w.camOn(), "the drift camera shows")
end)

test("the in-car view on: first person asked for while driving, with its values, given back outside",
  function()
  local w = start()
  drive(w, 60, YES)
  local a = last()
  eq(a["in"], 1, "asked for")
  eq(a.look, 1, "the head may turn")
  eq(a.velocity, 1.2, "his Neck FX's velocity, 120 %") eq(a.horizon, 0.3, "and horizon lock, 30 %")
  eq(a.slide, 0.6, "and for an older plugin the look into a slide as it was") eq(a.sspeed, 1.5) eq(a.from, 0.75)
  -- (his word, Dec 31: "I don't really want it to turn into the bend ... I don't want it to follow the road")
  eq(a.track, 0, "no track following: it doesn't look at the road")
  eq(a.steer, 0, "nor with the front wheels")
  eq(a.inertia, 1, "the head by inertia") eq(a.smooth, 1, "smoothed")
  local n = #asked()
  drive(w, 60, YES)
  local more = #asked() - n
  ok(more >= 4 and more <= 6, "about five times a second: " .. more)
  fake.enter(nil)
  w.step(3, 0)
  eq(last()["in"], 0, "out of the car: given back")
  n = #asked()
  w.step(120, 0)
  eq(#asked(), n, "said once")
end)

test("the drift camera waits while the in-car view is there, and is back when it is switched off", function()
  local w = start()
  drive(w, 200, YES)
  ok(not w.camOn(), "no script camera: the game's own first person shows")
  ok(w.starts() <= 1, "the drift camera didn't come and go: " .. w.starts())
  local starts = w.starts()
  fake.press("F12")
  w.step(2, 1)
  -- (his word, Dec 23: the switch on the main page, its settings a page of their own, as the drift camera's)
  ok(w.go("Camera >", "Car camera >") and w.label("Look into slides %"), "its settings are there while it is on")
  fake.event("viceunleashed:view", YES)
  ok(w.click("In-car view"), "switched off, on the main page")
  ok(not w.label("Look into slides %"), "and the settings are gone")
  w.step(20, 1)
  eq(last()["in"], 0, "given back")
  fake.event("viceunleashed:view", '{"ok":true,"first":false,"back":true}')
  w.step(3, 1)
  ok(w.camOn() and w.starts() == starts + 1, "the drift camera is back as soon as the game is in third person")
end)

-- his report, Dec 23, 12:28 AM: "For some reason, I'm stuck on first person." The drift camera had come on before the
-- game was out of first person, and the game stayed in it underneath.
test("switched off, the drift camera waits for the plugin's word that the game is in third person again", function()
  local w = start()
  drive(w, 200, YES)
  local starts = w.starts()
  fake.press("F12")
  w.step(2, 1)
  fake.event("viceunleashed:view", YES)
  ok(w.click("In-car view"), "switched off")
  w.step(20, 1)
  eq(last()["in"], 0, "given back")
  ok(not w.camOn() and w.starts() == starts, "no drift camera yet: the game's own view shows")
  fake.event("viceunleashed:view", '{"ok":true,"first":false,"back":true}')
  w.step(3, 1)
  ok(w.camOn() and w.starts() == starts + 1, "the plugin says third person: the drift camera is back")
  -- a plugin that never says so: a second at most
  ok(w.click("In-car view"), "on again")
  drive(w, 60, YES)
  ok(not w.camOn(), "the in-car view again")
  fake.event("viceunleashed:view", YES)
  ok(w.click("In-car view"), "and off")
  w.step(30, 1)
  ok(not w.camOn(), "half a second: still waiting")
  w.step(45, 1)
  ok(w.camOn(), "after a second the drift camera comes all the same")
end)

-- his words, Dec 23: "different cameras, like one front hood mounted, like Gran Turismo maybe, and then another like in
-- front of the bumper"
test("the view (seat, hood, bumper) is kept and sent to the plugin", function()
  local w = start()
  drive(w, 30, YES)
  eq(last().view, 0, "as it comes: the driver's seat")
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  local function key(k, n)
    for _ = 1, n or 1 do fake.key(k, true) w.step(1, 1) fake.key(k, false) w.step(1, 1) end
  end
  key("DOWN")  -- (the camera is the page's first row, the view its second)
  key("RIGHT")
  ok(w.label("View: Hood"), "a step right: the hood view")
  drive(w, 15, YES)
  eq(last().view, 1, "sent") eq(last().up, 0, "with the hood view's own height") eq(last().fwd, 0, "and forward")
  key("RIGHT")
  ok(w.label("View: Bumper"), "then the bumper view")
  drive(w, 15, YES)
  eq(last().view, 2, "sent")
  ok(w.store():find('"neck_view":3', 1, true), "kept: " .. w.store())
  ok(w.has("Height") and w.has("Forward"), "where the bumper view sits")
  ok(not w.has("Look into slides") and not w.has("Inertia") and not w.has("Head and position"),
    "and nothing that does nothing in a fixed view")
end)

-- his words, Jan 2, with a picture of his Neck FX settings in Assetto Corsa: "See if we can make this, implement that into
-- our in-cam inertia camera. And we can remove all the other options as like the standard value ones and stuff."
test("one in-car camera: no presets, four rows and the head's page, kept and sent on", function()
  local w = start()
  drive(w, 30, YES)
  fake.press("F12")
  w.step(2, 1)
  local before = w.store()
  ok(w.click("In-car view settings >"), "its page")
  w.step(2, 1)
  for _, l in ipairs({"Camera: In-car", "View: Driver's seat", "Look into slides: 120 %", "Inertia: 100 %",
    "Smoothing: 100 %", "Horizon lock: 30 %", "Head and position >", "Back"}) do ok(w.label(l), "on the page: " .. l) end
  ok(not w.has("Preset") and not w.has("Following") and not w.has("Reset presets"), "the presets and what only they had are gone")
  eq(w.store(), before, "looking at the page changes nothing")
  local function key(k, n)
    for _ = 1, n or 1 do fake.key(k, true) w.step(1, 1) fake.key(k, false) w.step(1, 1) end
  end
  key("DOWN", 2) key("RIGHT", 2)
  drive(w, 15, YES)
  eq(last().velocity, 1.3, "two steps up: 130 %, and the plugin is told")
  ok(w.store():find('"neck_velocity":1.3', 1, true), "kept: " .. w.store())
  key("DOWN", 3) key("LEFT", 9)
  drive(w, 15, YES)
  eq(last().horizon, 0, "no horizon lock")
  ok(w.click("Head and position >"), "the head's page")
  w.step(2, 1)
  for _, l in ipairs({"Lean in corners: 100 %", "Head tilt: 100 %", "Braking and power: 100 %", "Bumps: 100 %"}) do
    ok(w.label(l), "on it: " .. l)
  end
  ok(w.has("Seat height") and w.has("Seat forward"), "and the seat's place")
end)

test("the plugin can't: the drift camera carries on, and the player is told why, once", function()
  local w = start()
  drive(w, 600, NO)
  ok(w.camOn(), "the drift camera shows")
  eq(w.starts(), 1, "without a break")
  eq(w.count("the in-car view isn't there: another mod has it"), 1, "one line in the log")
  ok(fake.noted("no in-car view: another mod has it"), "and on the screen")
  fake.press("F12")
  w.step(2, 1)
  w.click("In-car view settings >")
  ok(w.click("Back") and w.label("Not working: ViceHook.log says why"), "the page before says so too")
end)

-- (Both views are the plugin's since 1.6.0: without it, or with an older one, the game's own camera shows.)
test("an older ViceUnleashed.asi, and none at all: the game's own camera, and the log says why, once", function()
  local w = start(nil, {pluginJson = '{"version":2,"build":"1.5.0","hooked":true}'})
  drive(w, 400)
  ok(not w.camOn() and w.starts() == 0, "neither view: the game's own camera")
  eq(#w.st.cams, 0, "and no script camera")
  eq(w.count("no drift camera (the ViceUnleashed.asi in the game's memory is an older one: start the game again)"), 1,
    "and why there is no drift camera, once")
  fake.reset()
  w = start(nil, {plugin = false})
  drive(w, 400)
  ok(not w.camOn() and #w.st.cams == 0, "no plugin: the game's own camera")
  drive(w, 1700)  -- (the plugin is asked for over half a minute)
  ok(not w.camOn() and #w.st.cams == 0, "and it stays the game's own")
  eq(w.count("ViceUnleashed.asi didn't answer: no rev limiter, no drift camera, no in-car view"), 1, "the log says what is missing")
  eq(w.count("no drift camera (ViceUnleashed.asi is missing)"), 1, "and why there is no drift camera, once")
end)

test("the game stays in third person: the drift camera is back after four seconds, and waits again once it's there",
  function()
  local w = start()
  drive(w, 180, WAIT)
  ok(not w.camOn(), "waiting for first person")
  drive(w, 180, WAIT)
  ok(w.camOn(), "the drift camera is back")
  eq(w.count("the game stays in third person"), 1, "said once")
  drive(w, 30, YES)
  ok(not w.camOn(), "first person after all: the drift camera waits")
end)

test("the head doesn't turn with the phone out or while aiming; L1 as the clutch isn't aiming", function()
  local w = start({clutch = true})
  local aiming = false
  fake.natives["PLAYER::GET_PLAYER_INDEX"] = function() return 7 end
  fake.natives["PLAYER::IS_PLAYER_FREE_AIMING"] = function() return aiming end
  drive(w, 30, YES)
  fake.phone_open = true
  drive(w, 2, YES)
  eq(last().look, 0, "the phone out: no look, said on the very frame")
  fake.phone_open = false
  drive(w, 2, YES)
  eq(last().look, 1, "put away: it looks again")
  aiming = true
  drive(w, 30, YES)
  eq(last().look, 1, "a weapon held at the wheel isn't aimed")
  fake.pad_state.lb = true
  drive(w, 30, YES)
  eq(last().look, 1, "nor with the clutch in")
  fake.pad_state.lb, fake.pad_state.rb = false, true
  drive(w, 2, YES)
  eq(last().look, 0, "aimed: no look")
end)

test("race mode and a drift camera that is off don't matter to it; bikes are left alone", function()
  local w = start({race = true, drift_cam = false})
  drive(w, 30, YES)
  eq(last()["in"], 1, "race mode")
  fake.reset()
  w = start(nil, {bike = true})
  drive(w, 60, YES)
  eq(#asked(), 0, "no in-car view on a bike")
  fake.reset()
  w = start({mod_on = false})
  drive(w, 60, YES)
  eq(#asked(), 0, "nor with the whole mod off")
end)

-- claus, Dec 24, on the hood and the bumper camera: "if the phone comes up, you can't see it"
test("the phone out: whichever of the mod's cameras is on gives way to the game's own, and is back when it is away",
  function()
  for view = 1, 3 do
    fake.reset()
    local w = start({drift_cam = false, neck_view = view})
    drive(w, 60, YES)
    eq(last()["in"], 1, "view " .. view .. ": on")
    fake.phone_open = true
    w.step(1, 0.6)
    eq(last()["in"], 0, "given back in the frame the phone comes out")
    fake.event("viceunleashed:view", '{"ok":true,"first":false,"back":true}')
    local n = #asked()
    drive(w, 200)
    eq(#asked(), n, "and not asked for while it is out")
    ok(not w.camOn(), "nor is there another camera of the mod's")
    fake.phone_open = false
    w.step(1, 0.6)
    eq(last()["in"], 1, "the phone away: asked for again at once")
    eq(last().view, view - 1, "the same one")
    drive(w, 60, YES)
    ok(w.store():find("cam_inside", 1, true) == nil, "no setting was changed for it")
  end
end)

test("the game paused: the in-car view is still asked for, so it is there when the pause ends", function()
  local w = start()
  local function run(n)  -- (the game's clock runs)
    for i = 1, n do
      fake.game_time = fake.game_time + 16
      if i % 12 == 1 then fake.event("viceunleashed:view", YES) end
      w.step(1, 0.6)
    end
  end
  run(60)
  local n = #asked()
  w.step(90, 0)  -- it stops: paused, or the map
  ok(#asked() >= n + 5 and last()["in"] == 1, "asked for all through it")
  run(5)
  eq(last()["in"], 1, "and after it")
  ok(not w.camOn(), "and no drift camera in between")
end)

-- his words, Dec 31: "In person car neckfx can use some smoothing"; "I don't really want it to turn into the bend. I
-- just want it to be like an inertia based on how hard it's being swing ... I don't want it to follow the road"; "we'll
-- probably can get rid of all the different options that there were, like standard, rally, drift, and then it could
-- just be just one good one. And then also the hood cam and the front bumper one shouldn't have any of the swings"
local NEWER = PLUGIN:sub(1, -2) .. ',"inertia":true,"velocity":true}'
local function tipShown(s)
  for _, d in ipairs(fake.draws) do
    if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return true end
  end
  return false
end
local function key(w, k, n)
  for _ = 1, n or 1 do fake.key(k, true) w.step(1, 1) fake.key(k, false) w.step(1, 1) end
end

test("a store with the old presets in it: they are let go, and what is still a setting is kept", function()
  local STORE = '{"presets":{"sel":"Rally","own":{"Rally":{"neck_bumps":1.2}}},"menu":{"neck_slide":true,' ..
    '"neck_slide_amount":0.9,"neck_track":true,"neck_track_amount":0.6,"neck_steering":0.7,"neck_lean":0.75,' ..
    '"neck_seat_height":-0.09,"neck_view":3,"cam_inside":true}}'
  local w = start(nil, {store = STORE, pluginJson = NEWER})
  drive(w, 30, YES)
  local m = last()
  eq(m.velocity, 1.2, "his look into slides") eq(m.inertia, 1, "the head by inertia") eq(m.track, 0, "no look into the bend")
  eq(m.steer, 0, "nor with the wheels") eq(m.slide, 0.6, "none of the preset's numbers") eq(m.lean, 0.75, "the lean is kept")
  eq(m.view, 2, "and his view")
  ok(not w.store():find('"presets"', 1, true), "the presets are out of the store: " .. w.store())
  eq(kept(w, "neck_seat_height"), -0.09, "his seat height is kept")
end)

test("the smoothing, on the in-car view's page; the fixed hood view has only its place", function()
  local w = start(nil, {pluginJson = NEWER})
  drive(w, 30, YES)
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  ok(w.label("Smoothing: 100 %"), "a row of its own, at 100")
  key(w, "DOWN", 4)
  eq(w.hot(), "Smoothing: 100 %")
  ok(tipShown("How softly the head moves"), "with what it does")
  key(w, "RIGHT", 4)
  drive(w, 15, YES)
  eq(last().smooth, 1.2, "four steps up: 120 %, and the plugin is told")
  key(w, "LEFT", 30)
  drive(w, 15, YES)
  eq(last().smooth, 0, "down to none")
  ok(w.store():find('"neck_smooth":0', 1, true), "kept: " .. w.store())
  ok(w.click("Head and position >"), "the head's page")
  w.step(2, 1)
  ok(w.label("Lean in corners: 100 %"), "the head's four")
  ok(w.click("Back"), "back")
  w.step(2, 1)
  for _ = 1, 9 do if not (w.hot() or ""):find("^View") then w.key("UP") end end
  key(w, "RIGHT")
  ok(w.label("View: Hood"), "the hood view: " .. tostring(w.hot()))
  ok(w.has("Height") and w.has("Forward") and not w.has("Smoothing") and not w.has("Look into"), "only its place")
end)

test("a plugin from before the look into slides: the row's own tip says to restart", function()
  local w = start()  -- (PLUGIN: a hello without it)
  drive(w, 30, YES)
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  key(w, "DOWN", 2)
  eq(w.hot(), "Look into slides: 120 %")
  ok(tipShown("Restart the game once: the plugin in its memory is an older one"), "said on the row")
end)

test("the head by inertia's own numbers, from config.lua, go with what the plugin is told", function()
  local w = start({neck_tune = '{swing = 0.1, lean = 0.02, hold = "a lot", bogus = 3}'}, {pluginJson = NEWER})
  drive(w, 30, YES)
  local m = last()
  eq(m.qswing, 0.1, "the lag") eq(m.qlean, 0.02, "the lean")
  eq(m.qhold, nil, "not a number: not said") eq(m.qbogus, nil, "none of its: not said") eq(m.qtilt, nil, "not named: not said")
  w = start(nil, {pluginJson = NEWER})
  drive(w, 30, YES)
  m = last()
  eq(m.qswing, nil, "none in config.lua: none said, the plugin's own") eq(m.qslow, nil)
  eq(m.qbrake, 0.004, "braking hardly moves the head, in an older plugin too") eq(m.qpower, 0.002) eq(m.qnod, 0.002)
  eq(m.qbob, 0.002, "nor do bumps")
  w = start({neck_tune = '{slow = 18, full = 54, brake = 0.02}'}, {pluginJson = NEWER})
  drive(w, 30, YES)
  m = last()
  eq(m.qslow, 5, "km/h in config.lua, m/s to the plugin") eq(m.qfull, 15) eq(m.qbrake, 0.02, "his own number goes first")
end)
