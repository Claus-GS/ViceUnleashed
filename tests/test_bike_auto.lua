-- Wheelies that balance themselves (wheelie_auto, the menu's "Automatic"): the stick back holds the front at one angle,
-- the throttle and the brake only set the speed.
local H = dofile("tests/support/bikesim.lua")
local function state() return fake.mod_vh.exports.state().bike end
local KEY = {motorbike = "balance_point", quad = "balance_point_quad", bicycle = "balance_point_bicycle"}

-- (gameLift: the game's own wheelie, on the throttle with the stick back, pulling at it as well)
local function ride(opts, changes, speed)
  local c = {wheelie_auto = true}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts = opts or {}
  opts.config = H.with(c)
  local w = H.sim(opts)
  w.step(30)
  w.rollTo(speed or 12)
  return w
end
-- N frames with the stick back: the least and the most of the nose's angle
local function hold(w, n, throttle, brake, lx, ly)
  local least, most = 999, -999
  for i = 1, n do
    w.step(1, type(throttle) == "function" and throttle(i) or throttle, brake or 0, lx or 0, ly or 1)
    least, most = math.min(least, w.pitch()), math.max(most, w.pitch())
  end
  return least, most
end

for _, kind in ipairs({"motorbike", "quad", "bicycle"}) do
  test("a " .. kind .. " comes up to the angle, not past it, and stays there whatever the throttle does", function()
    for _, angle in ipairs({20, 32, 55}) do
      fake.reset()
      local w = ride({kind = kind}, {[KEY[kind]] = angle})
      local _, top = hold(w, 90, 1)
      ok(top < angle + 1.5, angle .. ": up to " .. top)
      local least, most = hold(w, 600, function(i) return i % 60 < 30 and 1 or 0 end)
      eq(state().wheelie, "wheelie", "ten seconds on")
      ok(least > angle - 1.5 and most < angle + 1.5, angle .. ": held at " .. least .. " to " .. most)
      ok(state().auto and not state().guide and state().needle == nil and state().dial == nil, "no needle, no dial")
    end
  end)
end

test("with the game's own wheelie pulling at it, and pushes worth less or more than thought, it is held too", function()
  for _, c in ipairs({{0.6, 8}, {1, 4}, {2, 3}, {3, 3}}) do
    fake.reset()
    local w = ride({gameLift = 6, turnGain = c[1]})
    hold(w, 90, 1)
    local least, most = hold(w, 480, function(i) return i % 60 < 30 and 1 or 0 end)
    eq(state().wheelie, "wheelie")
    ok(least > 32 - c[2] and most < 32 + c[2], "x" .. c[1] .. ": " .. least .. " to " .. most)
  end
end)

test("on slow frames it doesn't shake", function()
  H.DT = 1 / 30
  local w = ride({turnGain = 3})
  fake.frame_ms = 33
  hold(w, 60, 1)
  local least, most = hold(w, 120, 0.6)
  H.DT = 1 / 60
  ok(most - least < 1.5, least .. " to " .. most)
end)

test("the throttle and the brake set the speed, with the front up all along", function()
  local w = ride()
  hold(w, 60, 1)
  local v = w.speed()
  hold(w, 180, 1)
  ok(w.speed() > v + 8, "faster: " .. v .. " to " .. w.speed())
  v = w.speed()
  local least = hold(w, 60, 0, 0.6)
  ok(w.speed() < v - 4, "slower: " .. v .. " to " .. w.speed())
  ok(state().wheelie and least > 28, "still up: " .. least)
end)

test("the stick let go sets it down, and pulled back again on the way it comes up again", function()
  local w = ride()
  hold(w, 90, 0.6)
  w.step(5, 0.6, 0, 1, 0)
  eq(state().wheelie, "wheelie", "through its middle for a moment, from one side to the other")
  hold(w, 30, 0.6)
  w.step(14, 0.6, 0, 0, 0)
  eq(state().wheelie, nil, "let go")
  ok(w.logged("ended: let go (by itself: asked for 32 degrees"), "the log says how it was held")
  ok(w.pitch() > 5 and w.pitch() < 32, "on its way down: " .. w.pitch())
  hold(w, 60, 0.6)
  eq(state().wheelie, "wheelie", "pulled again")
  ok(math.abs(w.pitch() - 32) < 2, "back up: " .. w.pitch())
  w.step(3, 0.6, 0, 0, -1)
  eq(state().wheelie, nil, "pushed forward: at once")
  w.step(60, 0.6)
  ok(w.pitch() < 0.5 and w.st.driver, "down on both wheels")
end)

test("the front comes up on a little throttle, not off it, on the brake or from a hop's flick", function()
  local w = ride()
  hold(w, 60, 0)
  eq(w.st.turnPushes, 0, "leant back with the throttle shut")
  hold(w, 30, 0.6, 0.6)
  eq(w.st.turnPushes, 0, "on the brake")
  hold(w, 60, 0.35)
  eq(state().wheelie, "wheelie", "a third of the throttle")
  fake.reset()
  w = ride()
  hold(w, 10, 0.6)
  w.step(1, 0.6, 0, 0, 0)
  w.step(8, 0.6, 0, 0, -1)
  ok(w.st.hops > 0, "the flick hops")
  eq(state().wheelie, nil)
end)

test("it steers, and a medium speed is held in it", function()
  local w = ride({oneWheel = true}, {}, 14)
  hold(w, 60, 1)
  local least, most = hold(w, 60, 0.5, 0, 0.8, 0.5)
  ok(w.st.yawPushes > 20 and w.st.sidePushes > 20, "pushed round the bend")
  ok(least > 29 and most < 35, "as high as ever: " .. least .. " to " .. most)
  fake.reset()
  w = ride({}, {wheelie_hold_speed = true, wheelie_speed = 40}, 14)
  hold(w, 240, 1)
  hold(w, 240, 1)
  ok(math.abs(w.speed() * 3.6 - 40) < 2, "40 km/h: " .. w.speed() * 3.6)
  eq(state().wheelie, "wheelie")
end)

test("a stoppie holds itself as well, on the brake with the stick forward", function()
  local w = ride({}, {}, 22)
  hold(w, 45, 0, 0.8, 0, -1)
  eq(state().wheelie, "stoppie")
  local least, most = hold(w, 45, 0, 0.6, 0, -1)
  ok(least > -24 and most < -14, "about 19 degrees: " .. least .. " to " .. most)
  w.step(3, 0, 0.6, 0, 0.5)
  eq(state().wheelie, nil, "the stick back: set down")
end)

test("a lean key holds it on the keyboard", function()
  local w = ride()
  w.st.noPad = true
  w.step(90, 0.6)
  fake.key("Z", true)
  w.step(120, 1)
  eq(state().wheelie, "wheelie")
  ok(math.abs(w.pitch() - 32) < 2, "at the angle: " .. w.pitch())
  fake.key("Z", false)
  w.step(30, 1)
  eq(state().wheelie, nil, "the key let go")
end)

test("its longest has a best of its own: the one the rider balanced stays", function()
  local w = ride({store = '{"best":{"wheelie":50,"stoppie":7}}'})
  hold(w, 400, 1)
  w.step(60, 0.5, 0, 0, 0)
  local b = state().best
  eq(b.wheelie, 50)
  ok(b.wheelie_auto > 60, "its own: " .. b.wheelie_auto)
  ok(state().shown == nil or state().shown.metres == b.wheelie_auto)
end)

test("the drag car's wheelie is balanced by the driver still", function()
  local w = H.sim({kind = "car", config = H.with({drag = true, ignition = false, wheelie_auto = true}, H.BOTH)})
  fake.pad_state = {lx = 0, ly = 0}
  w.step(30, 0, 0)
  w.step(40, 1, 1)
  w.step(60, 1, 0)
  eq(state().wheelie, "wheelie")
  ok(state().needle, "on the dial")
end)

test("who had \"With a dial\" picked has the automatic one, from the menu's store or from config.lua", function()
  H.sim({store = '{"menu":{"wheelie_guide":true,"wheelies":true}}'}).step(5)
  ok(state().auto, "from the store")
  local kept = fake.files["store.json"]
  ok(kept:find('"wheelie_auto":true', 1, true) and not kept:find("wheelie_guide", 1, true), "kept under its new name")
  fake.reset()
  H.sim({store = '{"menu":{"wheelie_guide":false}}'}).step(5)
  ok(not state().auto, "\"You balance\" stays")
  fake.reset()
  local w = H.sim({config = (H.CONFIG:gsub("wheelie_auto = false", "wheelie_guide = true"))})
  w.step(5)
  ok(state().auto and not w.logged("unknown setting"), "from an old config.lua")
end)
