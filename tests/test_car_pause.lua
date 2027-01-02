-- Out of the way of the game's own screens (HAND.shy). His word, Dec 22: "any menu and submenu and anything related
-- to the mod that is left open when it's paused or goes into a pause menu is off ... every time that the map is open
-- and all that stuff, or you pause the game, that it closes all the menus and overlays on top of the screen."
-- The pause menu and the map hold the game's scripts, so no frame of the mod's runs while they are up, and ViceHook
-- goes on showing the last picture the mod drew. Here that is: the clock moves on with no frame (hold), and what is
-- "on screen" through it is fake.draws of the last frame that ran. So the last frame before a hold must be empty.
local H = dofile("tests/support/carsim.lua")

local function run(w, n, throttle)
  for _ = 1, n do
    fake.game_time = fake.game_time + 16
    w.step(1, throttle or 1)
  end
end
local function open(w)
  fake.press("F12")
  run(w, 2)
end
-- the game's own screen is up for MS: nothing of the mod's runs
local function hold(ms) fake.now = fake.now + ms end
local function drive(config, files)
  fake.reset()
  for name, text in pairs(files or {}) do fake.files[name] = text end
  local w = H.sim({config = H.with(config or {drift_cam = true})})
  fake.enter(w.car)
  run(w, 60 * 3)
  return w
