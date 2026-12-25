-- Riding on the keyboard: two keys lean the rider, the throttle held holds the needle still, a key hops.
local H = dofile("tests/support/bikesim.lua")
local function state() return fake.mod_vh.exports.state().bike end
local STORE = '{"hints":{"keys":true}}'

local function keys(back, forward)
  fake.key("Z", back == true)
  fake.key("T", forward == true)
end
local function sim(opts)
  opts = opts or {}
  opts.store = opts.store or STORE
  local w = H.sim(opts)
  w.st.noPad = opts.pad ~= true
  w.step(70)
  return w
end
-- a wheelie got up: throttle and Z until the needle is there
local function up(w, v)
  w.rollTo(v or 9)
  keys(true)
  local n = 0
  while not state().needle and n < 120 do w.step(1, 1) n = n + 1 end
  keys()
  return n
end
-- A rider: sees the needle LATE frames late, holds the throttle, and presses a key while it is off the spot by more
-- than BAND. Rides for at most SECS; returns how long the wheelie lasted.
local function ride(w, secs, late, band, stoppie)
  local seen, t = {}, 0
  for i = 1, secs * 60 do
    local s = state()
    if not s.wheelie then break end
    seen[i] = (s.needle or 0) - (s.spot or 0)
    local off = seen[math.max(1, i - late)]
    local raise, lower = off < -band, off > band
    if stoppie then keys(lower, raise) w.step(1, 0, 1) else keys(raise, lower) w.step(1, 1) end
    t = i / 60
  end
  keys()
  return t
end

test("on the keyboard throttle and Z bring the front up, and it is the balance wheelie", function()
  local w = sim()
  ok(state().keys and not state().guide, "no controller: the keys ride, not the guide")
  local n = up(w)
  eq(state().wheelie, "wheelie", "up")
  ok(n < 90, "in " .. n .. " frames")
  ok(w.has(" m"), "with the dial")
  ok(not w.st.badPush, "with clean pushes")
end)

test("the throttle alone starts nothing on the keyboard, nor does Z alone", function()
  local w = sim()
  w.rollTo(9)
  w.step(60, 1)
  eq(state().wheelie, nil, "throttle")
  keys(true)
  w.step(60, 0)
  eq(state().wheelie, nil, "Z")
  eq(w.st.turnPushes, 0, "nothing pushed")
end)

test("a rider with ordinary reactions keeps it up on two keys at the normal difficulty", function()
  for _, seedFrames in ipairs({0, 17, 41, 77}) do
    fake.reset()
    local w = sim()
    w.step(seedFrames)
    up(w)
    local t = ride(w, 15, 14, 0.12)
    ok(t >= 14.9, "15 s with a quarter second's delay: " .. t)
  end
end)

test("the difficulty still counts on the keyboard, and at 1 it holds itself on the throttle", function()
  local w = sim({config = H.with({wheelie_difficulty = 1})})
  up(w)
  w.step(480, 1)
  eq(state().wheelie, "wheelie", "8 s with the throttle alone")
  fake.reset()
  w = sim({config = H.with({wheelie_difficulty = 10})})
  up(w)
  w.step(480, 1)
  eq(state().wheelie, nil, "at 10 it doesn't")
end)

test("the keys do what they say: Z up, T down, the throttle let go drops it, the brake too", function()
  local function after(back, forward, throttle, brake)
    fake.reset()
    local w = sim()
    up(w)
    ride(w, 2, 8, 0.05)
    eq(state().wheelie, "wheelie", "up for two seconds")
    local was = state().needle
    keys(back, forward)
    w.step(15, throttle, brake)
    local is = state().needle or -1
    keys()
    return is - was
  end
  local hold = after(false, false, 1, 0)
  local z, t = after(true, false, 1, 0), after(false, true, 1, 0)
  local shut, brake = after(false, false, 0, 0), after(false, false, 1, 1)
  ok(math.abs(hold) < 0.12, "held it holds: " .. hold)
  ok(z > 0.12 and z < 0.5, "Z: " .. z)
  ok(t < -0.1 and t > -0.5, "T: " .. t)
  ok(shut < -0.12, "let go: " .. shut)
  ok(brake < hold - 0.03, "the brake: " .. brake)
end)

