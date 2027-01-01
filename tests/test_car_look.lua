-- R3 with the drift camera showing: the mod's look behind, and nothing of the game's (HAND.lookTick).
-- His words, Dec 24, 5:17 PM: "Seems like the reverse cam is an actual camera switch and he's not following the 0 FPS
-- rules. At least it seems like the camera switch only happens when R3 is held down. If it's just from reverse, it
-- doesn't seem like it's happening." The game has a look behind of its own on R3, a camera of its that it cuts to at
-- the press; backing up, nothing is pressed. So what these tests look at first is what the game gets of the button:
-- it reads the pad through the plugin, which keeps the buttons of the mod's last word from it (w.st.hide), and only
-- while that word is under 0.4 s old. (How the plugin does that, and the swing itself: plugin/test/hook_test.cpp.)
local H = dofile("tests/support/carsim.lua")
local PLUGIN = '{"version":2,"build":"1.6.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true,"brief":true}'
local RS, FIRST = 1 << 8, '{"ok":true,"first":true}'

local seen  -- frames in which the game got R3 down
local function kept(w) return w.st.hide & RS ~= 0 and fake.now - (w.wordAt or -1000) <= 400 end
-- N frames; ANSWER: the plugin's word on the in-car view, five times a second
local function run(w, n, throttle, brake, answer)
  for i = 1, n do
    fake.game_time = fake.game_time + 16
    if answer and i % 12 == 1 then fake.event("viceunleashed:view", answer) end
    -- (the game may read the pad before the mod's frame, by the word of the frame before, or after it)
    local got = fake.pad_state.rs == true and not kept(w)
    local words = w.st.states
    w.step(1, throttle or 0.6, brake)
    if w.st.states > words then w.wordAt = fake.now end
    if fake.pad_state.rs == true and (got or not kept(w)) then seen = seen + 1 end
  end
end
local function drive(changes, opts)
  fake.reset()
  local c = {drift_cam = true}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts = opts or {}
  opts.config, opts.pluginJson = H.with(c), opts.pluginJson or PLUGIN
  local w = H.sim(opts)
  fake.pad_state, seen = fake.pad_state or {}, 0
  fake.enter(w.car)
  run(w, 60)
  return w
end
local function hold(on) fake.pad_state.rs = on end
local function behind(w) return math.abs(math.abs(w.st.chase.look) - math.pi) < 1e-6 end

test("R3 looks behind and the game never gets it: from before the press until it is let go", function()
  local w = drive()
  ok(kept(w), "the drift camera shows: R3 is kept from the game before it is pressed")
  eq(w.st.hide, 6 | RS, "it, Circle and Square, and nothing else")
  for _, n in ipairs({1, 2, 5, 40, 200}) do  -- a click, and holds up to three seconds
    hold(true)
    run(w, n)
    ok(behind(w), n .. " frames: the look behind")
    ok(math.abs(w.st.chase.looks - 0.7875) < 1e-9 and w.st.chase.soft == 1, "swung round to softly, as when backing up")
    hold(false)
    run(w, 2)
    eq(w.st.chase.look, 0, "let go: ahead")
    ok(math.abs(w.st.chase.looks - 0.669375) < 1e-9 and w.st.chase.soft == 1, "swung back")
    run(w, 10)
  end
  eq(seen, 0, "not one frame of it reached the game")
  eq(w.st.camOffs, 0, "the drift camera never went off")
end)

test("the look behind held by hand is the move the view makes when backing up: the same words to the plugin", function()
  local function words(byHand)
    local w = drive()
    for _ = 1, 400 do if w.st.speed < 0.05 then break end run(w, 1, 0, 1) end
    w.st.speed = 0
    run(w, 40, 0, 0)
    local out = {}
    if byHand then hold(true) end
    for _ = 1, 60 do
      if not byHand then w.st.speed = -4 end
      run(w, 1, 0, byHand and 0 or 1)
      if behind(w) then out[#out + 1] = w.st.chase end
    end
    ok(#out > 20, "the look came")
    return out[1]
  end
  local a, b = words(true), words(false)
  eq(a.look, b.look, "the same angle") eq(a.looks, b.looks, "at the same pace") eq(a.soft, b.soft, "as softly")
  eq(a.anew, b.anew, "nothing begun anew")
end)

test("driving in automatic R3 is kept from the game too, and the plugin hears it often enough to go on keeping it",
function()
  local w = drive({manual_cars = false})
  eq(w.gear(), nil, "(automatic: no gear panel)")
  ok(w.st.camOn, "the drift camera shows")
  eq(w.st.hide, RS, "R3 alone is kept: Circle and Square are the game's")
  run(w, 200)
  for _ = 1, 3 do
    hold(true)
    run(w, 90)
    ok(behind(w), "the look behind")
    hold(false)
    run(w, 90)
  end
  eq(seen, 0, "the game never got it, over nine seconds")
end)

test("R3 is the game's where the drift camera doesn't show: off, first person, on foot, and where it can't be placed",
function()
  local w = drive({drift_cam = false})
  eq(w.st.hide & RS, 0, "switched off: the game's")
  hold(true)
  run(w, 10)
  eq(seen, 10, "pressed: the game has it on every frame")
  hold(false)
  w = drive({cam_inside = true})
  run(w, 30, 0.6, 0, FIRST)
  ok(not w.st.camOn, "(the in-car view)")
  eq(w.st.hide & RS, 0, "first person: the game's own look behind")
  hold(true)
  run(w, 10, 0.6, 0, FIRST)
  eq(seen, 10, "it gets the press")
  hold(false)
  w = drive()
  fake.enter(nil)
  run(w, 3)
  eq(w.st.hide & RS, 0, "on foot: the game's")
  hold(true)
  run(w, 10)
  eq(seen, 10, "it gets the press on foot")
  hold(false)
  -- the game's own camera showing under the mod's word (another mod on the camera, say)
  w = drive({}, {chased = '{"ok":true,"frames":0,"calls":60,"first":false,"lens":true,"far":0}'})
  ok(kept(w), "asked for a second: not known yet")
  run(w, 60 * 4)
  ok(w.logged("the drift camera can't be placed"), "it can't be placed")
  eq(w.st.hide & RS, 0, "then R3 is the game's, whose camera shows")
  -- a plugin that can't
  w = drive({}, {pluginJson = '{"version":2,"build":"1.5.0","hooked":true}'})
  eq(w.st.hide & RS, 0, "a plugin that places no camera: the game's")
end)

test("a press the game has had as the camera comes on stays the game's until it is let go", function()
  local w = drive({drift_cam = false})
  hold(true)
  run(w, 30)
  eq(seen, 30, "the game's look behind")
  fake.press("F12")
  run(w, 2)
  ok(w.click("Drift camera"), "the camera switched on in the menu, R3 held")
  fake.press("F12")
  run(w, 60)
  ok(w.st.camOn, "it shows")
  ok(behind(w), "looking behind, as the game does")
  eq(seen, 92, "R3 isn't taken from the game in the middle of its hold")
  hold(false)
  run(w, 3)
  ok(kept(w), "let go: from here it is the mod's")
  seen = 0
  hold(true)
  run(w, 20)
  eq(seen, 0, "the next press never reaches it") ok(behind(w), "and looks behind")
end)

test("a look held as the camera stands aside (the phone, the way out of the car) is kept from the game until let go",
function()
  local w = drive()
  hold(true)
  run(w, 20)
  fake.phone_open = true
  run(w, 60)
  ok(not w.st.camOn, "the phone: the game's own camera")
  eq(seen, 0, "R3, still held, doesn't turn it round")
  hold(false)
  run(w, 3)
  eq(w.st.hide & RS, 0, "let go: the game's, with the phone open")
  hold(true)
  run(w, 5)
  eq(seen, 5, "and a new press is")
  hold(false)
  fake.phone_open = false
  run(w, 10)
  ok(kept(w), "the phone away: kept again")
  seen = 0
  hold(true)
  run(w, 10)
  fake.enter(nil)
  run(w, 60)
  eq(seen, 0, "out of the car with it held: not the game's either")
  hold(false)
  run(w, 3)
  eq(w.st.hide, 0, "let go: nothing is kept on foot")
end)

-- L3 and R3 clicked together are the game's Focus Mode.
test("L3 with R3 is the game's: L3 first, or a moment after; that is no look behind", function()
  local w = drive()
  fake.pad_state.ls = true
  run(w, 2)
  eq(w.st.hide & RS, 0, "L3 down: R3 is the game's from here")
  hold(true)
  run(w, 10)
  eq(seen, 10, "both down: the game has both")
  eq(w.st.chase.look, 0, "and the view stays")
  fake.pad_state.ls = false
  run(w, 10)
  eq(seen, 20, "L3 let go first: R3 stays the game's") eq(w.st.chase.look, 0, "still no look")
  hold(false)
  run(w, 2)
  ok(kept(w), "let go: the mod's again")
  -- the thumbs a little apart, R3 first: both reach the game, R3 as if pressed second
  for _, apart in ipairs({0, 1, 3, 9}) do
    seen = 0
    hold(true)
    run(w, apart)
    fake.pad_state.ls = true
    run(w, 20)
    ok(seen >= 19, apart .. " frames apart: the game gets R3 while L3 is down: " .. seen)
    eq(w.st.chase.look, 0, apart .. " frames apart: no look behind")
    hold(false)
    fake.pad_state.ls = false
    run(w, 20)
  end
end)

test("the horn (L3) blown during a look behind is only the horn: the look goes on, the game doesn't get R3", function()
  local w = drive()
  hold(true)
  run(w, 30)
  fake.pad_state.ls = true
  for i = 1, 40 do
    run(w, 1)
    if not behind(w) then error("frame " .. i .. " of the horn: the look ended") end
  end
  fake.pad_state.ls = false
  run(w, 20)
  ok(behind(w), "and after it")
  eq(seen, 0, "the game never got R3")
end)

test("under the game's held menus R3 is the game's, and one pressed right after the arrow is too", function()
  for _, arrow in ipairs({"down", "left", "right"}) do
    for _, after in ipairs({1, 2, 30}) do
      local w = drive()
      fake.pad_state[arrow] = true
      run(w, after)
      hold(true)
      run(w, 10)
      local what = arrow .. ", " .. after .. " frames: "
      ok(seen >= 9, what .. "the game gets R3: " .. seen)
      eq(w.st.chase.look, 0, what .. "no look")
      fake.pad_state[arrow] = false
      hold(false)
      run(w, 3)
      ok(kept(w), what .. "all let go: the mod's again")
    end
  end
end)

test("a pause: nothing is kept in it, and an R3 held out of it is the game's until it is let go", function()
  local w = drive()
  hold(true)
  run(w, 10)
  eq(seen, 0, "a look behind")
  -- the frames stop, as under the pause menu
  fake.now = fake.now + 5000
  fake.game_time = fake.game_time + 16
  w.step(1, 0)
  w.wordAt = fake.now
  run(w, 20)
  ok(seen >= 20, "held as the game goes on: the game's: " .. seen)
  hold(false)
  run(w, 3)
  ok(kept(w), "let go: the mod's")
  eq(w.count("stopped after an error"), 0, "no error")
end)

test("with the mod's menu open R3 looks behind as ever, and the game doesn't get it", function()
  local w = drive()
  fake.press("F12")
  run(w, 5)
  ok(w.has("Close"), "the menu")
  ok(kept(w), "kept beside the menu's own buttons")
  hold(true)
  run(w, 30)
  ok(behind(w), "the look behind")
  fake.press("F12")
  run(w, 10)
  ok(not w.has("Close") and behind(w), "the menu closed under it: the look goes on")
  hold(false)
  run(w, 3)
  eq(seen, 0, "the game never got it")
end)

test("R3 as a shift button, or as the clutch, is no look: kept from the game as those are", function()
  for _, c in ipairs({{pad_up = '"rs"'}, {pad_down = '"rs"'}, {pad_clutch = '"rs"', clutch = true}}) do
    local w = drive(c)
    ok(kept(w), "kept from the game")
    hold(true)
    run(w, 5)
    eq(w.st.chase.look, 0, "no look behind")
    hold(false)
    run(w, 3)
    fake.phone_open = true
    run(w, 5)
    eq(w.st.hide & RS, 0, "with the phone open it is the game's, as the other shift buttons are")
    fake.phone_open = false
  end
  -- block_buttons off: the game is to have the shift buttons too, this one like the others
  local w = drive({pad_up = '"rs"', block_buttons = false})
  eq(w.st.hide, 0, "block_buttons off: nothing is kept")
  hold(true)
  run(w, 5)
  eq(seen, 5, "the game has the press") eq(w.st.chase.look, 0, "and it is no look")
end)

test("R3 as a shift button is the look's in automatic, and in a car left to the game's gears", function()
  -- (the file's own table goes on below its first line, and is closed there)
  for what, c in pairs({automatic = {manual_cars = false}, ["a car on skip_models"] = {skip_models = '{"banshee",'}}) do
    c.pad_up = '"rs"'
    local w = drive(c)
    ok(kept(w), what .. ": kept from the game")
    hold(true)
    run(w, 40)
    ok(behind(w), what .. ": the look behind")
    eq(seen, 0, what .. ": the game never gets it")
  end
end)

test("R3 pressed in the very frame the gears go to automatic is the mod's all the same", function()
  -- (that switch gives every button back to the game at once, and the mask goes out again at the frame's end)
  local w = drive({pad_view = '""', pad_toggle = '"rb+y"'})
  fake.pad_state.rb = true
  run(w, 5)
  fake.pad_state.y = true
  hold(true)
  run(w, 20)
  ok(w.logged("the gears were switched to automatic"), "automatic")
  eq(seen, 0, "R3 never reached the game")
  ok(behind(w), "and looks behind")
end)

test("R1 pressed over a look behind already held is no switch of the view", function()
  for _, first in ipairs({"R3 alone", "R1 let go as R3 went down"}) do
    local w = drive()
    fake.pad_state.rb = first ~= "R3 alone"
    run(w, 10)
    fake.pad_state.rb = false
    hold(true)
    run(w, 30)
    ok(behind(w), first .. ": the look behind")
    fake.pad_state.rb = true
    run(w, 20)
    ok(behind(w), first .. ": it goes on")
    eq(w.count("the in-car view was switched"), 0, first .. ": no switch")
    eq(seen, 0, first .. ": and the game never got R3")
  end
end)

test("without a pad nothing is kept from the game for the look", function()
  fake.reset()
  local w = H.sim({config = H.with({drift_cam = true}), pluginJson = PLUGIN, noPad = true})
  fake.pad_state = nil
  fake.enter(w.car)
  w.step(60, 1)
  ok(w.st.camOn, "the drift camera shows")
  eq(w.st.hide & RS, 0, "no R3 to keep")
  eq(w.count("stopped after an error"), 0, "no error")
end)
