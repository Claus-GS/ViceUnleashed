-- The game's own screens: over the pause menu and the map (the game's clock stands still) and over a screen faded to
-- black, nothing of the mod's is on the screen: not its menu, not the dial, the hop's bar, the kick's display or a
-- wheelie's result.
local H = dofile("tests/support/bikesim.lua")
H.onR3()

local function state() return fake.mod_vh.exports.state().bike end
local function label(s)
  for _, d in ipairs(fake.draws) do
    if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return true end
  end
  return false
end
-- the last word the mod sent its plugin about which buttons to keep from the game
local function lastState()
  local last
  for _, e in ipairs(fake.emitted) do if e.name == "viceunleashed:state" then last = e.json end end
  return last
end
-- the game paused for so many frames: its clock stands still while the frames go on
local function paused(frames)
  local t = fake.game_time
  for _ = 1, frames do
    fake.game_time = t
    fake.frame(1)
  end
end
-- the screen faded to black, or back again (the mod asks the game a few times a second)
local function fade(w, on)
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() return on end
  w.step(12, w.throttle or 0)
end
-- the dice for how many kicks a bike takes
local random = math.random
local function getOn(roll)
  math.random = function() return roll or 0 end  -- luacheck: ignore 122
  local w = H.sim()
  fake.enter(nil)
  w.step(3)
  w.press("y", 3)
  fake.enter(w.bike)
  w.step(3)
  math.random = random  -- luacheck: ignore 122
  return w
end
local function upIntoWheelie(w)
  if w.speed() < 8 then w.rollTo(8) end
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 150 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  return state().wheelie == "wheelie"
end

