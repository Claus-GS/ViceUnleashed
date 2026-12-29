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

-- a steep wheelie's engine, as claus's logs have it: next to nothing over 45 degrees once it is moving
local STEEP = {steep = 0.15, brakeUp = 1}
for _, angle in ipairs({50, 60}) do
  test("at " .. angle .. " degrees too the triggers have the speed, both ways", function()
    local w = ride(STEEP, {balance_point = angle, manual_bikes = false}, 14)
    local function go(n, throttle, brake)
      local v = w.speed()
      local least, most = hold(w, n, throttle, brake)
      eq(state().wheelie, "wheelie", "still up")
      ok(least > angle - 3 and most < angle + 3, "held: " .. least .. " to " .. most)
      ok(not w.st.badPush and (w.st.mostPace or 0) <= 0.31, "gentle: " .. (w.st.mostPace or 0))
      return (w.speed() - v) * 60 / n
    end
    hold(w, 90, 1)
    local full = go(180, 1)
    ok(full > 2.5 and full < 6, "wide open: " .. full .. " m/s2")
    ok(w.speed() * 3.6 > 80, "in three seconds: " .. w.speed() * 3.6)
    local shut = go(60, 0)
    ok(shut < 0 and shut > -4, "shut it rolls: " .. shut)
    local brake = go(60, 0, 1)
    ok(brake < -5, "on the brake: " .. brake)
    local some = go(120, 0.5)
    ok(some > 0.5 and some < full, "half of it, less: " .. some)
    go(1500, 0.5)
    local half = w.speed()
    go(1500, 1)
    ok(w.speed() > half + 8, "further in is faster: " .. half .. ", " .. w.speed())
  end)
end

test("an engine that does it by itself gets no help", function()
  local w = ride({accel = 14}, {}, 12)
  hold(w, 60, 1)
  w.st.pacePushes = 0
  hold(w, 60, 1)
  eq(w.st.pacePushes, 0)
end)

test("with manual gears it isn't pushed past the gear in hand, and the next one goes on from there", function()
  local function cap()
    for i = #fake.emitted, 1, -1 do
      local e = fake.emitted[i]
      if e.name == "viceunleashed:state" then return tonumber(e.json:match('"cap":([%d.]+)')) or 0 end
    end
    return 0
  end
  local w = H.sim({steep = 0.05, brakeUp = 1, config = H.with({wheelie_auto = true, balance_point = 50,
    kickstart = false}, H.BOTH)})
  w.step(30)
  w.rollTo(12)
  hold(w, 300, 1)
  eq(state().wheelie, "wheelie")
  local gear, top = fake.mod_vh.exports.state().gear, cap()
  ok(gear and top > 5 and top < 60, "held by its gear: " .. tostring(gear) .. ", " .. top)
  local first = w.speed()
  ok(first > top - 1.5, "and quickly up to its top: " .. first)
  w.st.pacePushes = 0
  hold(w, 60, function() w.st.s = top + 0.1 return 1 end)
  eq(w.st.pacePushes, 0, "at the limiter nothing pushes on")
  fake.pad_state.b = true
  w.step(4, 1, 0, 0, 1)
  fake.pad_state.b = false
  hold(w, 300, 1)
  eq(fake.mod_vh.exports.state().gear, gear + 1)
  ok(w.st.pacePushes > 100 and w.speed() > first + 3, "the next gear: " .. first .. " to " .. w.speed())
  ok(w.speed() < cap() + 0.5, "and not past that one's either: " .. w.speed() .. " of " .. cap())
end)

test("the wheelie lasts as long as the stick is back: over a jump, a stop, and the stick swept round", function()
  local w = ride({}, {}, 16)
  hold(w, 90, 0.6)
  w.launch(5)
  while w.st.air do w.step(1, 0, 0, 0, 1) end
  hold(w, 60, 0)
  eq(state().wheelie, "wheelie", "up again after a jump, the throttle shut")
  for i = 1, 60 do w.step(1, 0.6, 0, i % 12 < 6 and 1 or 0.9, i % 12 < 6 and 0.4 or -0.22) end
  eq(state().wheelie, "wheelie", "the stick swept round its side")
  local guard = 0
  while state().wheelie and guard < 600 do w.step(1, 0, 1, 0, 1) guard = guard + 1 end
  ok(not state().wheelie and w.speed() < 1.5, "braked to a stop it comes down: " .. w.speed())
  w.step(20, 0, 0, 0, 1)
  hold(w, 150, 1)
  eq(state().wheelie, "wheelie", "and up again on the throttle, the stick never let go")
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

test("it steers", function()
  local w = ride({oneWheel = true}, {}, 14)
  hold(w, 60, 1)
  local least, most = hold(w, 60, 0.5, 0, 0.8, 0.5)
  ok(w.st.yawPushes > 20 and w.st.sidePushes > 20, "pushed round the bend")
  ok(least > 29 and most < 35, "as high as ever: " .. least .. " to " .. most)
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
