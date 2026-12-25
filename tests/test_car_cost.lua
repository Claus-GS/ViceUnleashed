-- What a frame costs. His word, Dec 23: "Is 15 milliseconds of frame acceptable?", "how can we lower that to the
-- least for lower specs". Two things here:
-- 1. ViceHook sets its screen hooks up at a mod's first question about the phone (about half a second, once a game
--    start). That question came in the first frame in a car; now it is asked as the mod loads.
-- 2. A frame asks ViceHook for the pad, the phone, the game's clock and the screen's size once each, however many
--    parts of the mod want them.
local H = dofile("tests/support/carsim.lua")

local function run(w, n, throttle)
  for _ = 1, n do
    fake.game_time = fake.game_time + 16
    w.step(1, throttle or 1)
  end
end
local function asked() return {pad = fake.reads.pad, phone = fake.reads.phone, game_time = fake.reads.game_time,
  screen = fake.reads.screen} end
local function perFrame(w, n, throttle)
  local a = asked()
  run(w, n, throttle)
  local b = asked()
  return {pad = (b.pad - a.pad) / n, phone = (b.phone - a.phone) / n, game_time = (b.game_time - a.game_time) / n,
    screen = (b.screen - a.screen) / n}
end

test("the phone is first asked about as the mod loads, not in the first frame in a car", function()
  fake.reset()
  local w = H.sim({config = H.with({drift_cam = true})})
  eq(fake.reads.phone, 1, "asked once at the load")
  ok(w ~= nil)
end)

test("a mod switched off in the menu doesn't ask about the phone at all", function()
  fake.reset()
  fake.files["store.json"] = '{"menu":{"mod_on":false}}'
  H.sim({config = H.with({drift_cam = true})})
  eq(fake.reads.phone, 0)
end)

test("driving with the drift camera and the gear panel: one question of each kind a frame", function()
  for _, style in ipairs({1, 2, 3, 4, 5, 6}) do
    fake.reset()
    local w = H.sim({config = H.with({drift_cam = true, panel_style = style})})
    fake.pad_state = {}
    fake.enter(w.car)
    run(w, 60 * 3)
    local f = perFrame(w, 200)
    ok(f.pad <= 1, "style " .. style .. ": the pad " .. f.pad .. " times a frame")
    ok(f.phone <= 1, "style " .. style .. ": the phone " .. f.phone .. " times a frame")
    ok(f.game_time <= 1, "style " .. style .. ": the clock " .. f.game_time .. " times a frame")
    ok(f.screen <= 1, "style " .. style .. ": the screen " .. f.screen .. " times a frame")
    ok(f.pad > 0 and f.game_time > 0, "and they are still asked")
  end
end)

test("with the menu open, and on foot: still one of each a frame at most", function()
  fake.reset()
  local w = H.sim({config = H.with({drift_cam = true})})
  fake.pad_state = {}
  fake.enter(w.car)
  run(w, 60 * 3)
  fake.press("F12")
  run(w, 2)
  local f = perFrame(w, 100)
  -- (with a window open ViceHook's own Lua reads the pad once more, to move its cursor: that one isn't the mod's)
  ok(f.pad <= 2 and f.phone <= 1 and f.game_time <= 1 and f.screen <= 1,
    string.format("menu open: pad %.2f, phone %.2f, clock %.2f, screen %.2f", f.pad, f.phone, f.game_time, f.screen))
  fake.press("F12")
  run(w, 2)
  fake.enter(nil)
  f = perFrame(w, 100, 0)
  ok(f.pad <= 1 and f.phone <= 1 and f.game_time <= 1 and f.screen <= 1,
    string.format("on foot: pad %.2f, phone %.2f, clock %.2f, screen %.2f", f.pad, f.phone, f.game_time, f.screen))
end)

test("a button pressed in one frame is seen in that frame, and gone in the next once let go", function()
  fake.reset()
  local w = H.sim({config = H.with({drift_cam = true})})
  fake.pad_state = {}
  fake.enter(w.car)
  run(w, 60 * 3, 1)
  local g = tonumber(w.gear())
  fake.pad_state = {b = true}
  run(w, 1, 1)
  fake.pad_state = {}
  run(w, 30, 1)
  eq(tonumber(w.gear()), g + 1, "one press of Circle, one gear up")
  fake.pad_state = {b = true}
  run(w, 1, 1)
  fake.pad_state = {}
  run(w, 30, 1)
  eq(tonumber(w.gear()), g + 2, "and again")
end)

test("the phone opening is seen on the frame it opens: the drift camera stands aside", function()
  fake.reset()
  local w = H.sim({config = H.with({drift_cam = true})})
  fake.pad_state = {}
  fake.enter(w.car)
  run(w, 60 * 3)
  fake.phone_open = true
  run(w, 2)
  local said = false
  for _, l in ipairs(fake.logs) do if l:find("the phone is open", 1, true) then said = true end end
  ok(said, "the camera stood aside for the phone")
  fake.phone_open = false
end)
