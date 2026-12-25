-- The guide: the game's own wheelie, with the dial showing the bike's real angle and where it is at its best.
local H = dofile("tests/support/bikesim.lua")

local function state() return fake.mod_vh.exports.state().bike end

-- the game's own wheelie in the stand-in: the bike's nose taken up to ANGLE degrees at the speed and kept there
-- for so many frames, as the game keeps it on the throttle with the stick back (the stand-in's own pitching
-- isn't the game's: only what the mod does with the angle is under test)
local function gameWheelie(w, speed, angle, frames)
  if w.speed() < speed then w.rollTo(speed) end
  for i = 1, frames do
    w.st.s = speed
    w.st.pitch = math.min(angle, i * 3) * math.pi / 180
    w.st.w.p = 0
    w.step(1, 0.5, 0, 0, 1)
  end
end

test("with the guide the wheelie is the game's own: the mod pushes nothing, the needle is the bike's real angle",
function()
  local w = H.sim({config = H.GUIDE})
  w.step(30)
  gameWheelie(w, 12, 38, 150)
  eq(state().wheelie, "wheelie", "the game's wheelie is seen")
  ok(state().guide, "the guide is on")
  eq(w.st.turnPushes, 0, "not one turning push")
  -- the dial runs from 6 degrees to 62: the needle is where the nose is
  local want = (w.pitch() - 34) / 28
  ok(math.abs(state().needle - want) < 0.03, "the needle is the angle: " .. state().needle .. " for " .. w.pitch())
  ok(w.has(" m"), "and the dial shows")
  -- let go and the front comes down by itself: the wheelie ends as the game ends it, and nothing sets it down
  local guard = 0
  while state().wheelie and guard < 300 do w.step(1, 0, 0, 0, 0) guard = guard + 1 end
  eq(state().wheelie, nil, "down")
  ok(w.logged("ended: down"), "ended by the front coming down, not by the needle")
  ok(not w.logged("ended: loop") and not w.logged("ended: fall"))
  w.step(60, 0.3)
  eq(w.st.turnPushes, 0, "still not a push")
  ok(w.st.driver, "and nobody was thrown off")
end)

test("the green spot is the best angle at the speed the bike is going: lower the faster it goes", function()
  local function idealAt(speed)
    fake.reset()
    local w = H.sim({config = H.GUIDE})
    w.step(30)
    gameWheelie(w, speed, 35, 200)
    eq(state().wheelie, "wheelie", "a wheelie at " .. speed)
    return state().ideal, state().spot
  end
  local slow, slowSpot = idealAt(7)
  local mid = idealAt(15)
  local fast, fastSpot = idealAt(26)
  ok(math.abs(slow - 44) < 0.5, "44 degrees when slow: " .. slow)
  ok(math.abs(mid - 37) < 0.5, "37 at 15 m/s: " .. mid)
  ok(fast < 27 and fast > 24, "about 26 at 26 m/s: " .. fast)
  ok(slowSpot > fastSpot + 0.4, "the spot moves along the dial with it: " .. slowSpot .. " to " .. fastSpot)
end)

test("the spot goes with the speed during a wheelie, and the game's own wheelie counts too", function()
  local w = H.sim({config = H.GUIDE})
  w.step(30)
  gameWheelie(w, 10, 41, 150)
  local was = state().ideal
  gameWheelie(w, 24, 28, 200)
  ok(state().wheelie, "still up")
  ok(state().ideal < was - 8, "faster, the spot has come down: " .. was .. " to " .. state().ideal)
  local metres = state().distance
  ok(metres > 50, "its metres are counted: " .. metres)
  local guard = 0
  while state().wheelie and guard < 300 do w.step(1, 0, 0, 0, 0) guard = guard + 1 end
  local shown = state().shown
  ok(shown and shown.metres and math.abs(shown.metres - metres) < 12, "and shown when it is over")
  ok(shown.best, "the longest so far")
  eq(w.st.turnPushes, 0, "with nothing pushed all the way")
end)

test("with no controller the wheelie is the game's own with the dial as a guide, whatever the setting", function()
  local w = H.sim({config = H.with({key_lean_back = '""'})})  -- (the balance wheelie, and no lean keys)
  w.st.noPad = true
  w.step(90)
  ok(state().guide, "no controller: the guide rides")
  w.rollTo(12)
  ok(w.speed() >= 12, "the keys' throttle is the game's: " .. w.speed())
  gameWheelie(w, 12, 38, 150)
  eq(state().wheelie, "wheelie", "the game's wheelie is seen")
  eq(w.st.turnPushes, 0, "and nothing is pushed")
  local want = (38 - 34) / 28
  ok(math.abs(state().needle - want) < 0.03, "the needle is the bike's angle: " .. state().needle)
  ok(w.has(" m"), "and the dial shows")
end)

test("a controller that isn't read for a moment is still there: the balance wheelie goes on", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(8)
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  eq(state().wheelie, "wheelie", "up")
  ok(not state().guide, "the balance wheelie")
  local before = w.st.turnPushes
  w.st.noPad = true
  w.step(20, 1, 0, 0, 1)  -- a third of a second with no controller read
  w.st.noPad = false
  ok(not state().guide, "still the balance wheelie")
  eq(state().wheelie, "wheelie", "still up")
  ok(w.st.turnPushes > before + 10, "and still carried")
end)

test("a controller that goes for good mid-wheelie hands the wheelie to the game, counted as far as it got", function()
  local w = H.sim({config = H.with({key_lean_back = '""'})})
  w.step(30)
  w.rollTo(8)
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  for _ = 1, 120 do
    local s = state()
    local b = s.needle and s.needle - (s.spot or 0) or 0
    w.step(1, math.max(0, math.min(1, (s.hold or 0.6) - b)), 0, 0, math.max(-1, math.min(1, -3 * b)))
  end
  eq(state().wheelie, "wheelie", "up, three seconds in")
  w.st.noPad = true
  -- (the keys' throttle is all or nothing: tapped to keep the needle about the spot)
  for _ = 1, 70 do
    local s = state()
    w.step(1, (s.needle or 0) < (s.spot or 0) and 1 or 0)
  end
  ok(state().guide, "the guide has it")
  ok(w.logged("ended: handed over"), "the mod's wheelie ended there")
  local pushes = w.st.turnPushes
  w.step(120, 1)
  eq(w.st.turnPushes, pushes, "and nothing is pushed from then on, not even a set-down")
  -- the controller is back: the balance wheelie again, from the next pull on the stick
  w.st.noPad = false
  local guard = 0
  while w.speed() > 12 and guard < 600 do w.step(1, 0, 1) guard = guard + 1 end
  ok(not state().guide, "the controller is back: the balance wheelie")
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  eq(state().wheelie, "wheelie", "and it lifts again")
  ok(w.st.turnPushes > pushes, "carried by the mod")
end)