end
-- what the plugin was told about the mod's picture, oldest first: {on = 0 or 1, at = the message's place}
local function shown()
  local t = {}
  for i, e in ipairs(fake.emitted) do
    if e.name == "viceunleashed:shown" then t[#t + 1] = {on = tonumber(e.json:match('"on":(%d)')), at = i} end
  end
  return t
end

test("Options (the pause menu): the menu shuts and nothing of the mod's is drawn from the frame it is pressed",
  function()
  local w = drive()
  ok(w.gear(), "the gear panel shows")
  open(w)
  run(w, 5)
  ok(w.menuUp(), "the menu is open")
  ok(w.st.hide & (1 << 11) ~= 0, "its buttons kept from the game")
  fake.pad_state.start = true
  run(w, 1)
  eq(#fake.draws, 0, "nothing on screen in the frame of the press")
  eq(w.st.hide & (1 << 11), 0, "the menu's buttons are the game's again")
  run(w, 4)
  eq(#fake.draws, 0, "nor while the button is down")
  fake.pad_state.start = false
  run(w, 20)
  eq(#fake.draws, 0, "nor while the game's screen comes up")
  hold(8000)
  run(w, 1)
  ok(w.gear(), "the panel is back with the first frame after the pause")
  eq(w.menuUp(), false, "the menu stays shut")
  ok(not w.logged("STILL UP"), "and never that it stayed")
  open(w)
  run(w, 3)
  ok(w.menuUp(), "it opens again as usual, on the main page")
end)

test("every overlay goes: each of the six gear panels with the drift score's box, and the key's dial", function()
  for style = 1, 6 do
    local w = drive({panel_style = style, drift_score = true})
    w.st.travel = {x = math.sin(math.rad(35)), y = math.cos(math.rad(35))}
    for _ = 1, 90 do
      w.st.speed = 20
      run(w, 1, 0)
    end
    local score
    for _, t in ipairs(w.texts()) do if t.text:match("^x%d$") then score = true end end
    ok(score and w.gear(), "panel " .. style .. ": the panel and the score's box show")
    fake.pad_state.start = true
    run(w, 1, 0)
    eq(#fake.draws, 0, "panel " .. style .. ": nothing on screen in the frame of the press")
    fake.pad_state.start = false
    hold(3000)
    run(w, 2, 0)
    ok(w.gear(), "panel " .. style .. ": back after the pause")
  end
  for _, hud in ipairs({true, false}) do
    fake.reset()
    local w = H.sim({config = H.with({ignition = true, gear_panel = hud})})
    fake.pad_state = {lx = 0, ly = 0}
    w.step(2, 0)
    fake.enter(w.car)
    run(w, 10, 0)
    ok(w.label("L"), "the key's dial shows (panel " .. tostring(hud) .. ")")
    fake.pad_state.back = true
    run(w, 1, 0)
    eq(#fake.draws, 0, "the dial is gone in the frame of the press (panel " .. tostring(hud) .. ")")
    fake.pad_state.back = false
    hold(3000)
    run(w, 2, 0)
    ok(w.label("L"), "and back after the map")
  end
end)

test("no screen came after all: the panel is back two seconds after the button was let go, the menu stays shut",
  function()
  local w = drive()
  open(w)
  run(w, 3)
  fake.pad_state.start = true
  run(w, 6)
  fake.pad_state.start = false
  run(w, 110)  -- 1.8 s
  eq(#fake.draws, 0, "still nothing 1.8 s after")
  run(w, 20)
  ok(w.gear(), "the panel is back")
  eq(w.menuUp(), false, "the menu isn't")
  ok(not w.logged("the mod wasn't run"), "and nothing is said about a pause that wasn't")
end)

test("the menu doesn't open while the game's screen is coming: not with its key, not with the pad", function()
  local w = drive()
  fake.pad_state.start = true
  run(w, 2)
  fake.press("F12")
  run(w, 3)
  eq(#fake.draws, 0, "its key")
  fake.pad_state.start = false
  fake.pad_state.rb, fake.pad_state.right = true, true
  run(w, 60)
  fake.pad_state.rb, fake.pad_state.right = false, false
  eq(#fake.draws, 0, "the pad's combo")
  run(w, 130)
  ok(w.gear() and not w.menuUp(), "the panel alone is back afterwards")
end)

test("the pause closed with Options still held: the panel is back at once and stays; the next press clears again",
  function()
  local w = drive()
  fake.pad_state.start = true
  run(w, 2)
  eq(#fake.draws, 0, "cleared for the pause")
  fake.pad_state.start = false
  run(w, 3)
  hold(6000)
  fake.pad_state.start = true  -- the press that closed the pause menu, still down as the game runs again
  run(w, 1)
  ok(w.gear(), "the panel is back with the first frame")
  run(w, 30)
  ok(w.gear(), "and stays while the button is held")
  fake.pad_state.start = false
  run(w, 150)
  ok(w.gear(), "and after it is let go")
  fake.pad_state.start = true
  run(w, 1)
  eq(#fake.draws, 0, "a new press clears the screen again")
end)

test("Escape: with the menu shut it clears the screen; in the menu it goes back a page as before", function()
  local w = drive()
  open(w)
  run(w, 3)
  ok(w.click("Braking >"), "on a page")
  run(w, 3)
  fake.key("ESCAPE", true)
  run(w, 4)
  ok(w.menuUp() and w.label("Cars") and w.label("Gears"), "Escape on a page: the page before it")
  run(w, 20)
  ok(w.menuUp() and w.gear(), "held on: the menu and the panel stay")
  fake.key("ESCAPE", false)
  run(w, 3)
  fake.key("ESCAPE", true)
  run(w, 2)
  fake.key("ESCAPE", false)
  run(w, 3)
  ok(w.label("Cars >"), "again: the main page")
  fake.key("ESCAPE", true)
  run(w, 2)
  eq(w.menuUp(), false, "Escape on the main page closes the menu, as before")
  run(w, 20)
  ok(w.gear(), "and the panel stays while that press is held: it was the menu's")
  fake.key("ESCAPE", false)
  run(w, 3)
  fake.key("ESCAPE", true)
  run(w, 1)
  eq(#fake.draws, 0, "Escape with the menu shut: nothing on screen")
  fake.key("ESCAPE", false)
  hold(4000)
  run(w, 2)
  ok(w.gear(), "back after the pause")
end)

test("the plugin is told whether the mod has a picture up: often while it has, and at once when it goes", function()
  local w = drive()
  local t = shown()
  ok(#t >= 10 and t[#t].on == 1, "told while the panel shows: " .. #t .. " messages in three seconds")
  local before = #fake.emitted
  run(w, 60)
  local n = 0
  for _, m in ipairs(shown()) do if m.at > before and m.on == 1 then n = n + 1 end end
  ok(n >= 5 and n <= 8, "five times a second or so, not every frame: " .. n)
  before = #fake.emitted
  fake.pad_state.back = true
  run(w, 1)
  t = shown()
  ok(t[#t].on == 0 and t[#t].at > before, "told in the frame of the press that it is gone")
  before = #fake.emitted
  run(w, 30)
  for _, m in ipairs(shown()) do ok(m.at <= before, "and not again while nothing shows") end
  fake.pad_state.back = false
  hold(3000)
  run(w, 2)
  t = shown()
  ok(t[#t].on == 1, "and that it is back")
  -- on foot with nothing drawn, nothing is said
  fake.reset()
  local w2 = H.sim()
  run(w2, 120, 0)
  eq(#shown(), 0, "on foot with nothing on screen: no message")
  -- without the plugin there is nobody to tell
  fake.reset()
  local w3 = H.sim({plugin = false})
  fake.enter(w3.car)
  run(w3, 120)
  eq(#shown(), 0, "no plugin: no message")
  fake.pad_state.start = true
  run(w3, 1)
  eq(#fake.draws, 0, "and the screen is cleared all the same")
end)

test("a press the plugin held back (the touchpad, which the pad's reading doesn't give) clears the screen too",
  function()
  local w = drive()
  open(w)
  run(w, 3)
  fake.event("viceunleashed:hold", '{"button":20}')
  run(w, 1)
  eq(#fake.draws, 0, "nothing on screen in the frame the plugin's word comes")
  eq(w.menuUp(), false, "the menu shut")
  hold(2500)
  run(w, 2)
  ok(w.gear() and not w.menuUp(), "the panel back after it, the menu not")
end)

test("the menu open on foot goes for the pause as well", function()
  fake.reset()
  local w = H.sim()
  run(w, 30, 0)
  open(w)
  run(w, 3, 0)
  ok(w.menuUp(), "open on foot")
  fake.pad_state = fake.pad_state or {}
  fake.pad_state.start = true
  run(w, 1, 0)
  eq(#fake.draws, 0, "gone in the frame of the press")
end)

-- ---- the game's hold menus (HAND.holdTick) -------------------------------------------------------------------------
-- His word, Dec 23: "there's the pause, there's the map, there's the hold down, hold right, hold left, and that's
-- that. In any of those menus, there can't be any UI stuff from the mod." The D-pad's down, right and left arrows
-- held open menus of the game's. The game's scripts run on under them, so here the frames go on: nothing of the
-- mod's may be drawn in any frame once the arrow has been down for 0.2 s. Until then all stays: a tap on left or right
-- is the game's blinkers (his word, Jan 2: "0.05 of a second more than just a click").
local TAP = 13  -- (frames of 16 ms with the arrow down in which all still shows)
local ARROW = {down = 1 << 12, left = 1 << 13, right = 1 << 14}
local ARROWS = ARROW.down | ARROW.left | ARROW.right

test("the game's hold menus (the down, right or left arrow held): nothing of the mod's is drawn once it is " ..
  "held for more than a tap, and the panel is back half a second after it is let go", function()
  for _, arrow in ipairs({"down", "right", "left"}) do
    local w = drive()
    ok(w.gear(), arrow .. ": the gear panel shows")
    fake.pad_state[arrow] = true
    for i = 1, 90 do
      run(w, 1)
      if i <= TAP then ok(w.gear(), arrow .. ", frame " .. i .. ": no more than a tap yet, the panel stays")
      elseif #fake.draws ~= 0 then error(arrow .. ", frame " .. i .. " of the hold: something of the mod's is drawn") end
      if w.st.hide & ARROWS ~= 0 then error(arrow .. ", frame " .. i .. ": an arrow is kept from the game") end
    end
    fake.pad_state[arrow] = false
    for i = 1, 26 do
      run(w, 1)
      if #fake.draws ~= 0 then error(arrow .. ", frame " .. i .. " after it: drawn while the game's menu closes") end
    end
    run(w, 10)
    ok(w.gear(), arrow .. ": the panel is back half a second after")
    eq(w.menuUp(), false, arrow .. ": and no menu of the mod's")
  end
end)

test("a tap on an arrow, the blinkers': the panel stays, and the game gets the arrow", function()
  local w = drive()
  for _, arrow in ipairs({"left", "right", "down"}) do
    for _, frames in ipairs({5, 9, 12}) do  -- (80, 144 and 192 ms)
      for i = 1, frames + 40 do
        fake.pad_state[arrow] = i <= frames
        run(w, 1)
        ok(w.gear(), arrow .. " for " .. frames .. " frames, frame " .. i .. ": the panel went")
        eq(w.st.hide & ARROWS, 0, arrow .. ": the game's")
      end
    end
  end
  ok(not w.logged("was the game's for"), "and a tap isn't worth a line in the log")
end)

test("every overlay goes for a hold menu too: each of the six gear panels with the drift score's box, and the key's " ..
  "dial", function()
  for style = 1, 6 do
    local w = drive({panel_style = style, drift_score = true})
    w.st.travel = {x = math.sin(math.rad(35)), y = math.cos(math.rad(35))}
    for _ = 1, 90 do
      w.st.speed = 20
      run(w, 1, 0)
    end
    local score
    for _, t in ipairs(w.texts()) do if t.text:match("^x%d$") then score = true end end
    ok(score and w.gear(), "panel " .. style .. ": the panel and the score's box show")
    fake.pad_state.left = true
    for i = 1, 20 do
      w.st.speed = 20
      run(w, 1, 0)
      if i > TAP and #fake.draws ~= 0 then error("panel " .. style .. ", frame " .. i .. " of the hold: something is drawn") end
    end
    fake.pad_state.left = false
    run(w, 30, 0)
    ok(w.gear(), "panel " .. style .. ": back after it")
  end
  for _, hud in ipairs({true, false}) do
    fake.reset()
    local w = H.sim({config = H.with({ignition = true, gear_panel = hud})})
    fake.pad_state = {lx = 0, ly = 0}
    w.step(2, 0)
    fake.enter(w.car)
    run(w, 10, 0)
    ok(w.label("L"), "the key's dial shows (panel " .. tostring(hud) .. ")")
    fake.pad_state.right = true
    run(w, TAP, 0)
    ok(w.label("L"), "a tap's length: the dial is still there (panel " .. tostring(hud) .. ")")
    run(w, 1, 0)
    eq(#fake.draws, 0, "the dial is gone once the arrow is held (panel " .. tostring(hud) .. ")")
    fake.pad_state.right = false
    run(w, 20, 0)
    ok(w.label("L"), "and back after it")
  end
end)

test("the mod's menu doesn't open over a hold menu: not with its key while the arrow is held, nor while the game's " ..
  "menu closes", function()
  local w = drive()
  fake.pad_state.down = true
  run(w, 40)
  fake.press("F12")
  run(w, 3)
  eq(#fake.draws, 0, "its key with the arrow held: nothing")
  fake.pad_state.down = false
  run(w, 5)
  fake.press("F12")
  run(w, 3)
  eq(#fake.draws, 0, "nor in the half second after")
  run(w, 40)
  ok(w.gear() and not w.menuUp(), "the panel alone is back")
  open(w)
  run(w, 3)
  ok(w.menuUp(), "and then its key opens it as ever")
end)

test("with the mod's menu open the arrows work it: it stays up and the game doesn't get them, nor an arrow still " ..
  "held when the menu is closed", function()
  local w = drive()
  open(w)
  run(w, 5)
  ok(w.menuUp(), "the menu is open")
  for _, arrow in ipairs({"down", "left", "right"}) do
    fake.pad_state[arrow] = true
    for i = 1, 40 do
      run(w, 1)
      if not w.menuUp() then error(arrow .. ", frame " .. i .. ": the menu went") end
      if w.st.hide & ARROW[arrow] == 0 then error(arrow .. ", frame " .. i .. ": the game got the arrow") end
    end
    fake.pad_state[arrow] = false
    run(w, 2)
  end
  -- closed with its key, an arrow still down: the game would get an arrow held, and open its hold menu
  fake.pad_state.down = true
  run(w, 3)
  fake.press("F12")
  run(w, 2)
  ok(not w.menuUp(), "closed with its key")
  for i = 1, 40 do
    run(w, 1)
    if w.st.hide & ARROW.down == 0 then error("closed, frame " .. i .. ": the game got the arrow held down") end
    if not w.gear() then error("closed, frame " .. i .. ": the panel went") end
  end
  fake.pad_state.down = false
  run(w, 2)
  eq(w.st.hide & ARROWS, 0, "the arrow let go: the arrows are the game's again")
  ok(w.gear(), "and the panel shows")
  fake.pad_state.down = true
  run(w, TAP + 1)
  eq(#fake.draws, 0, "the next press is the game's: the mod keeps off the screen")
end)

test("the menu's combo, R1 first: its arrow is kept from the game before it is pressed and until it is let go, and " ..
  "the panel never goes", function()
  local w = drive()
  fake.pad_state.rb = true
  run(w, 2)
  eq(w.st.hide & ARROWS, ARROW.right, "R1 down: the combo's arrow, and only it, is kept from the game")
  ok(w.gear(), "the panel shows")
  fake.pad_state.right = true
  for i = 1, 40 do
    run(w, 1)
    if w.st.hide & ARROW.right == 0 then error("frame " .. i .. ": the game got the arrow") end
    if #fake.draws == 0 then error("frame " .. i .. ": nothing of the mod's on screen") end
  end
  ok(w.menuUp(), "the menu is open after half a second")
  fake.pad_state.rb = false
  run(w, 10)
  ok(w.menuUp(), "R1 let go first: open still")
  fake.pad_state.right = false
  run(w, 3)
  -- closed the same way, and R1 let go before the arrow
  fake.pad_state.rb, fake.pad_state.right = true, true
  run(w, 40)
  eq(w.menuUp(), false, "the same hold closes it")
  fake.pad_state.rb = false
  for i = 1, 40 do
    run(w, 1)
    if w.st.hide & ARROW.right == 0 then error("closed, frame " .. i .. ": the game got the arrow held down") end
    if not w.gear() then error("closed, frame " .. i .. ": the panel went") end
  end
  fake.pad_state.right = false
  run(w, 2)
  eq(w.st.hide & ARROWS, 0, "the arrow let go: the game's again")
  ok(w.gear(), "the panel shows")
  -- R1 alone, let go again: nothing stays kept
  fake.pad_state.rb = true
  run(w, 5)
  fake.pad_state.rb = false
  run(w, 2)
  eq(w.st.hide & ARROWS, 0, "R1 let go with no arrow pressed: nothing kept")
end)

test("the combo's arrow a moment before R1: the combo takes it from the game (which saw a tap) and the menu opens",
  function()
  local w = drive()
  fake.pad_state.right = true
  run(w, 3)
  ok(w.gear(), "the arrow alone, no longer than a tap: the panel stays")
  eq(w.st.hide & ARROW.right, 0, "the game gets it")
  fake.pad_state.rb = true
  run(w, 1)
  eq(w.st.hide & ARROW.right, ARROW.right, "R1 joins: the arrow is kept from the game")
  run(w, 4)
  ok(w.gear(), "the panel stays")
  run(w, 30)
  ok(w.menuUp(), "and the mod's menu opens half a second after R1")
  fake.pad_state.rb, fake.pad_state.right = false, false
  run(w, 3)
  ok(w.menuUp(), "open once they're let go")
end)

test("an arrow held for the game's menu, then R1 with it: the arrow stays the game's and the mod's menu doesn't " ..
  "open over it", function()
  local w = drive()
  fake.pad_state.right = true
  run(w, 40)  -- 0.64 s: the game's hold menu is up
  fake.pad_state.rb = true
  for i = 1, 60 do
    run(w, 1)
    if #fake.draws ~= 0 then error("frame " .. i .. ": something of the mod's is drawn") end
    if w.st.hide & ARROWS ~= 0 then error("frame " .. i .. ": an arrow is taken from the game") end
  end
  fake.pad_state.rb, fake.pad_state.right = false, false
  run(w, 40)
  ok(w.gear(), "the panel is back afterwards")
  eq(w.menuUp(), false, "the menu isn't")
  fake.pad_state.rb, fake.pad_state.right = true, true
  run(w, 40)
  ok(w.menuUp(), "and the combo pressed together opens it as ever")
  -- the game's Quick Navigation up (the down arrow held) with R1 working it: the combo's arrow pressed then isn't
  -- taken from the game either, and no menu of the mod's comes
  w = drive()
  fake.pad_state.down = true
  run(w, 40)
  fake.pad_state.rb = true
  run(w, 5)
  eq(w.st.hide & ARROWS, 0, "R1 in the game's menu: no arrow is kept from the game")
  fake.pad_state.right = true
  for i = 1, 45 do
    run(w, 1)
    if #fake.draws ~= 0 then error("Quick Navigation, frame " .. i .. ": something of the mod's is drawn") end
    if w.st.hide & ARROWS ~= 0 then error("Quick Navigation, frame " .. i .. ": an arrow is taken from the game") end
  end
  fake.pad_state.down, fake.pad_state.rb, fake.pad_state.right = false, false, false
  run(w, 40)
  ok(w.gear() and not w.menuUp(), "the panel alone is back afterwards")
end)

test("the spawn point's arrow (L1 first) is the mod's: the panel stays, and the arrow stays kept from the game with " ..
  "L1 let go before it", function()
  local w = drive()
  fake.natives["ENTITY::GET_ENTITY_ROTATION"] = function() return {x = 0, y = 0, z = 0} end
  fake.pad_state.lb = true
  run(w, 3)
  fake.pad_state.down = true
  for i = 1, 70 do
    run(w, 1)
    if not w.gear() then error("frame " .. i .. ": the panel went") end
  end
  ok(fake.noted("Spawn point set"), "the spawn point is set")
  fake.pad_state.lb = false
  for i = 1, 40 do
    run(w, 1)
    if w.st.hide & ARROW.down == 0 then error("L1 let go, frame " .. i .. ": the game got the arrow held down") end
    if not w.gear() then error("L1 let go, frame " .. i .. ": the panel went") end
  end
  fake.pad_state.down = false
  run(w, 2)
  eq(w.st.hide & ARROWS, 0, "the arrow let go: the game's again")
  -- L1 and the arrow in the same frame: the game sees a tap, the panel stays, the spawn point is set all the same
  fake.notes = {}
  fake.pad_state.lb, fake.pad_state.down = true, true
  run(w, 1)
  ok(w.gear(), "the frame they land in: the panel is there")
  run(w, 3)
  ok(w.gear(), "kept from the game from the next frame: the panel is there")
  run(w, 66)
  ok(fake.noted("Spawn point set") and w.gear(), "and the spawn point is set with the panel up")
  fake.pad_state.lb, fake.pad_state.down = false, false
end)

test("with the phone up the arrows work the phone: the panel stays and nothing is kept from it", function()
  local w = drive()
  fake.phone_open = true
  run(w, 3)
  for _, arrow in ipairs({"down", "left", "right"}) do
    fake.pad_state[arrow] = true
    for i = 1, 30 do
      run(w, 1)
      if not w.gear() then error(arrow .. ", frame " .. i .. ": the panel went") end
      if w.st.hide & ARROWS ~= 0 then error(arrow .. ", frame " .. i .. ": an arrow is kept from the phone") end
    end
    fake.pad_state[arrow] = false
    run(w, 2)
  end
  fake.pad_state.rb = true
  run(w, 3)
  eq(w.st.hide & ARROWS, 0, "R1 with the phone up: the combo's arrow stays the phone's")
  fake.pad_state.rb = false
  fake.phone_open = false
  run(w, 3)
  fake.pad_state.down = true
  run(w, TAP + 1)
  eq(#fake.draws, 0, "the phone away: an arrow held is the game's hold menu again")
end)

test("back from the pause with an arrow down (it worked the pause menu): the game's until it is let go", function()
  local w = drive()
  fake.pad_state.start = true
  run(w, 2)
  fake.pad_state.start = false
  run(w, 3)
  hold(6000)
  fake.pad_state.down = true
  run(w, TAP + 1)
  eq(#fake.draws, 0, "nothing while it is held")
  eq(w.st.hide & ARROWS, 0, "and the game gets it")
  fake.pad_state.down = false
  run(w, 15)
  ok(w.gear(), "the panel is back as long after as it was held")
end)

test("on foot and without the plugin: the combo's arrow is the mod's, an arrow alone keeps the menu shut", function()
  fake.reset()
  local w = H.sim()
  fake.pad_state = fake.pad_state or {}
  run(w, 30, 0)
  fake.pad_state.rb = true
  run(w, 2, 0)
  eq(w.st.hide & ARROWS, ARROW.right, "R1 down on foot: the combo's arrow is kept from the game")
  fake.pad_state.right = true
  run(w, 40, 0)
  ok(w.menuUp(), "the menu opens on foot")
  fake.pad_state.rb, fake.pad_state.right = false, false
  run(w, 3, 0)
  fake.press("F12")
  run(w, 3, 0)
  eq(w.menuUp(), false, "closed with its key")
  run(w, 20, 0)
  eq(w.st.hide, 0, "every button is the game's")
  fake.pad_state.left = true
  run(w, 30, 0)
  fake.press("F12")
  run(w, 3, 0)
  eq(#fake.draws, 0, "its key doesn't open it over the game's hold menu")
  fake.pad_state.left = false
  run(w, 40, 0)
  fake.press("F12")
  run(w, 3, 0)
  ok(w.menuUp(), "it opens again afterwards")
  -- without the plugin nothing can be kept from the game: the screen is cleared all the same, the combo still works
  fake.reset()
  local w3 = H.sim({plugin = false})
  fake.enter(w3.car)
  run(w3, 120)
  ok(w3.gear(), "no plugin: the panel shows")
  fake.pad_state.down = true
  run(w3, TAP + 1)
  eq(#fake.draws, 0, "no plugin: nothing on screen with the arrow held")
  fake.pad_state.down = false
  run(w3, 20)
  fake.pad_state.rb, fake.pad_state.right = true, true
  run(w3, 40)
  ok(w3.menuUp(), "no plugin: the combo still opens the menu")
end)
