-- The clutch, the limiter's buzz, and the phone.
local H = dofile("tests/support/carsim.lua")
local T = H.T
local CLUTCH = H.with({clutch = true})
local L1 = 1 << 9  -- SDL_GAMEPAD_BUTTON_LEFT_SHOULDER

local function toFirstTop(w)
  local guard = 0
  while w.st.speed < T[1] * 0.97 and guard < 60 * 30 do w.step(1, 1) guard = guard + 1 end
end

test("the clutch is off unless turned on: L1 does nothing and stays the game's", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(5, 0)
  fake.pad_state.lb = true
  w.step(60, 1)
  eq(w.st.hide & L1, 0, "L1 not kept from the game")
  ok(w.st.speed > 5, "drives with L1 held: " .. w.kmh())
  ok(not w.label("CLUTCH"), "no CLUTCH on the panel")
end)

test("held, the clutch takes the drive away: the car stays put, and the revs follow the throttle to the limiter",
  function()
  local w = H.sim({config = CLUTCH})
  fake.enter(w.car)
  w.step(5, 0)
  fake.pad_state.lb = true
  w.step(60 * 2, 1)
  ok(w.st.speed < 0.3, "stays put: " .. w.kmh())
  ok(w.label("LIMITER"), "revved to the limiter")
  ok(w.st.hide & L1 ~= 0, "L1 kept from the game")
  w.step(60, 0)
  ok(w.label("CLUTCH"), "off the throttle the panel says CLUTCH")
  ok(w.st.speed < 0.3, "still put")
end)

test("rolling with the clutch in, the car coasts: no drive and nothing holding it back", function()
  local w = H.sim({config = CLUTCH})
  fake.enter(w.car)
  toFirstTop(w)
  fake.pad_state.lb = true
  w.step(2, 1)
  local at = w.st.speed
  w.step(60, 1)
  ok(w.st.speed < at - 0.2 and w.st.speed > at - 1.5,
    string.format("coasts down gently with the throttle in: %.2f -> %.2f", at, w.st.speed))
end)

test("let out with the revs up, the clutch kicks: a moment of extra power, then back", function()
  local w = H.sim({config = CLUTCH})
  fake.enter(w.car)
  w.step(5, 0)
  fake.pad_state.lb = true
  w.step(60, 1)
  fake.pad_state.lb = false
  w.step(2, 1)
  ok(w.st.power > 1.9, "power on the kick: " .. w.st.power)
  w.step(40, 1)
  ok(w.st.power <= 1.4001, "back to normal after: " .. w.st.power)
  ok(w.st.speed > 3, "pulled away: " .. w.kmh())
end)

test("let out with the revs down, or with the kick at 0, there's no kick", function()
  local w = H.sim({config = CLUTCH})
  fake.enter(w.car)
  w.step(5, 0)
  fake.pad_state.lb = true
  w.step(60, 0)
  fake.pad_state.lb = false
  w.step(2, 1)
  ok(w.st.power <= 1.0001, "no kick from idle: " .. w.st.power)
  fake.reset()
  local z = H.sim({config = H.with({clutch = true, clutch_kick = 0.0})})
  fake.enter(z.car)
  z.step(5, 0)
  fake.pad_state.lb = true
  z.step(60, 1)
  fake.pad_state.lb = false
  z.step(2, 1)
  ok(z.st.power <= 1.0001, "no kick at 0: " .. z.st.power)
end)

test("with the clutch held a shift is instant: the car pulls as soon as it's let out", function()
  local w = H.sim({config = H.with({clutch = true, shift_time = 0.5})})
  fake.enter(w.car)
  toFirstTop(w)
  fake.pad_state.lb = true
  w.step(3, 1)
  w.press("b")
  eq(w.gear(), "2", "shifted")
  fake.pad_state.lb = false
  local at = w.st.speed
  w.step(12, 1)
  ok(w.st.speed > at + 0.3, string.format("pulling at once, inside what would be the shift's gap: %.2f -> %.2f", at,
    w.st.speed))
end)

test("the clutch does nothing while the phone is open, and L1 goes back to the game", function()
  local w = H.sim({config = CLUTCH})
  fake.enter(w.car)
  w.step(30, 1)
  fake.phone_open = true
  fake.pad_state.lb = true
  w.step(30, 1)
  eq(w.st.hide, 0, "every button back to the game")
  local at = w.st.speed
  w.step(30, 1)
  ok(w.st.speed > at, "still driving")
  fake.phone_open = false
  w.step(30, 1)
  ok(w.st.hide & L1 ~= 0, "kept again once the phone is away")
end)

test("a keyboard key can be the clutch", function()
  local w = H.sim({config = H.with({clutch = true, key_clutch = '"C"'})})
  fake.enter(w.car)
  w.step(5, 0)
  fake.key("C", true)
  w.step(60, 1)
  ok(w.st.speed < 0.3, "held by the key: " .. w.kmh())
  fake.key("C", false)
  w.step(30, 1)
  ok(w.st.speed > 1, "let out: " .. w.kmh())
end)

