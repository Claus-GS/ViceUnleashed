-- The in-car view (cam_inside): what the mod asks of the plugin and when, the menu's page of NeckFX's options, and the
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

test("the in-car view on: first person asked for while driving, with the preset Inertia's values, given back outside",
  function()
  local w = start()
  drive(w, 60, YES)
  local a = last()
  eq(a["in"], 1, "asked for")
  eq(a.look, 1, "the head may turn")
  eq(a.slide, 0.6, "slide following amount")
  -- (his word, Dec 31: "I don't really want it to turn into the bend ... I don't want it to follow the road")
  eq(a.track, 0, "no track following: it doesn't look at the road")
  eq(a.steer, 0, "nor with the front wheels")
  eq(a.inertia, 1, "the head by inertia") eq(a.smooth, 1, "smoothed")
  eq(a.far, 20, "track following distance")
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
  ok(w.go("Camera >", "Car camera >") and w.label("Preset"), "its settings are there while it is on")
  fake.event("viceunleashed:view", YES)
  ok(w.click("In-car view"), "switched off, on the main page")
  ok(not w.label("Preset"), "and the settings are gone")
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
-- front of the bumper"; "a slider system that you can change between presets, and it has like a racing mode, a
-- drifting mode"; "how fast the camera"
test("the view (seat, hood, bumper), the presets and the follow speeds are kept and sent to the plugin", function()
  local w = start()
  drive(w, 30, YES)
  local m = last()
  eq(m.view, 0, "as it comes: the driver's seat")
  eq(m.sspeed, 1.5, "Inertia's slide speed") eq(m.from, 0.75, "and dead zone")
  eq(m.tspeed, 1, "track speed") eq(m.stspeed, 1, "steering speed")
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
  ok(w.label("View: Bumper"), "then the bumper view, and no further")
  drive(w, 15, YES)
  eq(last().view, 2, "sent")
  ok(w.store():find('"neck_view":3', 1, true), "kept: " .. w.store())
  ok(w.label("Height: 0") or w.label("Height: 0.00 m") or w.has("Height"), "where the bumper view sits")
  ok(w.has("Forward") and not w.has("Preset") and not w.has("Following") and not w.has("Head and position"),
    "and nothing that does nothing in a fixed view")
  -- the presets, the calmest first
  key("LEFT", 2)
  key("DOWN")
  ok(w.label("Preset: Inertia"), "as it comes: Inertia, the first one")
  drive(w, 15, YES)
  eq(last().inertia, 1, "with the head by inertia") eq(last().track, 0, "and no look at the road")
  key("RIGHT", 4)
  ok(w.label("Preset: Rally"), "four steps right")
  drive(w, 15, YES)
  m = last()
  eq(m.slide, 0.6, "Rally: slide amount") eq(m.sspeed, 1.5, "slide speed") eq(m.from, 0.75, "slide start")
  eq(m.far, 15, "track distance") eq(m.bumps, 1.5, "bumps") eq(m.view, 0, "the view is left alone")
  eq(m.track, 0.6, "NeckFX's track following") eq(m.inertia, 0, "and NeckFX's own movement: no inertia")
  for _ = 1, 5 do if not w.label("Preset: Drift, sharp") then key("RIGHT") end end
  ok(w.label("Preset: Drift, sharp"), "the last one")
  drive(w, 15, YES)
  m = last()
  eq(m.slide, 1, "Drift, sharp: all of the slide") eq(m.sspeed, 4, "four times as fast") eq(m.from, 0, "from its start")
  eq(m.track, 0, "no track following") eq(m.steer, 1.2, "the steering instead") eq(m.stspeed, 2, "twice as fast")
  for _ = 1, 9 do if not w.label("Preset: Steady") then key("LEFT") end end
  ok(w.label("Preset: Steady"), "the calmest one")
  drive(w, 15, YES)
  m = last()
  eq(m.slide, 0, "Steady: no look") eq(m.track, 0, "at all") eq(m.steer, 0, "of any kind")
  eq(m.lean, 0, "and no lean") eq(m.bumps, 0, "or bumps")
  ok(w.store():find('"neck_slide":false', 1, true) and w.store():find('"neck_lean":0', 1, true), "kept: " .. w.store())
  -- a value of the player's own: none of the presets
  ok(w.click("Head and position >"), "the head's page")
  w.step(2, 1)
  ok(w.has("Lean in corners") and w.has("Seat height"), "the seat's own rows")
  ok(w.click("Back"), "back")
  w.step(2, 1)
  ok(w.click("Following >"), "the following page")
  w.step(2, 1)
  ok(w.click("Slide following"), "slide following ticked")
  ok(w.click("Back"), "back")
  w.step(2, 1)
  -- (his word, Dec 23, 1:06 AM: "the user can save their own preferred settings on the category they've selected")
  ok(w.label("Preset: Steady (yours)"), "the player's own value is this preset's own: still Steady, marked")
  ok(w.store():find('"sel":"Steady"', 1, true) and w.store():find('"own":{"Steady":{"neck_slide":true}}', 1, true),
    "kept with the preset: " .. w.store())
  drive(w, 15, YES)
  eq(last().slide, 0.5, "and in force: the slide look is on")
  key("UP", 2) key("RIGHT")  -- (Back left the cursor on "Following >", two rows under Preset)
  ok(w.label("Preset: Race"), "a step right: the next preset, with its own values")
  drive(w, 15, YES)
  eq(last().slide, 0.3, "Race's slide amount") eq(last().lean, 0.5, "and lean")
  key("LEFT")
  ok(w.label("Preset: Steady (yours)"), "and back: Steady as he left it")
  drive(w, 15, YES)
  eq(last().slide, 0.5, "the slide look on again") eq(last().lean, 0, "the rest Steady's")
  ok(w.store():find('"neck_slide":true', 1, true), "the menu's values with it: " .. w.store())
end)

test("each preset keeps the player's own changes through a reload; Reset presets takes two presses",
function()
  local w = start()
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  ok(w.label("Preset: Inertia") and not w.has("(yours)"), "as it comes: Inertia, nothing of the player's")
  ok(not w.store():find('"presets"', 1, true), "and opening the page keeps nothing: " .. w.store())
  ok(w.click("Head and position >"), "the head's page")
  w.step(2, 1)
  local function key(k, n)
    for _ = 1, n or 1 do fake.key(k, true) w.step(1, 1) fake.key(k, false) w.step(1, 1) end
  end
  key("LEFT", 2)  -- (the first row: Inertia %, 100 to 90)
  ok(w.click("Back"), "back")
  w.step(2, 1)
  ok(w.label("Preset: Inertia (yours)"), "Inertia with his share of it")
  ok(w.store():find('"own":{"Inertia":{"neck_inertia":0.9', 1, true), "kept: " .. w.store())
  -- the mod loaded again (a game restart): the same preset, the same values
  fake.reload()
  fake.event("viceunleashed:plugin", PLUGIN)
  w.step(5, 1)
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page again")
  w.step(2, 1)
  ok(w.label("Preset: Inertia (yours)"), "after a reload: still his")
  drive(w, 15, YES)
  eq(last().inertia, 0.9, "and in force")
  -- the reset, at the bottom: one press asks, the second does it
  ok(w.click("Reset presets"), "the reset, pressed once")
  ok(w.label("Sure? Press again") and w.label("Preset: Inertia (yours)"), "asks, and nothing is lost yet")
  ok(w.click("Sure? Press again"), "pressed again")
  w.step(2, 1)
  ok(w.label("Preset: Inertia") and not w.has("(yours)"), "every preset as it came")
  ok(w.label("Reset presets"), "the button as it was")
  ok(not w.store():find('"own"', 1, true), "nothing of his kept: " .. w.store())
  drive(w, 15, YES)
  -- (the stand-in runs the mod from before the reload on beside the new one, and it still sends his: either may be last)
  local all = asked()
  ok(all[#all].inertia == 1 or all[#all - 1].inertia == 1, "the whole of the inertia again")
  -- one press alone, left: nothing happens
  ok(w.click("Head and position >"), "the head's page")
  w.step(2, 1)
  key("LEFT", 2)
  ok(w.click("Back"), "back")
  w.step(2, 1)
  ok(w.click("Reset presets"), "pressed once")
  w.step(60 * 6, 1)
  ok(w.label("Reset presets") and w.label("Preset: Inertia (yours)"), "six seconds on: not asked any more")
  -- the main page's Reset to config.lua takes the presets' own values with the rest
  ok(w.home(), "the main page")
  w.step(2, 1)
  ok(w.click("Reset all settings"), "Reset all settings")
  ok(w.store():find('"presets"', 1, true), "one press: the presets' own values still kept")
  ok(w.click("Sure? Press again"), "pressed again")
  w.step(2, 1)
  ok(not w.store():find('"presets"', 1, true) and not w.store():find('"menu"', 1, true), "nothing kept: " .. w.store())
end)

test("settings from before the presets kept their own: the nearest preset takes them (his Rally of Dec 23), " ..
  "and Inertia is the one picked", function()
  -- Rally with track following off and the steering following turned up and slowed, kept in the menu's store by the
  -- version before, which showed it as "Custom"
  local w = start(nil, {store = '{"menu":{"neck_slide":true,"neck_slide_amount":0.6,"neck_slide_speed":1.5,' ..
    '"neck_slide_from":0.75,"neck_track":false,"neck_track_amount":0.6,"neck_track_speed":1.5,' ..
    '"neck_track_distance":15,"neck_steering":1.0,"neck_steer_speed":0.25,"neck_lean":0.75,"neck_tilt":0.5,' ..
    '"neck_push":0.75,"neck_bumps":1.5}}'})
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  ok(w.label("Preset: Inertia"), "kept before there was Inertia: Inertia is the one picked")
  drive(w, 15, YES)
  eq(last().inertia, 1, "in force") eq(last().steer, 0, "with nothing that turns into the bend")
  local function key(k, n)
    for _ = 1, n or 1 do fake.key(k, true) w.step(1, 1) fake.key(k, false) w.step(1, 1) end
  end
  key("DOWN", 2) key("RIGHT", 4)
  ok(w.label("Preset: Rally (yours)"), "Rally, four steps along, with what he changed in it")
  drive(w, 15, YES)
  local m = last()
  eq(m.track, 0, "his: no track following") eq(m.steer, 1, "the steering instead") eq(m.stspeed, 0.25, "slowed")
  eq(m.sspeed, 1.5, "the rest Rally's") eq(m.inertia, 0, "and no inertia: what he kept knew none")
  key("RIGHT") key("LEFT")
  ok(w.label("Preset: Rally (yours)"), "to Drift and back: still there")
  drive(w, 15, YES)
  eq(last().stspeed, 0.25, "with his values")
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

-- (with config.lua set to NeckFX's own values, the preset Standard: a config.lua of the player's is left as it is)
local NECKFX = {neck_slide_amount = 0.5, neck_slide_speed = 1, neck_slide_from = 1, neck_track = true,
  neck_steering = 0.7, neck_inertia = 0}
test("the in-car view's page: NeckFX's options, in percent as NeckFX shows them, kept and sent on", function()
  local w = start(NECKFX)
  drive(w, 30, YES)
  fake.press("F12")
  w.step(2, 1)
  local before = w.store()
  ok(w.click("In-car view settings >"), "its rows")
  for _, l in ipairs({"Car camera", "Camera: In-car", "View: Driver's seat", "Preset: Standard", "Following >", "Head and position >",
    "Back"}) do ok(w.label(l), "on the page: " .. l) end
  -- (his word, Dec 23: "make the in-car view camera settings a sub menu within the sub menu, to fit stuff")
  ok(w.click("Following >"), "the settings have a page of their own inside it")
  w.step(2, 1)
  for _, l in ipairs({"Following", "Slide following", "Slide amount %", "Slide speed %",
    "Slide starts at %", "Track following", "Track amount %", "Track speed %", "Track distance", "Back"}) do
    ok(w.label(l), "on the page: " .. l)
  end
  ok(not w.label("Steering following"), "steering following only without track following, as in NeckFX")
  ok(w.label("Slide amount: 50 %") and w.label("Track amount: 70 %") and w.label("Track distance: 20 m"), "NeckFX's own values")
  eq(w.store(), before, "looking at the page changes nothing")
  local function right(n)
    for _ = 1, n do fake.key("RIGHT", true) w.step(1, 1) fake.key("RIGHT", false) w.step(1, 1) end
  end
  local function down(n)
    for _ = 1, n do fake.key("DOWN", true) w.step(1, 1) fake.key("DOWN", false) w.step(1, 1) end
  end
  down(1)
  right(4)
  drive(w, 15, YES)
  eq(last().slide, 0.7, "four steps up: 70 %")
  eq(math.floor((tonumber(w.store():match('"neck_slide_amount":([%d%.]+)')) or 0) * 1000 + 0.5), 700, "and kept")
  down(6)
  right(2)
  drive(w, 15, YES)
  eq(last().far, 30, "the distance goes by 5 m")
  right(9)
  drive(w, 15, YES)
  eq(last().far, 40, "no further than NeckFX's 40")
  ok(w.click("Track following"), "track following off")
  ok(w.label("Steering following") and not w.label("Track distance"), "then steering following is there")
  drive(w, 15, YES)
  eq(last().track, 0, "the plugin is told")
  eq(last().steer, 0.7, "and follows the steering")
  ok(w.click("Slide following"), "slide following off")
  drive(w, 15, YES)
  eq(last().slide, 0, "off")
  ok(not w.label("Slide amount %"), "its amount goes with it")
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
local NEWER = PLUGIN:sub(1, -2) .. ',"inertia":true}'
local function tipShown(s)
  for _, d in ipairs(fake.draws) do
    if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return true end
  end
  return false
end
local function key(w, k, n)
  for _ = 1, n or 1 do fake.key(k, true) w.step(1, 1) fake.key(k, false) w.step(1, 1) end
end

test("his store from before Inertia (Rally, with a value of his own): Inertia is picked once, and Rally is kept",
function()
  local STORE = '{"presets":{"sel":"Rally","own":{"Rally":{"neck_bumps":1.2}}},"menu":{"neck_slide":true,' ..
    '"neck_slide_amount":0.6,"neck_slide_speed":1.5,"neck_slide_from":0.75,"neck_track":true,"neck_track_amount":0.6,' ..
    '"neck_track_speed":1.5,"neck_track_distance":15,"neck_steering":0.7,"neck_steer_speed":1,"neck_lean":0.75,' ..
    '"neck_tilt":0.5,"neck_push":0.75,"neck_bumps":1.2,"neck_view":3}}'
  local w = start(nil, {store = STORE, pluginJson = NEWER})
  eq(w.count("the in-car view's preset is Inertia now (it was Rally"), 1, "said in the log, once")
  drive(w, 30, YES)
  local m = last()
  eq(m.inertia, 1, "the head by inertia") eq(m.track, 0, "no look into the bend") eq(m.steer, 0, "nor with the wheels")
  eq(m.slide, 0.6, "the slide still swings it") eq(m.smooth, 1, "smoothed") eq(m.view, 2, "his view is left alone")
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  key(w, "DOWN") key(w, "LEFT", 2)  -- (the presets are the seat's: his view is the bumper)
  ok(w.label("Preset: Inertia") and not w.has("Inertia (yours)"), "Inertia, as built")
  ok(w.store():find('"sel":"Inertia"', 1, true) and w.store():find('"Rally":{"neck_bumps":1.2}', 1, true) and
     w.store():find('"inertia":true', 1, true), "kept, with his Rally: " .. w.store())
  key(w, "DOWN") key(w, "RIGHT", 4)
  ok(w.label("Preset: Rally (yours)"), "his Rally is four steps along")
  drive(w, 15, YES)
  m = last()
  eq(m.track, 0.6, "as he had it: track following") eq(m.bumps, 1.2, "his bumps") eq(m.inertia, 0, "NeckFX's movement")
  -- he may want it back: then it stays
  fake.reload()
  fake.event("viceunleashed:plugin", NEWER)
  w.step(5, 1)
  eq(w.count("the in-car view's preset is Inertia now"), 1, "after a reload: not picked over his choice again")
  drive(w, 15, YES)
  local all = asked()
  ok(all[#all].inertia == 0 and all[#all].track == 0.6, "Rally still in force")
end)

-- a number the store keeps under KEY (the first one: the menu's own; what config.lua said then is kept as a text)
local function kept(w, name)
  local n = tonumber(w.store():match('"' .. name .. '":(%-?[%d%.]+[eE%+%-%d]*)'))
  return n and tonumber(string.format("%.9g", n))
end

-- His store as it was on Dec 31, from this version's test builds: the menu kept beside each value what config.lua said
-- then. The update's config.lua says other things of five of them (the Inertia preset's), which is no edit of his.
test("his store of Dec 31, kept by a test build of this version: the update's config.lua isn't taken for his edit",
function()
  local STORE = '{"presets":{"sel":"Rally"},"menu":{"neck_bumps":1.5,"neck_lean":0.75,"neck_push":0.75,' ..
    '"neck_seat_height":-0.09,"neck_slide":true,"neck_slide_amount":0.6,"neck_slide_from":0.75,' ..
    '"neck_slide_speed":1.5,"neck_steer_speed":1,"neck_steering":0.7,"neck_tilt":0.5,"neck_track":true,' ..
    '"neck_track_amount":0.6,"neck_track_distance":15,"neck_track_speed":1.5,"neck_view":3,"cam_inside":true,' ..
    '"_version":"1.7.0","_file":{"neck_bumps":"n:1","neck_lean":"n:1","neck_push":"n:1","neck_seat_height":"n:0",' ..
    '"neck_slide":"b:true","neck_slide_amount":"n:0.5","neck_slide_from":"n:1","neck_slide_speed":"n:1",' ..
    '"neck_steer_speed":"n:1","neck_steering":"n:0.7","neck_tilt":"n:1","neck_track":"b:true",' ..
    '"neck_track_amount":"n:0.7","neck_track_distance":"n:20","neck_track_speed":"n:1","neck_view":"n:1",' ..
    '"cam_inside":"b:false"}}}'
  local w = H.sim({config = H.with({drift_cam = true}), store = STORE, pluginJson = NEWER})
  fake.enter(w.car)
  eq(w.count("was changed since the menu set it"), 0, "nothing of the file's is taken for an edit")
  eq(w.count("the in-car view's preset is Inertia now (it was Rally"), 1, "Inertia is picked, once")
  drive(w, 30, YES)
  local m = last()
  eq(m.inertia, 1, "the head by inertia") eq(m.track, 0, "no look into the bend") eq(m.steer, 0, "nor with the wheels")
  eq(m.slide, 0.6, "the slide swings it") eq(m.view, 2, "his bumper view is left alone")
  eq(kept(w, "neck_seat_height"), -0.09, "and his seat height is kept")
  fake.press("F12")
  w.step(2, 1)
  ok(not w.has("config.lua's new"), "no note about config.lua")
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  key(w, "DOWN") key(w, "LEFT", 2)
  ok(w.label("Preset: Inertia") and not w.has("Inertia (yours)"), "Inertia, as built")
  key(w, "DOWN") key(w, "RIGHT", 4)
  ok(w.label("Preset: Rally") and not w.has("Rally (yours)"), "his Rally is four steps along, as it was built")
  drive(w, 15, YES)
  m = last()
  eq(m.track, 0.6, "Rally's track following") eq(m.bumps, 1.5, "its bumps")
  -- (the steering following is sent only while track following is off)
  eq(kept(w, "neck_steering"), 0.7, "its steering following") eq(kept(w, "neck_track_distance"), 15, "and 15 m")
  eq(m.inertia, 0, "NeckFX's movement")
  -- a line he edits after this is his edit, and wins, as ever
  key(w, "LEFT", 4)
  w.step(2, 1)
  ok(w.label("Preset: Inertia"), "Inertia again")
  fake.files["config.lua"] = fake.files["config.lua"]:gsub("neck_slide_amount = 0.6,", "neck_slide_amount = 0.9,")
  fake.reload()
  fake.event("viceunleashed:plugin", NEWER)
  w.step(5, 1)
  eq(w.count("config.lua's neck_slide_amount was changed since the menu set it"), 1, "his edit is told")
  drive(w, 15, YES)
  local all = asked()
  eq(all[#all].slide, 0.9, "and used")
end)

test("the smoothing, on the in-car view's page; the fixed hood view has only its place", function()
  local w = start(nil, {pluginJson = NEWER})
  drive(w, 30, YES)
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  ok(w.label("Smoothing: 100 %"), "a row of its own, at 100")
  key(w, "DOWN", 3)
  eq(w.hot(), "Smoothing: 100 %")
  ok(tipShown("How softly the head moves. 0: as it was"), "with what it does")
  key(w, "RIGHT", 4)
  drive(w, 15, YES)
  eq(last().smooth, 1.2, "four steps up: 120 %, and the plugin is told")
  key(w, "LEFT", 30)
  drive(w, 15, YES)
  eq(last().smooth, 0, "down to none")
  ok(w.store():find('"neck_smooth":0', 1, true), "kept: " .. w.store())
  ok(w.click("Head and position >"), "the head's page")
  w.step(2, 1)
  ok(w.label("Inertia: 100 %") and w.label("Lean in corners: 100 %"), "the inertia's share, over the head's four")
  ok(w.click("Back"), "back")
  w.step(2, 1)
  for _ = 1, 9 do if not (w.hot() or ""):find("^View") then w.key("UP") end end
  key(w, "RIGHT")
  ok(w.label("View: Hood"), "the hood view: " .. tostring(w.hot()))
  ok(w.has("Height") and w.has("Forward") and not w.has("Smoothing") and not w.has("Following"), "only its place")
end)

test("a plugin from before the smoothing: the row's own tip says to restart", function()
  local w = start()  -- (PLUGIN: a hello without it)
  drive(w, 30, YES)
  fake.press("F12")
  w.step(2, 1)
  ok(w.click("In-car view settings >"), "the settings' page")
  w.step(2, 1)
  key(w, "DOWN", 3)
  eq(w.hot(), "Smoothing: 100 %")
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
