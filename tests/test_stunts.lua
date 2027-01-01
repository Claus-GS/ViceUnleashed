local H = dofile("tests/support/airsim.lua")
local function notes() return table.concat(fake.notes, " | ") end
local function log() return table.concat(fake.logs, "\n") end
local function upright(a, what)
  ok(a.U.z > 0.9, (what or "") .. " upright, up is " .. string.format("%.2f", a.U.z))
  ok(a.turning() < 60, (what or "") .. " no longer spinning: " .. a.turning())
end
local function flip(a, secs)
  a.stick(0, -1) a.secs(secs or 3.5) a.let() a.secs(4)
end

test("a helicopter does a backflip and comes out upright", function()
  local a = H.start()
  flip(a)
  ok(notes():find("Backflip,", 1, true), "says so: " .. notes())
  upright(a) eq(a.bad, nil, "pushes")
  ok(200 - a.low < 50, "height lost: " .. 200 - a.low)
  ok(a.jolt() < 450, "no jolt: " .. a.jolt())
  ok(a.F.x > 0.6 and a.F.y > 0.6, "still on its heading")
end)

test("frontflip and rolls to both sides", function()
  for _, c in ipairs({{0, 1, "Frontflip"}, {1, 0, "Roll to the right"}, {-1, 0, "Roll to the left"}}) do
    fake.reset()
    local a = H.start()
    a.stick(c[1], c[2]) a.secs(3.2) a.let() a.secs(4)
    ok(notes():find(c[3], 1, true), c[3] .. ": " .. notes()) upright(a, c[3])
  end
end)

test("whatever strength, frame rate, missed frames, levelling and size", function()
  local n, worst = 0, 0
  for _, gain in ipairs({0.35, 1, 3}) do
    for _, fps in ipairs({30, 60, 144}) do
      for _, miss in ipairs({0, 0.35}) do
        for _, level in ipairs({0.5, 3, 8}) do
          fake.reset()
          local a = H.start({gain = gain, fps = fps, miss = miss, level = level, high = 600, jitter = 0.1})
          flip(a, 3.8)
          local what = string.format("gain %.2f, %d fps, %.0f%% missed, level %.1f", gain, fps, miss * 100, level)
          ok(notes():find("Backflip", 1, true), what .. ": " .. notes() .. "\n" .. log()) upright(a, what)
          ok(a.S.st == nil, what .. " over") eq(a.spins, 0, what .. ": pushes were enough")
          worst = math.max(worst, a.S.count) n = n + 1
        end
      end
    end
  end
  eq(n, 54, "runs") eq(worst, 1, "one stunt each")
end)

