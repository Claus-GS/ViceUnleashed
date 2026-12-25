-- What rides in the game showed up: the wheelie must not pop the bike off the ground, float it or flip it; and in
-- the air the bike is the game's.
local H = dofile("tests/support/bikesim.lua")
H.onR3()
local function state() return fake.mod_vh.exports.state().bike end

local function balance(w, frames)
  for _ = 1, frames do
    local s = state()
    local b = s.needle and s.needle - (s.spot or 0)  -- the needle from the green spot
    if b and s.wheelie == "stoppie" then
      -- a stoppie is carried on the brake
      w.step(1, 0, math.max(0, math.min(1, 0.3 - b)), 0, math.max(-1, math.min(1, 3 * b)))
    elseif b then
      -- the throttle carries it (state().hold holds the balance point), the brake saves it, the stick trims
      w.step(1, math.max(0, math.min(1, (s.hold or 0.6) - b)), b > 0.5 and 1 or 0, 0, math.max(-1, math.min(1, -3 * b)))
    else
      w.step(1, 0.6, 0, 0, 0)
    end
    if not s.wheelie and not w.st.driver then return end
  end
end

for _, kind in ipairs({"motorbike", "quad", "bicycle"}) do
  test("the pull that starts a wheelie doesn't end it: stick back and full throttle, " .. kind, function()
    local w = H.sim({kind = kind})
    w.step(30)
    w.rollTo(8)
    local most, top = 0, 0
    for _ = 1, 75 do
      w.st.mostPush = 0
      w.step(1, 1, 0, 0, 1)
      most, top = math.max(most, w.st.mostPush), math.max(top, w.pitch())
    end
    local s = state()
    eq(s.wheelie, "wheelie", "still in the wheelie after a second and a quarter")
    ok(s.needle and s.needle < 0.9, "the needle isn't off the end yet: " .. tostring(s.needle))
    eq(w.st.airFrames, 0, "never off the ground")
    ok(most < 0.3, "gentle pushes: " .. most)
    ok(top < 60, "the front never goes past " .. top)
    ok(w.st.driver, "still on")
  end)
end

test("a bump the game reads as air mid-wheelie, stick back, is no backflip", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(8)
  for _ = 1, 50 do w.step(1, 1, 0, 0, 1) end
  balance(w, 60)
  local before = w.pitch()
  w.st.blip = 5
  local most = 0
  for _ = 1, 20 do
    w.st.mostPush = 0
    w.step(1, 0.6, 0, 0, 1)
    most = math.max(most, w.st.mostPush)
  end
  ok(w.st.driver, "still on")
  ok(math.abs(w.pitch() - before) < 15, "the bike held its angle: " .. before .. " to " .. w.pitch())
  ok(most < 0.3, "no hard push: " .. most)
  eq(state().wheelie, "wheelie", "and the wheelie goes on")
end)

test("a hop is one push straight up: nothing turns the bike, whatever the stick does", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(10)
  fake.pad_state = fake.pad_state or {}
  fake.pad_state.rs = true
  w.step(30, 0.5, 0, 0, 1)
  fake.pad_state.rs = false
  local top = 0
  for _ = 1, 150 do
    w.step(1, 0.5, 0, 0, 1)
    top = math.max(top, math.abs(w.pitch()))
    if not w.st.air and w.st.airFrames > 0 then break end
  end
  ok(w.st.airFrames > 5, "it hopped")
  ok(w.st.driver, "landed on the wheels")
  ok(top < 1, "level all the way: " .. top)
  eq(w.st.airPushes, 0, "not one turning push in the air")
end)

