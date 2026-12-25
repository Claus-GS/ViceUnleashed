-- Walking the bike back before its kick: the brake at a standstill gives the game its engine for as long as it is
-- held, for its own reverse (the rider's feet), and the engine is off again after it.
local H = dofile("tests/support/bikesim.lua")

local function state() return fake.mod_vh.exports.state().bike end

-- a bike the rider walks up to and gets on, its engine waiting for a kick
local function getOn(opts, noPad)
  local w = H.sim(opts)
  w.st.noPad, w.st.reverse = noPad, true
  fake.enter(nil)
  w.step(3)
  if not noPad then w.press("y", 3) end
  fake.enter(w.bike)
  w.step(3)
  ok(state().kick and not w.st.engine, "the engine waits for its kick")
  return w
end

local function kickOver(w)
  for _ = 1, 3 do
    fake.pad_state.ly = 1
    w.step(4, 0.6)
    fake.pad_state.ly = -1
    w.step(4, 0.6)
  end
  fake.pad_state.ly = 0
end

test("the brake walks a bike back by the game's own reverse, and the engine is off again after it", function()
  for _, noPad in ipairs({false, true}) do
    local w = getOn(nil, noPad)
    w.step(90, 0, 1)
    ok(w.st.s < -1.5, "it goes back: " .. w.st.s)
    eq(w.st.hops, 0, "nothing of the mod's pushes it")
    ok(state().kick and state().kick.done == 0, "no kick is spent")
    w.step(1)
    ok(not w.st.engine and not w.st.engineAuto, "let go, the engine is off, and held off")
    ok(w.logged("walked back "), "the log says how it went")
    w.step(60)
    ok(not w.st.engine, "and stays off")
    fake.reset()
  end
end)

test("the throttle never gets an engine out of it", function()
  local w = getOn()
  w.step(60, 0, 1)
  w.step(1, 1, 1)
  ok(not w.st.engine, "throttle and brake: off")
  w.step(60, 0, 1)
  w.step(120, 1)
  ok(not w.st.engine and w.st.s < 0.5, "the brake let go for the throttle: off")
  ok(state().kick, "and the kickstart isn't given up on")
  ok(not w.logged("didn't stay off"), "no mark against the game")
end)

test("after walking back the bike is kicked over as ever, and the engine is the game's", function()
  local w = getOn()
  w.step(60, 0, 1)
  w.step(200)
  kickOver(w)
  ok(w.st.engine, "started")
  w.step(200)
  eq(state().kick, nil)
  local calls = w.st.engineCalls
  w.step(60, 0, 1)
  eq(w.st.engineCalls, calls, "the brake of a running bike is nothing to the mod")
end)

test("rolling forward the brake is a brake, and in the air nothing", function()
  local w = getOn()
  w.st.s = 2.5
  w.step(5, 0, 0.3)
  ok(w.st.s > 0.6 and not w.st.engine, "still rolling, the engine off")
  fake.reset()
  w = getOn()
  w.launch(3)
  w.step(10, 0, 1)
  ok(w.st.air and not w.st.engine, "in the air: off")
end)

test("getting off in the middle of it leaves the engine off", function()
  local w = getOn()
  w.step(30, 0, 1)
  ok(w.st.engine, "walking")
  fake.enter(nil)
  w.step(3)
  ok(not w.st.engine)
end)