test("a rotor that drives it at the ground upside down is held off", function()
  local lost = {}
  for _, lift in ipairs({"real", "cut", "hold", "hard"}) do
    for _, on in ipairs({"true", "false"}) do
      fake.reset()
      local a = H.start({lift = lift, high = 400, config = "stunt_turn = {hold_height = " .. on .. "}"})
      flip(a)
      lost[lift .. on] = 400 - a.low
      upright(a, lift)
    end
  end
  print(string.format("  metres lost: nothing %.0f, 1 g %.0f / %.0f without, worst %.0f / %.0f without", lost.cuttrue,
    lost.holdtrue, lost.holdfalse, lost.hardtrue, lost.hardfalse))
  -- (a flip begun at the least height there is doesn't end in the ground, whatever the rotor does)
  for _, lift in ipairs({"real", "cut", "hold", "hard"}) do
    ok(lost[lift .. "true"] < 60, lift .. " " .. lost[lift .. "true"])
  end ok(lost.hardfalse > lost.hardtrue + 20, "and it matters")
end)

test("a plane loops and rolls faster, and is let go at once", function()
  local a = H.start({kind = "plane", high = 400})
  a.stick(0, -1) a.secs(8.2) a.let() a.secs(1)
  ok(notes():find("Loop", 1, true), notes() .. log())
  eq(a.S.st, nil, "over") local p = a.pushes a.secs(2) eq(a.pushes, p, "no pushes after")
  a.stick(-1, 0) a.secs(3) a.let() a.secs(1)
  ok(notes():find("Roll to the left", 1, true), notes())
  ok(a.jolt() < 500, "no jolt: " .. a.jolt())
  -- the stick still over when the button comes up: flown on by the player, at once
  a.secs(3) a.stick(1, 0) a.secs(2) a.stick(1, 0, "none") a.secs(0.05) eq(a.S.st, nil, "the player's")
end)

test("nothing without the button, with the button alone, or below the limit when there is one", function()
  local a = H.start({config = "stunt_limit = true"})
  fake.pad_state = {lx = 1, ly = -1, rx = 0, ry = 0, lt = 0, rt = 1} a.secs(2)
  a.stick(0.1, 0.1) a.secs(2)
  eq(a.pushes + a.spins + a.centre, 0, "no push")
  a.let() a.secs(0.1) a.car.pos.z = 20 a.low = 20
  a.stick(0, -1) a.secs(0.5)
  ok(notes():find("Too low", 1, true), notes())
  a.car.pos.z = 300 a.secs(0.5) eq(a.pushes, 0, "not by surprise on the way up")
  a.let() a.secs(0.1) a.stick(0, -1) a.secs(0.3) ok(a.pushes > 0, "pressed again")
end)

test("the drones, cars, a passenger, menus, the phone, another camera, a wreck", function()
  for _, name in ipairs({"dzy200", "dzy80", "dzy", "elegy"}) do
    fake.reset()
    local a = H.start({name = name, config = 'air = {extra_helicopters = {"dzy200"}}'})
    a.stick(0, -1) a.secs(1) eq(a.pushes + a.spins + a.centre, 0, name) eq(a.S.flying, false, name)
  end
  for _, c in ipairs({"seat", "menu", "phone", "cam", "dead"}) do
    fake.reset()
    local a = H.start()
    if c == "seat" then a.seat = false a.secs(0.6)
    elseif c == "menu" then fake.event("menu_opened", '{"by":"ViceMenu"}') a.step(2)
    elseif c == "phone" then fake.phone_open = true
    elseif c == "cam" then a.cam = false else a.dead = true end
    a.stick(0, -1) a.secs(1) eq(a.pushes + a.spins, 0, c)
    if c == "menu" then
      fake.event("menu_closed", '{"by":"ViceMenu"}') a.secs(0.5)
      eq(a.pushes, 0, "the press that shut the menu is no stunt")
      a.let() a.secs(0.1) a.stick(0, -1) a.secs(0.5) ok(a.pushes > 0, "the next is")
    end
  end
end)

test("a hit ends it, and it waits for the button", function()
  local a = H.start()
  a.stick(0, -1) a.secs(1) a.hit = true a.secs(0.05)
  eq(a.S.st, nil, "over") local p = a.pushes a.secs(1) eq(a.pushes, p, "no more")
end)

test("pushes the game ignores: the turning speed is set; ignored as well: it gives up", function()
  local a = H.start({noPush = true})
  flip(a, 4.5)
  ok(notes():find("Backflip", 1, true), notes() .. log()) upright(a) ok(a.spins > 0, "set")
  ok(log():find("pushes don't turn", 1, true), "logged")
  fake.reset()
  a = H.start({noPush = true, noSpin = true})
  a.stick(0, -1) a.secs(3.5) ok(a.S.dead, "given up") local n = a.spins a.secs(1) eq(a.spins, n, "for good")
  ok(notes():find("can't be turned", 1, true), notes())
end)

test("keyboard: X and the game's own flight controls", function()
  local a = H.start()
  fake.pad_state = nil
  fake.key("X", true) a.controls[0xE67E1E57] = 1 a.secs(3.5)
  fake.key("X", false) a.controls = {} a.secs(4)
  ok(notes():find("Backflip", 1, true), notes()) upright(a)
end)

test("a broken config, a dead native and an unload", function()
  local a = H.start({config = 'key_stunt = "NOKEY", stunt_turn = {helicopter_flip = "fast", plane_loop = 9999}'})
  eq(a.cfg.helicopter_flip, 100, "default") eq(a.cfg.plane_loop, 240, "limit")
  a.stick(0, -1) a.secs(1) fake.reload() eq(#fake.logs > 0, true, "unloads in the middle of a flip")
  fake.reset()
  a = H.start()
  fake.natives["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function() error("gone") end
  a.stick(0, -1) a.secs(2) eq(a.pushes, 0, "nothing without knowing where it points")
end)

test("let go at any moment, with the stick anywhere: it ends upright and is left alone", function()
  math.randomseed(5)
  for i = 1, 60 do
    fake.reset()
    local a = H.start({high = 900, miss = 0.1, gain = 0.6 + 1.6 * math.random(), level = 1 + 4 * math.random(),
      lift = ({"real", "cut", "hold", "hard"})[i % 4 + 1], seed = i})
    for _ = 1, math.random(1, 4) do
      a.stick(2 * math.random() - 1, 2 * math.random() - 1) a.secs(0.1 + 3 * math.random())
    end
    a.let() a.secs(6)
    upright(a, "run " .. i) eq(a.S.st, nil, "over") eq(a.bad, nil, "pushes")
    local n = a.pushes + a.centre a.secs(1) eq(a.pushes + a.centre, n, "left alone")
  end
end)

test("smooth: planes and helicopters of every strength gather speed gently and are never shaken", function()
  for _, kind in ipairs({"helicopter", "plane"}) do
    for _, gain in ipairs({0.6, 1, 2.5}) do
      for _, fps in ipairs({30, 60, 120}) do
        fake.reset()
        local a = H.start({kind = kind, gain = gain, fps = fps, jitter = 0.1, high = 900})
        local n = #a.trace
        a.stick(1, 0) a.secs(3.5) a.let() a.secs(3) a.stick(0, -1) a.secs(4) a.let() a.secs(3)
        local what = string.format("%s, gain %.1f, %d fps: %.0f", kind, gain, fps, a.jolt(n))
        ok(a.jolt(n) < 480, what)
      end
    end
  end
end)

test("with no limit it works at any height, but never on the ground", function()
  local a = H.start({high = 12})
  a.stick(1, 0) a.secs(0.3) ok(a.pushes > 0, "12 m up") ok(not notes():find("Too low", 1, true), notes())
  for _, kind in ipairs({"helicopter", "plane"}) do
    fake.reset()
    a = H.start({kind = kind, high = 1.5, still = true})
    a.still = true
    a.stick(1, 0) a.secs(1) eq(a.pushes + a.centre + a.spins, 0, "a " .. kind .. " that stands or rolls")
    a.car.pos.z = 40 a.still = false a.secs(0.2) ok(a.pushes > 0, "in the air, with X held all along")
  end
  -- a wheel off the ground over a bump
  fake.reset()
  a = H.start({kind = "plane", high = 2.5}) a.still = true
  a.stick(1, 0) a.secs(1) eq(a.pushes, 0, "a bump")
end)

test("a game that never says an aircraft is in the air: by its height", function()
  local a = H.start({high = 100, noAir = true})
  a.stick(1, 0) a.secs(0.3) ok(a.pushes > 0, "100 m up")
  fake.reset()
  a = H.start({high = 5, noAir = true}) a.still = true
  a.stick(1, 0) a.secs(1) eq(a.pushes, 0, "5 m may be a big one standing")
end)

test("off in the menu, the whole mod off, or beside a separate Vice Stunts: no pushes", function()
  for _, config in ipairs({"stunts = false", "mod_on = false"}) do
    fake.reset()
    local a = H.start({config = config})
    a.stick(0, -1) a.secs(1) eq(a.pushes, 0, config)
  end
  fake.reset()
  fake.imports["vice-stunts"] = {}
  local a = H.start()
  a.secs(3) a.stick(0, -1) a.secs(1) eq(a.pushes, 0, "beside the other one")
  ok(notes():find("take the separate one out", 1, true), notes())
end)

test("the menu: a switch, the limit, and its height only once that is on; X and never Cross", function()
  local a = H.start({high = 800})
  ok(notes():find("Stunts: hold X and move the left stick to flip or roll", 1, true), notes())
  local w = {step = function(n) a.step(n) end}
  dofile("tests/support/menu.lua")(w)
  fake.press("F12") a.secs(0.2)
  a.stick(0, -1) a.secs(0.5) eq(a.pushes, 0, "no stunt in the menu") a.let() a.secs(0.2)
  w.go("Aircraft >")
  local function press(name)  -- (down to the row, as on a pad)
    for _ = 1, 20 do
      if (w.hot() or ""):find("^" .. name) then break end
      w.key("DOWN")
    end
    w.key("RETURN") a.secs(0.1)
  end
  ok(w.label("Lowest start: Any height") and not w.label("Starting height limit"), "one row for both")
  for _ = 1, 9 do if (w.hot() or ""):find("^Lowest start") then break end w.key("DOWN") end
  w.key("RIGHT", 2)
  ok(w.label("Lowest start: 20 m"), table.concat(w.rows(), "|"))
  ok(fake.files["store.json"]:find('"stunt_limit":true', 1, true) and fake.files["store.json"]:find('"stunt_height":20', 1, true), fake.files["store.json"])
  w.key("LEFT", 2)
  ok(w.label("Lowest start: Any height") and fake.files["store.json"]:find('"stunt_limit":false', 1, true), fake.files["store.json"])
  ok(not w.label("G-force"), "its rumble is the Rumble slider's")
  press("Stunts")
  ok(not w.label("Lowest start") and w.label("Stunts"), "off: nothing under it")
  local foot = w.foot()
  ok(foot:find("Hold X", 1, true) and not foot:find("Cross", 1, true), foot)
  local kept = fake.files["store.json"]
  ok(kept:find('"stunt_limit":false', 1, true) and kept:find('"stunts":false', 1, true), kept)
end)

test("the air camera is told of a stunt, from its first move to its last", function()
  local a = H.start()
  local from = #fake.emitted + 1
  local function said()
    local v
    for i = from, #fake.emitted do
      local e = fake.emitted[i]
      if e.name == "viceunleashed:air_state" then v = fake.mod_vh.json.decode(e.json).stunt end
    end
    return v
  end
  a.secs(0.5) eq(said(), 0, "flying along")
  a.stick(0, -1) a.secs(0.2) eq(said(), 1, "at once")
  a.secs(2) eq(said(), 1, "all the way")
  a.let() a.secs(5) eq(a.S.st, nil, "over") eq(said(), 0, "and told so")
end)

-- A stunt flown with so much momentum: metres lost, speed at its end, how long it took
local function flown(momentum, speed, x, y, more)
  fake.reset()
  local o = {high = 400, speed = speed, config = "stunt_momentum = " .. momentum}
  for k, v in pairs(more or {}) do o[k] = v end
  local a, t = H.start(o), 3.5
  a.stick(x, y) a.secs(3.5) a.let()
  while a.S.st and t < 12 do a.step(1) t = t + 1 / 60 end
  local v = math.sqrt(a.v.x ^ 2 + a.v.y ^ 2)
  a.secs(3) upright(a, "momentum " .. momentum)
  return o.high - a.low, v, t, a
end

test("momentum: a helicopter's stunts cost speed and height, less height at speed, and turn as quickly as before", function()
  for _, c in ipairs({{0, -1, "flip"}, {1, 0, "roll"}}) do
    local sunk = {}
    for _, speed in ipairs({0.5, 12, 25, 40}) do
      local free, v0, t0, a0 = flown(0, speed, c[1], c[2])
      local half, v1 = flown(50, speed, c[1], c[2])
      local all, v2, t2 = flown(100, speed, c[1], c[2])
      local what = string.format("%s at %.0f m/s: %.0f, %.0f, %.0f m; %.0f, %.0f, %.0f m/s; %.1f and %.1f s", c[3], speed,
        free, half, all, v0, v1, v2, t0, t2)
      ok(free < half and half < all and v0 > v1 and v1 > v2, what) ok(math.abs(t2 - t0) < 0.3, what)
      eq(a0.down + a0.braked, 0, "0: nothing of it")
      sunk[#sunk + 1] = all - free
    end
    ok(sunk[4] < 0.5 * sunk[1], "from a hover it sinks far more: " .. table.concat(sunk, ", "))
  end
end)

test("momentum: near the ground it takes no height, and nothing ever in a plane", function()
  local a = H.start({high = 400, config = "stunt_momentum = 100"})
  fake.natives["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function() return 18 end
  flip(a) ok(notes():find("Backflip", 1, true), notes()) eq(a.down, 0, "18 m up")
  fake.reset()
  a = H.start({kind = "plane", high = 500, config = "stunt_momentum = 100"})
  a.stick(0, -1) a.secs(6) a.let() a.secs(2) eq(a.centre, 0, "a plane")
end)

test("G-force: rumble in hard pulls, and for a moment after the stunt", function()
  local function fly(strength, kind)
    fake.reset()
    local a = H.start({high = 400, kind = kind, config = "stunt_gforce = " .. strength})
    local r = {n = 0, most = 0, late = 0, a = a}
    fake.natives["PAD::SET_CONTROL_SHAKE"] = function(_, ms, n)
      ok(ms <= 150 and n >= 1 and n <= 180 and math.type(n) == "integer", "rumble " .. ms .. " " .. n)
      r.n, r.most, r.late = r.n + 1, math.max(r.most, n), a.S.st and r.late or r.late + 1
    end
    a.secs(1) eq(r.n, 0, "none in level flight")
    flip(a) local n = r.n a.secs(3) eq(r.n, n, "over, and quiet")
    return r
  end
  local all, some, none = fly(100), fly(30), fly(0)
  ok(all.n > 20, all.n) ok(some.n > 0 and some.most < all.most, some.n .. " " .. some.most .. " " .. all.most)
  eq(none.n, 0, "off")
  eq(fly(100, "plane").n, 0, "a plane")
  -- claus, Jan 1: "just make the rumble slider act as the rumble for all the mods"
  local top, low = fly("70, buzz_strength = 3.0"), fly("70, buzz_strength = 1.0")
  ok(low.n > 0 and low.most < top.most, "the Rumble slider: " .. low.most .. " " .. top.most)
  eq(fly("100, limiter_buzz = false").n, 0, "the Rumble slider at Off")
end)

-- claus, Jan 1: the Score switch turns the score in the air off as well
test("the Score switch off: a stunt ends without its line, and is still logged", function()
  local a = H.start({config = "drift_score = false, wheelie_length = false"})
  flip(a)
  ok(not notes():find("Backflip", 1, true), notes()) upright(a)
  ok(log():find("stunt 1 in a supervolito, done", 1, true), log())
end)