test("in the air the bike is the game's: off a ramp nothing is pushed, with the stick held any way", function()
  for _, stick in ipairs({{0, 1}, {0, -1}, {1, 0}, {-1, 0}, {0.7, 0.7}}) do
    fake.reset()
    local w = H.sim()
    w.step(30)
    w.rollTo(14)
    local before = w.st.turnPushes
    w.launch(9)
    local frames = 0
    while w.st.air and frames < 300 do
      fake.pad_state.rb = frames % 40 < 20  -- (what was the roll button, too)
      w.step(1, 0.5, 0, stick[1], stick[2])
      frames = frames + 1
    end
    ok(frames > 60, "a real jump: " .. frames .. " frames")
    eq(w.st.turnPushes, before, "nothing pushed in the air, stick " .. stick[1] .. " / " .. stick[2])
    eq(w.st.hops, 0, "and no hop")
    ok(w.st.driver, "landed as the game lands it")
    eq(state().wheelie, nil, "no wheelie out of it")
  end
end)

test("with manual gears off for bikes the mod, riding, leaves the engine, the rider's seat and the game's speed alone", function()
  local w = H.sim({config = H.with({manual_bikes = false})})
  w.step(30)
  w.rollTo(25)
  for _ = 1, 50 do w.step(1, 1, 0, 0, 1) end
  balance(w, 200)
  w.launch(8)
  w.step(90, 0.5)
  w.press("rs", 20, 0.5)
  w.step(120, 1)
  ok(next(w.st.others) == nil, "no native of the seat, the power or the game's speed is called")
  eq(w.st.engineCalls, 0, "nor the engine's: that is only for the kickstart, as the rider gets on")
  for _, e in ipairs(fake.emitted) do
    ok(e.name:find("^viceunleashed:"), "only the mod's own events go out: " .. e.name)
ok(not e.name:find("state") or (e.json:find('"cap":0.0', 1, true) and e.json:find('"gear":0', 1, true)), "no cap and no gear is asked for")
  end
end)

test("the ride recorder, switched on, writes what the bike did to bikelog-<model>.csv", function()
  local w = H.sim({config = H.with({balance_assist = 0, record = true})})
  w.step(30)
  w.rollTo(8)
  for _ = 1, 50 do w.step(1, 1, 0, 0, 1) end
  balance(w, 120)
  local guard = 0
  while state().wheelie and guard < 400 do w.step(1, 0.2, 0, 0, -1) guard = guard + 1 end
  w.step(400, 0.3)
  local text = fake.files["bikelog-akuma.csv"]
  ok(text, "the file is there")
  ok(text:find("^t_ms,dt_ms,mode,"), "with its header")
  local _, rows = text:gsub("\n", "\n")
  ok(rows > 100, "and the wheelie's frames: " .. rows)
  -- every row has as many fields as the header
  local head
  for line in text:gmatch("[^\n]+") do
    local _, commas = line:gsub(",", ",")
    head = head or commas
    eq(commas, head, "fields in a row")
  end
  ok(text:find(",wheelie,", 1, true) and text:find(",ride,", 1, true), "the wheelie and the ride before it")
  ok(w.logged("ViceUnleashed: wheelie "), "and a line in the log for the wheelie")
end)