test("held too long Z loops the bike out, and T sets the front down", function()
  local w = sim()
  up(w)
  keys(true)
  w.step(240, 1)
  ok(w.logged("ended: loop"), "looped")
  keys()
  fake.reset()
  w = sim()
  up(w)
  keys(false, true)
  w.step(180, 1)
  eq(state().wheelie, nil, "down")
  ok(w.st.driver, "still on")
  keys()
  fake.reset()
  w = sim({config = H.with({wheelie_difficulty = 1})})
  up(w)
  w.step(120, 1)
  keys(false, true)
  w.step(180, 1)
  eq(state().wheelie, nil, "down at the easiest too, where the wheelie holds itself")
  keys()
end)

test("brake and T: a stoppie, kept on the same two keys", function()
  local w = sim()
  w.rollTo(28)
  keys(false, true)
  local n = 0
  while not state().needle and n < 90 do w.step(1, 0, 1) n = n + 1 end
  eq(state().wheelie, "stoppie", "up")
  local t = ride(w, 5, 12, 0.12, true)
  ok(t > 0.8, "held for " .. t)
  ok(w.st.driver, "and ridden out")
end)

test("the start assists switched off still leave the keyboard its wheelie: it has no other way up", function()
  local w = sim({config = H.with({wheelie_assist = false, stoppie_assist = false})})
  up(w)
  eq(state().wheelie, "wheelie", "up")
end)

test("B hops: held for more, let go to jump, and only from the ground", function()
  local w = sim()
  w.rollTo(9)
  fake.key("B", true)
  w.step(30, 1)
  eq(state().hop, 1, "loaded")
  fake.key("B", false)
  w.step(3, 1)
  eq(w.st.hops, 2, "one hop, over two frames")
  fake.key("B", true)
  w.step(8, 1)
  fake.key("B", false)
  w.step(8, 1)
  eq(w.st.hops, 2, "none in the air")
end)

test("a controller lying connected doesn't stop the keys, and its stick takes the ride back", function()
  local w = sim({pad = true})
  ok(not state().keys, "the controller's to begin with")
  w.rollTo(9)
  w.step(1, 1, 0, 0, 0)
  keys(true)
  w.step(60, 1, 0, 0, 0)
  ok(state().keys, "a lean key: the keyboard's")
  eq(state().wheelie, "wheelie", "up")
  keys()
  w.step(1, 1, 0, 0, 0.8)
  ok(not state().keys, "the stick: the controller's again")
end)

test("the lean keys are the menu's rider's, not the bike's, while the menu is open", function()
  local w = sim()
  w.rollTo(9)
  fake.press("F12")
  w.step(3, 1)
  keys(true)
  fake.key("B", true)
  w.step(60, 1)
  eq(state().wheelie, nil, "no wheelie")
  eq(state().hop, nil, "no hop")
  w.go("Bikes >")
  ok(w.has("Z leans back, T forward, B hops"), "the menu says the keys")
  keys()
  fake.key("B", false)
end)

test("the keys are told once ever to a rider with no controller, never to one with", function()
  local text = "ViceUnleashed: Z leans back, T forward, B hops"
  local function told() local n = 0 for _, t in ipairs(fake.notes) do if t == text then n = n + 1 end end return n end
  local w = sim({store = "{}"})
  w.step(400)
  eq(told(), 1, "once")
  local kept = w.store()
  fake.reset()
  w = sim({store = kept})
  w.step(400)
  eq(told(), 0, "not again")
  fake.reset()
  sim({store = "{}", pad = true}).step(400)
  eq(told(), 0, "with a controller")
end)

test("several keys, other keys and names that are none", function()
  local w = sim({config = H.with({key_lean_back = '"NUMPAD5"', key_hop = '"M"'})})
  w.rollTo(9)
  fake.key("NUMPAD5", true)
  w.step(60, 1)
  fake.key("NUMPAD5", false)
  eq(state().wheelie, "wheelie", "NUMPAD5")
  fake.reset()
  w = sim({config = H.CONFIG:gsub('key_lean_back = "Z"', 'key_lean_back = "Z, NOSUCH NUMPAD5"')})
  ok(w.logged("can't use key NOSUCH"), "said")
  w.rollTo(9)
  fake.key("NUMPAD5", true)
  w.step(60, 1)
  fake.key("NUMPAD5", false)
  eq(state().wheelie, "wheelie", "the second of two")
end)

test("with the guide on, or without the lean keys, the keyboard has the game's own wheelie as before", function()
  local w = sim({config = H.GUIDE})
  w.rollTo(9)
  keys(true)
  w.step(60, 1)
  keys()
  ok(state().guide, "the guide")
  eq(w.st.turnPushes, 0, "nothing pushed")
  fake.reset()
  sim({config = H.with({key_lean_forward = '""'})})
  ok(state().guide and not state().keys, "one key is none")
end)