test("the clutch's button and key are claimed while it's on", function()
  local w = H.sim({config = H.with({clutch = true, key_clutch = '"C"'})})
  w.step(2)
  local labels = {}
  for _, c in pairs(fake.key_claims) do if not c.label:find("rally stage") then labels[#labels + 1] = c.keys .. " " .. c.label end end
  table.sort(labels)
  eq(table.concat(labels, ", "), "123 menu, 196 shift up, 197 shift down, 199,200 automatic / manual, " ..
    "199,206 menu, 199,210 next camera, 200 clutch, 33 shift up, 34 shift down, 66 hop, 67 clutch, 84 lean forward, 88 stunts, in an aircraft, " ..
    "90 lean back", "claims")
end)

-- ---- the limiter's buzz

local function shakes()
  local held, stops = {}, 0
  for _, c in ipairs(fake.called("PAD::SET_CONTROL_SHAKE")) do if c.args[2] == 250 then held[#held + 1] = c end end
  for _ in ipairs(fake.called("PAD::STOP_CONTROL_SHAKE")) do stops = stops + 1 end
  return held, stops
end

test("from the shift point the pad rumbles on every frame, both motors in turn, until the shift; not with the buzz off",
function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 12, 1)
  local held, stops = shakes()
  ok(#held >= 1, "it rumbles on the limiter")
  eq(stops, 0, "and nothing stops it while the throttle is in")
  -- at the top of the slider the heavy motor (180) and the light one (255) are asked for in turn, one a frame, so
  -- the whole pad shakes (his word, Dec 21, 2:26 AM: "Maybe if everything was vibrating at the same time")
  local heavy, light = 0, 0
  for i, c in ipairs(held) do
    ok(c.args[3] == 180 or c.args[3] == 255, "the heavy motor or the light one: " .. c.args[3])
    if c.args[3] == 180 then heavy = heavy + 1 else light = light + 1 end
    if i > 1 then ok(c.args[3] ~= held[i - 1].args[3], "in turn, never the same one twice running") end
  end
  ok(math.abs(heavy - light) <= 1, "as often the one as the other: " .. heavy .. " and " .. light)
  -- held for a second more: asked again on every frame, so the game's own shakes can't take its place
  local before = #held
  w.step(60, 1)
  held, stops = shakes()
  eq(#held - before, 60, "one each frame")
  eq(stops, 0, "still no gap")
  -- the shift ends it at once
  w.press("b")
  w.step(3, 1)
  local _, after = shakes()
  eq(after, 1, "the upshift stops the rumble")
  fake.reset()
  local q = H.sim({config = H.with({limiter_buzz = false})})
  fake.enter(q.car)
  q.step(60 * 12, 1)
  eq(#fake.called("PAD::SET_CONTROL_SHAKE"), 0, "none with the buzz off")
end)

test("the rumble stops off the throttle, starts again in the next gear, and the slider sets its strength", function()
  local w = H.sim({config = H.with({buzz_strength = 1.5})})
  fake.enter(w.car)
  w.step(60 * 12, 1)
  local held = shakes()
  ok(#held >= 1, "it rumbles")
  eq(held[1].args[3], 90, "half the slider is half the number")
  for _, c in ipairs(held) do eq(c.args[3], 90, "below the top of the slider it is the heavy motor alone") end
  w.step(60, 0)
  local _, stops = shakes()
  eq(stops, 1, "off the throttle it stops, once")
  held = shakes()
  local n = #held
  w.step(60, 0)
  held, stops = shakes()
  eq(#held, n, "and stays quiet")
  eq(stops, 1, "without stopping it again")
  w.press("b")
  for _ = 1, 60 * 10 do w.step(1, 1) end
  held = shakes()
  ok(#held > n, "at the next gear's shift point it rumbles again")
end)

-- ---- the phone

test("with the phone open the drift camera stands aside for the game's own, and comes back when it closes", function()
  local w = H.sim({config = H.with({drift_cam = true})})
  fake.enter(w.car)
  w.step(60 * 2, 1)
  ok(w.camOn(), "the drift camera shows")
  fake.phone_open = true
  w.step(2, 1)
  ok(not w.camOn(), "the game's camera with the phone open")
  w.step(60, 1)
  ok(not w.camOn(), "and while it stays open")
  fake.phone_open = false
  w.step(60, 1)
  ok(w.camOn(), "back once it closes")
  fake.phone_open = true
  w.step(30, 1)
  fake.phone_open = false
  w.step(60, 1)
  ok(w.camOn(), "and again")
  eq(w.count("the phone is open"), 1, "said once in the log")
end)

-- ---- race mode and the drift camera

-- His word (Dec 23, 3:43 AM): "I just want race mode to get rid of the Drift Torque and then have the chase cam still
-- on." (Before, race mode gave the camera back to the game.)

test("holding L1 for the game's wheel (weapons, healing, outfits) stands the drift camera aside, unless L1 is the " ..
  "clutch", function()
  local w = H.sim({config = H.with({drift_cam = true})})
  fake.enter(w.car)
  w.step(60 * 2, 1)
  ok(w.camOn(), "the drift camera shows")
  fake.pad_state.lb = true
  w.step(20, 1)
  ok(not w.camOn(), "the game's camera while L1 is held")
  eq(w.st.hide & L1, 0, "and L1 is the game's")
  fake.pad_state.lb = false
  w.step(60, 1)
  ok(w.camOn(), "back after")
  fake.reset()
  local c = H.sim({config = H.with({drift_cam = true, clutch = true})})
  fake.enter(c.car)
  c.step(60 * 2, 1)
  fake.pad_state.lb = true
  c.step(20, 1)
  ok(c.camOn(), "with the clutch on L1, L1 is the clutch: the drift camera stays")
end)