test("the recorder stays light: the file is saved at most once a minute and keeps about a thousand rows", function()
  local w = H.sim({config = H.with({balance_assist = 100, record = true})})
  local vh, saves, biggest = fake.mod_vh, {}, 0
  local write = vh.write_file
  vh.write_file = function(name, text)
    if name:find("^bikelog") then
      saves[#saves + 1] = fake.now
      local _, rows = text:gsub("\n", "\n")
      biggest = math.max(biggest, rows)
    end
    return write(name, text)
  end
  w.step(30)
  w.rollTo(8)
  for _ = 1, 12 do                       -- a dozen wheelies, each put down again: two minutes of riding
    for _ = 1, 40 do w.step(1, 1, 0, 0, 1) end
    w.step(360, 0.6, 0, 0, 1)
    local guard = 0
    while state().wheelie and guard < 300 do w.step(1, 0, 0, 0, -1) guard = guard + 1 end
    w.step(200, 0.3)
  end
  ok(#saves >= 2, "it does save: " .. #saves)
  for i = 2, #saves do
    ok(saves[i] - saves[i - 1] >= 60000, "saves " .. (saves[i] - saves[i - 1]) .. " ms apart")
  end
  ok(biggest > 300 and biggest <= 1202, "rows in the file: " .. biggest)
end)

test("as the mod comes nothing is recorded: no file", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(8)
  for _ = 1, 50 do w.step(1, 1, 0, 0, 1) end
  balance(w, 120)
  w.step(600, 0.3)
  eq(fake.files["bikelog-akuma.csv"], nil)
  for name in pairs(fake.files) do
    ok(name == "config.lua" or name == "store.json", "only the mod's own two files: " .. name)
  end
end)

test("nothing is learnt about which way a push turns the bike: the pitch push never turns round", function()
  -- (an early version took the game's own lean for its push's doing, turned the push round and threw the quad over)
  local w = H.sim({kind = "quad", config = H.with({balance_assist = 100}),
    store = '{"tune":{"blazer4":{"sp":-1,"sy":-1,"sr":-1,"p":0.85,"y":0.79,"r":7.09}}}'})
  w.step(30)
  w.rollTo(8)
  local top = 0
  for _ = 1, 240 do
    w.step(1, 1, 0, 0, 1)
    top = math.max(top, w.pitch())
  end
  local s = state()
  eq(s.wheelie, "wheelie", "the wheelie holds")
  ok(top < 55, "and the front never shoots up: " .. top)
  ok(not w.st.badPush, "every push is a pitch push, taken as the mod means it")
end)

test("the hop is on R3, leaves Cross to the game, and can be turned off", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(10)
  w.press("a", 20, 0.5)
  w.step(30, 0.5)
  eq(w.st.airFrames, 0, "Cross doesn't hop")
  w.press("rs", 20, 0.5)
  w.step(30, 0.5)
  ok(w.st.airFrames > 5, "R3 does")
  fake.reset()
  local off = H.sim({config = H.with({hop = false})})
  off.step(30)
  off.rollTo(10)
  off.press("rs", 20, 0.5)
  off.step(30, 0.5)
  eq(off.st.airFrames, 0, "hop = false: no hop")
end)

-- In the game a push's place is given along the world's axes: given in the bike's own, the pitch push pitched a
-- bike that faced north, rolled one that faced east and pitched one that faced south the other way.
for _, heading in ipairs({0, 90, 180, 270, 37}) do
  test("the wheelie holds whichever way the bike faces: " .. heading .. " degrees", function()
    local w = H.sim({kind = "quad", heading = heading, config = H.with({balance_assist = 100})})
    w.step(30)
    w.rollTo(8)
    local top, lean = 0, 0
    for _ = 1, 240 do
      w.step(1, 1, 0, 0, 1)
      top, lean = math.max(top, w.pitch()), math.max(lean, math.abs(w.st.w.r), math.abs(w.st.w.y))
    end
    eq(state().wheelie, "wheelie", "the wheelie holds")
    ok(top > 15 and top < 50, "the front is up, and stays down: " .. top)
    ok(lean < 0.3, "no roll or yaw from the pitch push: " .. lean)
  end)
end

test("pushes that roll the bike instead of holding it are rested, not turned round", function()
  -- a game that takes the pushes some other way again (here: their place in the bike's own axes, facing east)
  local w = H.sim({kind = "quad", heading = 90, bodyOffsets = true, gameLift = 6})
  w.step(30)
  w.rollTo(8)
  local most = 0
  for _ = 1, 240 do
    w.step(1, 1, 0, 0, 1)
    most = math.max(most, math.abs(w.st.w.r))
  end
  ok(w.logged("the pushes aren't holding the bike"), "the log says so")
  ok(most < 6, "and the roll they gave stays small: " .. most)
end)