test("the game paused: the open menu leaves the screen, gives the pad back, and stays shut afterwards", function()
  local w = H.sim()
  w.step(10)
  fake.press("F12")
  w.step(3)
  ok(label("ViceUnleashed"), "the menu is open")
  ok(w.st.hide & 1 ~= 0, "and its buttons are kept from the game")
  paused(30)
  eq(#fake.draws, 0, "paused: nothing of the mod's is on the screen")
  eq(tonumber(lastState():match('"hide":(%d+)')), 0, "and the plugin is told to keep no button from the game's own menu")
  -- back in the game it is still shut: it was closed, not hidden
  w.step(30)
  ok(not label("ViceUnleashed") and not w.menuUp(), "running again: the menu stays shut")
  fake.press("F12")
  w.step(3)
  ok(label("ViceUnleashed"), "until its key opens it again")
end)

test("over the pause menu or the map the menu doesn't open: not with its key, not with the pad", function()
  local w = H.sim()
  w.step(10)
  paused(20)
  fake.press("F12")
  paused(5)
  eq(#fake.draws, 0, "its key opens nothing")
  w.hold("rb", true) w.hold("down", true)
  paused(60)
  w.hold("rb", false) w.hold("down", false)
  eq(#fake.draws, 0, "nor do R1 + D-pad down")
  w.step(30)
  ok(not label("ViceUnleashed"), "and it isn't open when the game runs again either")
  fake.press("F12")
  w.step(3)
  ok(label("ViceUnleashed"), "the key works again")
end)

test("what the menu changed before a pause shut it is kept", function()
  local w = H.sim()
  w.step(10)
  fake.press("F12")
  w.step(3)
  ok(w.go("Bikes >"), "the bikes' page")
  for _ = 1, 9 do if not (w.hot() or ""):find("^Bunny hop") then w.key("DOWN") end end
  for _ = 1, 40 do if not w.label("Bunny hop: Off") then w.key("LEFT") end end
  ok(w.label("Bunny hop: Off"), "all the way left: " .. tostring(w.hot()))
  paused(30)
  ok(w.store():find('"hop":false', 1, true), "kept in store.json: " .. w.store())
  w.step(10)
  w.press("rs", 20, 0.5)
  w.step(30, 0.5)
  eq(w.st.hops, 0, "and in force")
end)

test("the game paused in a wheelie: the dial is off the screen, and back when it runs on", function()
  local w = H.sim()
  w.step(30)
  ok(upIntoWheelie(w), "a wheelie")
  w.step(2, 0.6)
  ok(#fake.draws > 0, "its dial is drawn")
  paused(30)
  eq(#fake.draws, 0, "paused: nothing")
  w.step(2, 0.6)
  ok(state().wheelie == "wheelie" and #fake.draws > 0, "running again: the wheelie and its dial go on")
end)

test("the screen faded to black: no dial, and it is back when the picture is", function()
  local w = H.sim()
  w.step(30)
  ok(upIntoWheelie(w), "a wheelie")
  w.step(2, 0.6)
  ok(#fake.draws > 0, "its dial is drawn")
  w.throttle = 0.6
  fade(w, true)
  eq(#fake.draws, 0, "faded: nothing is drawn")
  fade(w, false)
  if state().wheelie then ok(#fake.draws > 0, "the picture back: the dial too") end
end)

test("the screen faded to black: no kick's display and no hop bar", function()
  local w = getOn()
  w.throttle = 1
  w.step(30, 1)
  ok(label("KICK"), "the kick's display is up")
  fade(w, true)
  eq(#fake.draws, 0, "faded: nothing is drawn")
  ok(state().kick and not w.st.engine, "the engine still waits for its kick")
  fade(w, false)
  ok(label("KICK"), "the picture back: the display too")
  -- the hop's bar, on a bike that runs
  fake.reset()
  w = H.sim()
  w.step(30, 0.3)
  w.hold("rs", true)
  w.step(10, 0.3)
  ok(#fake.draws > 0, "the hop's bar fills")
  w.throttle = 0.3
  fade(w, true)
  eq(#fake.draws, 0, "faded: nothing is drawn")
  w.hold("rs", false)
end)

test("a wheelie's result isn't drawn over a faded screen, and doesn't come back after it", function()
  local w = H.sim()
  w.step(30)
  ok(upIntoWheelie(w), "a wheelie")
  w.step(60, 0.6)
  local guard = 0
  while state().wheelie and guard < 400 do w.step(1, 0.2, 0, 0, -1) guard = guard + 1 end
  eq(state().wheelie, nil, "put down")
  w.step(2, 0.2)
  ok(state().shown and #fake.draws > 0, "its length is shown")
  w.throttle = 0.2
  fade(w, true)
  eq(#fake.draws, 0, "faded: nothing is drawn")
  fade(w, false)
  eq(state().shown, nil, "and after the fade it is gone")
  eq(#fake.draws, 0, "nothing on the screen")
  ok(state().best.wheelie > 0, "the longest is kept all the same")
end)

test("thrown off and faded out (wasted): the line that says the wheelie was lost goes with the picture", function()
  local w = H.sim()
  w.step(30)
  ok(upIntoWheelie(w), "a wheelie")
  w.step(30, 0.6)
  -- off the bike with its result still on the screen
  local guard = 0
  while state().wheelie and guard < 400 do w.step(1, 0.2, 0, 0, -1) guard = guard + 1 end
  w.step(2, 0.2)
  ok(state().shown, "its length is shown")
  fake.enter(nil)
  w.step(3)
  ok(state().shown and #fake.draws > 0, "on foot it still is")
  fade(w, true)
  eq(#fake.draws, 0, "faded: nothing is drawn, on foot too")
  eq(state().shown, nil)
end)

test("with the mod switched off the game isn't asked about fades", function()
  local w = H.sim({store = '{"menu":{"mod_on":false}}'})
  local asked = 0
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() asked = asked + 1 return false end
  w.step(200, 0.5)
  eq(asked, 0, "switched off, the mod does nothing")
end)

test("a game without the fade native is no trouble: said once in the log, and everything is drawn", function()
  local w = H.sim()
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() error("no such native") end
  w.step(120)
  ok(upIntoWheelie(w), "a wheelie")
  w.step(2, 0.6)
  ok(#fake.draws > 0, "its dial is drawn")
  local lines = 0
  for _, l in ipairs(fake.logs) do if tostring(l):find("IS_SCREEN_FADED_OUT", 1, true) then lines = lines + 1 end end
  eq(lines, 2, "it failed, and isn't used again")
  ok(not w.logged("stopped after an error"), "the mod runs on")
end)

-- ---- a real pause: the game's scripts are held, no frame of the mod's runs, and the last picture stays up ----

local function hold(ms) fake.now = fake.now + ms end
local function rideWheelie()
  fake.reset()
  local w = H.sim()
  w.step(30)
  ok(upIntoWheelie(w), "a wheelie")
  w.step(2, 0.6)
  ok(#fake.draws > 0, "its dial is drawn")
  return w
end
-- each thing the mod can have on the screen: how it gets there
local THINGS = {
  dial = rideWheelie,
  menu = function()
    local w = H.sim()
    w.step(10)
    fake.press("F12")
    w.step(3)
    ok(label("ViceUnleashed"), "the menu is open")
    return w
  end,
  kick = function()
    local w = getOn()
    w.throttle = 1
    w.step(30, 1)
    ok(label("KICK"), "the kick's display is up")
    return w
  end,
  hop = function()
    local w = H.sim()
    w.step(30, 0.3)
    w.hold("rs", true)
    w.step(10, 0.3)
    ok(#fake.draws > 0, "the hop's bar fills")
    return w
  end,
  length = function()
    local w = rideWheelie()
    w.step(60, 0.6)
    local guard = 0
    while state().wheelie and guard < 400 do w.step(1, 0.2, 0, 0, -1) guard = guard + 1 end
    w.step(2, 0.2)
    ok(state().shown and #fake.draws > 0, "its length is shown")
    return w
  end,
  note = function()
    local w = H.sim()
    w.step(10)
    w.power()
    ok(label("ViceUnleashed OFF: the game as it comes") and not w.menuUp(), "only a note is up")
    return w
  end,
}

for name, make in pairs(THINGS) do
  test("on the screen: the " .. name .. ". Gone as a game's screen or menu comes", function()
    for _, b in ipairs({"start", "back", "down", "left", "right"}) do
      fake.reset()
      local w = make()
      if name == "menu" and (b == "down" or b == "left" or b == "right") then
        w.hold(b, true)
        w.step(60)
        ok(w.menuUp() and w.st.hide & (1 << 12) ~= 0,
          b .. " works the mod's own menu, and the game doesn't get it")
      else
        w.hold(b, true)
        -- (the pause and the map: at once; an arrow: once it is held for more than a tap)
        w.step((b == "start" or b == "back") and 1 or 14, w.throttle or 0.5)
        eq(#fake.draws, 0, b .. ": nothing any more")
        w.step(40, w.throttle or 0.5)
        eq(#fake.draws, 0, b .. ": nor while it is held")
      end
    end
  end)
end

test("the pause: gone before it, back at once after it, the menu shut", function()
  local w = rideWheelie()
  fake.press("F12")
  w.step(2, 0.6)
  ok(label("ViceUnleashed"), "the menu is open too")
  w.hold("start", true)
  w.step(1, 0.6)
  eq(#fake.draws, 0, "nothing as the pause comes")
  eq(w.st.hide & (1 << 12), 0, "and the arrows are the game's again, for its own menu")
  hold(9000)
  w.step(3, 0.6)  -- (the press that closed the pause is still down)
  ok(not label("ViceUnleashed"), "the menu stays shut")
  if state().wheelie then ok(#fake.draws > 0, "the dial is back at once") end
  ok(not w.logged("still up as that came"), "nothing to report")
end)

test("no pause came after all: two seconds later the dial is back", function()
  local w = getOn()
  w.throttle = 1
  w.step(30, 1)
  w.press("start", 4, 1)
  w.step(100, 1)
  eq(#fake.draws, 0, "still nothing after 1.6 s")
  w.step(60, 1)
  ok(label("KICK"), "back")
end)

test("a press the plugin holds back (the touchpad's map) clears the screen, and the plugin is told so", function()
  local w = rideWheelie()
  local function shown()
    local last
    for _, e in ipairs(fake.emitted) do if e.name == "viceunleashed:shown" then last = e.json end end
    return last
  end
  eq(shown(), '{"on":1}', "something is on the screen")
  fake.event("viceunleashed:hold", '{"buttons":1048576}')
  w.step(1, 0.6)
  eq(#fake.draws, 0, "nothing any more")
  eq(shown(), '{"on":0}', "and the plugin knows")
end)

test("a pause that came unseen with the picture up is said in the log", function()
  local w = rideWheelie()
  hold(3000)
  w.step(1, 0.6)
  ok(w.logged("still up as that came"), "said")
end)

test("an arrow's menu fades after it is let go: nothing until then, and a tap is over at once", function()
  local w = getOn()
  w.throttle = 1
  w.step(30, 1)
  w.press("left", 30, 1)
  w.step(10, 1)
  eq(#fake.draws, 0, "just let go: nothing yet")
  w.step(25, 1)
  ok(label("KICK"), "back")
end)

test("a tap on an arrow (the game's blinkers) hides nothing; held a little longer than a tap, all is gone", function()
  local w = getOn()
  w.throttle = 1
  w.step(30, 1)
  for _, arrow in ipairs({"left", "right", "down"}) do
    w.hold(arrow, true)
    for i = 1, 10 do  -- (0.16 s)
      w.step(1, 1)
      ok(label("KICK"), arrow .. " down for " .. i .. " frames: still there")
    end
    w.hold(arrow, false)
    for i = 1, 40 do
      w.step(1, 1)
      ok(label("KICK"), arrow .. " let go, frame " .. i .. ": still there")
    end
    w.hold(arrow, true)
    w.step(14, 1)  -- (0.22 s)
    for _ = 1, 60 do
      w.step(1, 1)
      eq(#fake.draws, 0, arrow .. " held: nothing over the game's menu")
    end
    w.hold(arrow, false)
    w.step(40, 1)
    ok(label("KICK"), arrow .. " let go: back")
  end
end)

test("the mod's menu doesn't open in the first moment of an arrow either, before anything is hidden", function()
  local w = H.sim()
  w.step(10)
  w.hold("left", true)
  w.step(3)
  fake.press("F12")
  w.step(2)
  ok(not label("ViceUnleashed"), "F12 with the arrow just down opens nothing")
end)

test("in Quick Navigation R1 is the game's: the mod's menu doesn't open, nor with F12", function()
  local w = H.sim()
  w.step(10)
  w.hold("down", true)
  w.step(20)
  w.hold("rb", true)
  w.step(60)
  fake.press("F12")
  w.step(2)
  eq(#fake.draws, 0, "nothing opens over it")
  eq(w.st.hide & (1 << 12), 0, "and the arrow stays the game's")
  w.hold("down", false) w.hold("rb", false)
  w.step(60)
  eq(#fake.draws, 0, "nor afterwards")
  w.hold("rb", true)
  w.step(5)
  w.hold("right", true)
  w.step(3)
  ok(w.st.hide & (1 << 14) ~= 0, "R1 first: the arrow is kept from the game, so its menu doesn't come")
  w.step(40)
  ok(label("ViceUnleashed"), "and the mod's menu opens")
  w.step(60)
  ok(label("ViceUnleashed"), "held on: it stays")
end)

test("the menu closed with R1 + D-pad right: the arrow stays kept until it is let go", function()
  local w = H.sim()
  w.step(10)
  fake.press("F12")
  w.step(3)
  w.hold("rb", true) w.hold("right", true)
  w.step(40)
  ok(not label("ViceUnleashed"), "closed")
  w.hold("rb", false)
  w.step(30)
  ok(w.st.hide & (1 << 14) ~= 0, "no Quick Navigation from the same press")
  w.hold("right", false)
  w.step(3)
  eq(w.st.hide & (1 << 14), 0, "let go: the game's again")
end)

test("the menu open on foot: its buttons are kept from the game there too", function()
  local w = H.sim()
  w.step(10)
  fake.enter(nil)
  w.step(3)
  fake.press("F12")
  w.step(3)
  ok(label("ViceUnleashed") and w.st.hide & (1 << 13) ~= 0, "D-pad left opens no radio menu under it")
  fake.press("F12")
  w.step(3)
  eq(w.st.hide, 0, "none once it is shut")
end)

test("without the plugin an arrow held is the game's: the mod's menu shuts", function()
  local w = H.sim({plugin = false})
  w.step(10)
  fake.press("F12")
  w.step(3)
  w.press("down", 5)
  w.step(3)
  ok(label("ViceUnleashed"), "a tap works the menu")
  w.hold("left", true)
  w.step(20)
  eq(#fake.draws, 0, "held, the menu is gone")
end)
