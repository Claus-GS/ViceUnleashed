-- The mod on a stand-in boat with an engine, water that drags, ground that drags more, and pushes that act as the game's
-- do: scaled by mass, a push in the boat's own axes or the world's, made at a point along the world's axes.
dofile("tests/support/notes.lua")

local function sim(o)
  o = o or {}
  local b = {x = 0, y = 0, z = 0, vx = 0, vy = 0, h = o.heading or 0, w = 0, surface = "water", up = 1, sideLoss = 0.8}
  local boat = fake.vehicle(o.model or "airgator", {x = 0, y = 0, z = 0}, b.h)
  local K = o.inertia or 2.5
  local N = fake.natives
  fake.models[boat.model] = {name = boat.model, kind = "vehicle"}
  local function axes() return -math.sin(b.h), math.cos(b.h) end   -- the nose
  N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function() return fake.player end
  N["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function(_, p)
    local fx, fy = axes()
    local lean = math.sqrt(1 - b.up * b.up)
    return {x = b.x + fx * p.y + fy * (p.x + p.z * lean), y = b.y + fy * p.y - fx * (p.x + p.z * lean), z = b.z + p.z * b.up}
  end
  N["ENTITY::GET_ENTITY_COORDS"] = function() return {x = b.x, y = b.y, z = b.z} end
  N["ENTITY::GET_ENTITY_SUBMERGED_LEVEL"] = function() return b.surface == "water" and 0.2 or 0.0 end
  N["ENTITY::IS_ENTITY_IN_WATER"] = function() return b.surface == "water" end
  N["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function() return b.surface == "land" and 0.1 or 6.0 end
  N["MISC::GET_FRAME_TIME"] = function() return fake.frame_ms / 1000 end
  local pushes = 0
  local function hit(d, own, at)
    pushes = pushes + 1
    local fx, fy = axes()
    local px, py = d.x, d.y
    if own then px, py = fy * d.x + fx * d.y, -fx * d.x + fy * d.y end
    b.vx, b.vy = b.vx + px, b.vy + py
    if at then b.w = b.w + (at.x * py - at.y * px) / K end
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] = function(_, _, d, _, own) hit(d, own) end
  N["ENTITY::APPLY_FORCE_TO_ENTITY"] = function(_, _, d, at, _, own) hit(d, own, at) end
  local pad = {lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0, buttons = 0}
  for _, k in ipairs({"a", "b", "x", "y", "lb", "rb", "up", "down", "left", "right", "start", "back", "ls", "rs"}) do pad[k] = false end
  fake.pad_state = pad
  local w = {b = b, pad = pad, boat = boat, pushes = function() return pushes end}
  function w.speed() return math.sqrt(b.vx ^ 2 + b.vy ^ 2) * 3.6 end
  function w.step(n, each)
    for _ = 1, n do
      local dt = fake.frame_ms / 1000 * (w.moves or 1)  -- (w.moves: how much of the frame's time the boat moves on for)
      local fx, fy = axes()
      local va, vs = b.vx * fx + b.vy * fy, b.vx * fy - b.vy * fx
      if b.surface == "air" then b.vz = (b.vz or 0) - 9.8 * dt b.z = b.z + b.vz * dt
      else
        -- its own engine takes it to about 80 km/h on water and hardly anywhere on land
        local land = b.surface == "land"
        local a = 2.5 * pad.rt - 2.5 * va * math.abs(va) / 22 ^ 2 - (land and 5 * math.max(-1, math.min(1, va)) or 0)
        local s = -vs * (land and 1.5 or b.sideLoss)
        b.vx, b.vy = b.vx + (fx * a + fy * s) * dt, b.vy + (fy * a - fx * s) * dt
        b.w = b.w + (-pad.lx * 0.5 - b.w * 1.5) * dt
        b.vz = 0
      end
      b.x, b.y, b.h = b.x + b.vx * dt, b.y + b.vy * dt, b.h + b.w * dt
      if w.clock then fake.game_time = fake.game_time + fake.frame_ms end  -- (the game's own clock runs)
      fake.frame()
      if each then each() end
    end
  end
  function w.state() return fake.mod_vh.exports.boats() end
  fake.enter(boat)
  if o.config then fake.files["config.lua"] = "return {" .. o.config .. "}" end
  if o.before then o.before() end
  fake.load("mod")
  w.step(20)
  if boat.model == "airgator" and not o.rests then ok(w.state().driving, "the mod is at work") end
  return w
end
local function secs(s) return math.floor(s * 1000 / fake.frame_ms) end
local function logged(p) for _, l in ipairs(fake.logs) do if tostring(l):find(p) then return l end end end

test("speed: quicker away and faster than the boat's own", function()
  local w = sim({config = "airboat = false", rests = true})
  local n0 = w.pushes()
  w.pad.rt = 1
  w.step(secs(3)) local slow3 = w.speed()
  w.step(secs(40)) local slowTop = w.speed()
  eq(w.pushes(), n0, "switched off it pushes nothing")
  ok(slowTop < 82, "its own top " .. slowTop)
  fake.reset()
  w = sim()
  w.pad.rt = 1
  w.step(secs(3)) local fast3 = w.speed()
  w.step(secs(40)) local top = w.speed()
  ok(fast3 > 1.8 * slow3, fast3 .. " after 3 s, was " .. slow3)
  ok(top > 120 and top < 135, "top " .. top)
end)

test("land: keeps going at its share of the top speed", function()
  local w = sim()
  w.b.surface = "land"
  w.pad.rt = 1
  w.step(secs(30))
  eq(w.state().surface, "land")
  ok(w.speed() > 95 and w.speed() < 115, "on land " .. w.speed())
end)

test("throttle up or brake down: no push", function()
  local w = sim()
  w.pad.rt = 1 w.step(secs(8))
  w.pad.rt = 0 w.step(secs(1.5))
  local n = w.pushes() w.step(60)
  eq(w.pushes(), n)
end)

test("steering: turns the way of the stick at any heading, frame rate and weight, and slides less", function()
  for _, ms in ipairs({7, 16, 33}) do
    for _, k in ipairs({1.2, 2.5, 6}) do
      for i = 0, 3 do
        for _, dir in ipairs({1, -1}) do
          fake.reset()
          fake.frame_ms = ms
          local w = sim({heading = i * math.pi / 2 + 0.3, inertia = k})
          w.pad.rt = 1 w.step(secs(5))
          w.pad.lx = dir w.step(secs(1.5))
          local rate = -w.b.w * dir * 57.3
          local what = string.format("%d ms, inertia %.1f, heading %d, %d", ms, k, i, dir)
          ok(rate > 15 and rate < 45, what .. ": " .. rate)
          local fx, fy = -math.sin(w.b.h), math.cos(w.b.h)
          local side = math.abs(w.b.vx * fy - w.b.vy * fx)
          ok(side < 0.35 * w.speed() / 3.6, what .. ": slides " .. side)
          w.pad.lx = 0 w.step(secs(1.5))
          ok(math.abs(w.b.w) < 0.05, what .. ": goes straight again")
        end
      end
    end
  end
end)

local function spin(w, dir, each)
  w.pad.rt = 1 w.step(secs(8))
  local h0, v0 = w.b.h, w.speed()
  w.pad.lx, w.pad.a = dir, true
  w.step(1, each)
  return h0, v0
end

test("a spin: once round, slower after it, ends going ahead; holding the button gives no second", function()
  for _, ms in ipairs({7, 16, 33}) do
    for _, loss in ipairs({0.8, 3, 5}) do
      for _, dir in ipairs({1, -1}) do
        fake.reset()
        fake.frame_ms = ms
        local w = sim({heading = 1})
        w.b.sideLoss = loss
        local _, v0 = spin(w, dir)
        local what = string.format("%d ms, side %.1f, %d", ms, loss, dir)
        ok(w.state().spin, what .. ": it begins")
        local t = 0
        while w.state().spin and t < 900 do w.step(1) t = t + 1 end
        local s = t * ms / 1000
        ok(s > 3.5 and s < 5, what .. ": lasts " .. s)
        ok(logged("done: 35%d degrees"), what .. ": " .. tostring(fake.logs[#fake.logs]))
        ok(w.speed() < 0.65 * v0 and w.speed() > 0.25 * v0, what .. ": " .. v0 .. " to " .. w.speed())
        w.step(secs(3))
        ok(not w.state().spin, what .. ": the button still down is no second one")
      end
    end
  end
end)

test("no spin on land, too slow, without the stick, with the setting off or a menu open", function()
  local w = sim() w.b.surface = "land" spin(w, 1) w.step(5) ok(not w.state().spin, "land")
  fake.reset() w = sim() w.pad.a, w.pad.lx = true, 1 w.step(5) ok(not w.state().spin, "slow")
  fake.reset() w = sim() spin(w, 0.3) w.step(5) ok(not w.state().spin, "stick")
  fake.reset() w = sim({config = "airboat_spins = false"}) spin(w, 1) w.step(5) ok(not w.state().spin, "off")
  fake.reset() w = sim() fake.event("menu_opened", "{}") spin(w, 1) w.step(5) ok(not w.state().spin, "menu")
end)

test("a spin let go early ends, and one that reaches the shore ends", function()
  local w = sim() spin(w, 1) w.step(10) ok(w.state().spin)
  w.pad.a = false w.step(2) ok(not w.state().spin, "let go")
  w.pad.lx = 0 w.step(secs(2)) ok(math.abs(w.b.w) < 0.1, "calm after it")
  fake.reset() w = sim() spin(w, 1) w.step(secs(1)) w.b.surface = "land" w.step(20) ok(not w.state().spin, "shore")
end)

test("nothing in the air, nothing leaning over, nothing on another boat", function()
  local w = sim() w.pad.rt = 1 w.step(secs(4))
  w.b.surface = "air" w.step(30)
  local n = w.pushes() w.pad.lx = 1 w.step(30) eq(w.pushes(), n, "air")
  fake.reset() w = sim() w.b.up = 0.4 w.pad.rt, w.pad.lx = 1, 1 w.step(5) n = w.pushes() w.step(100) eq(w.pushes(), n, "leaning")
  fake.reset() w = sim({model = "squalo"}) w.pad.rt = 1 w.step(200) eq(w.pushes(), 0, "another boat")
end)

local function text() return table.concat(fake.logs, "\n") end
local function said() return table.concat(fake.notes, "|") end

test("a drive is summed up in the log, and nothing fails", function()
  local w = sim() w.pad.rt = 1 w.step(secs(5)) fake.enter(nil) w.step(30)
  ok(logged("fastest on water"), "summary")
  ok(not text():find("mistake") and not text():find("failed") and not text():find("is off"), text())
end)

test("how a 360 is done is said at the start of the first three drives, with the button's name", function()
  local w = sim()
  ok(said():find("hold Space for a 360", 1, true), "on the keyboard: " .. said())
  fake.enter(nil) w.step(30) fake.notes = {} fake.enter(w.boat) w.step(30)
  eq(said():find("360"), nil, "once in a session")
  local kept = fake.mod_vh.store.get("airboat_told")
  eq(kept, 1)
  local function after(n) return function() fake.files["store.json"] = '{"airboat_told":' .. n .. "}" end end
  fake.reset() sim({before = after(3)}) eq(said():find("360"), nil, "enough")
  fake.reset() w = sim({before = after(3)})
  w.pad.rt = 1 w.step(20) fake.press("F12") w.step(3)
  local M = {step = function(k) w.step(k) end}
  dofile("tests/support/menu.lua")(M)
  eq(M.hot(), "Boats: Airboats", "the first page opens on Boats")
  ok(M.go("Boats >", "Airboats >"), "in")
  local foot = nil
  for _ = 1, 3 do if M.hot():find("^360 spins") then foot = M.foot() end M.key("DOWN") end
  ok(foot and foot:find("hold X", 1, true), "X on the pad: " .. tostring(foot))
end)

-- ---- with the rest of the mod ----

test("the separate Vice Airboat beside it: one of them pushes, and it says which to take out", function()
  local w = sim({rests = true, before = function() fake.imports["vice-airboat"] = {} end})
  w.pad.rt = 1 w.step(secs(3))
  eq(w.pushes(), 0, "no push of ours")
  ok(said():find("take the separate one out", 1, true), said())
  fake.imports["vice-airboat"] = nil
  w.step(secs(5))
  ok(w.pushes() > 0, "taken out while the game runs: at work again")
end)

test("in a rally stage it is the game's own boat, and at work again after it", function()
  local w = sim()
  w.pad.rt = 1 w.step(secs(2))
  local core  -- (core.lua's table, as main.lua has it: what the rally side tells the others is in there)
  for i = 1, 20 do
    local name, v = debug.getupvalue(fake.mod_vh.exports.state, i)
    if name == "C" then core = v end
  end
  -- (the rally side says it anew on every frame, before the airboat has its turn)
  setmetatable(core, {__index = function(_, k) if k == "staging" then return true end end,
    __newindex = function(t, k, v) if k ~= "staging" then rawset(t, k, v) end end})
  core.staging = nil
  rawset(core, "staging", nil)
  w.step(2)
  local n = w.pushes() w.step(60) eq(w.pushes(), n, "no push in a stage")
  setmetatable(core, nil)
  w.step(60) ok(w.pushes() > n, "after it")
end)

test("the mod switched off: the game's own boat", function()
  local w = sim({config = "mod_on = false", rests = true}) w.pad.rt = 1 w.step(secs(3)) eq(w.pushes(), 0)
end)

test("X, L1, Circle, Square and R3 in the boat are the boat's alone: no stunt, clutch, gear, key or camera", function()
  local w = sim()
  w.pad.rt = 1 w.step(secs(8))
  local stunts = fake.mod_vh.exports.stunts()
  local cams = #(fake.cams or {})
  for _, b in ipairs({"a", "lb", "b", "x", "rs"}) do
    w.pad[b] = true w.step(10) w.pad[b] = false w.step(10)
    eq(stunts.st, nil, b .. ": no stunt") eq(stunts.flying, false, b .. ": no aircraft")
  end
  w.pad.rb = true w.step(3) w.pad.rs = true w.step(10) w.pad.rs, w.pad.rb = false, false w.step(10)
  eq(#(fake.cams or {}), cams, "no camera")
  for _, c in ipairs(fake.calls or {}) do
    ok(not tostring(c.name or c[1]):find("SET_VEHICLE_ENGINE_ON", 1, true), "the engine is left alone")
  end
  ok(w.speed() > 80, "and it drives on: " .. w.speed())
end)

test("the top speed is shown in the units on the screen and kept in km/h", function()
  local w = sim({config = 'units = "mph"'})
  fake.press("F12") w.step(3)
  local M = {step = function(k) w.step(k) end}
  dofile("tests/support/menu.lua")(M)
  ok(M.go("Boats >", "Airboats >"), "in")
  ok(M.label("Top speed: 81 mph"), table.concat(M.rows(), "|"))
  while not M.hot():find("^Top speed") do M.key("DOWN") end
  M.key("RIGHT")
  local kept = (fake.files["store.json"] or ""):match('"airboat_speed":(%d+)')
  ok(kept and tonumber(kept) > 130 and tonumber(kept) < 142, "kept: " .. tostring(kept))
  for _ = 1, 40 do M.key("RIGHT") end
  ok(tonumber(fake.files["store.json"]:match('"airboat_speed":(%d+)')) <= 220, "within its range")
end)

test("the menu open: no spin starts, and the press that worked it is none after it", function()
  local w = sim() w.pad.rt = 1 w.step(secs(8))
  fake.press("F12") w.step(3)
  w.pad.lx, w.pad.a = 1, true w.step(5) ok(not w.state().spin, "open")
  fake.press("F12") w.step(10) ok(not w.state().spin, "still held as it shut")
end)

test("pauses and hitches: the clock and the boat a frame apart is no fling, and its speed stays", function()
  -- (claus's log, Dec 29: into a pause the boat stood for a frame, 3 s later it moved on two frames' way in one: that
  -- counted as flung about three times, and he drove on with the game's own slow boat)
  local w = sim()
  w.clock, fake.game_time = true, fake.game_time or 1000
  w.pad.rt = 1 w.step(secs(10))
  local top = 0
  for i = 1, 6 do
    w.moves = 0 w.step(1)
    if i % 2 == 0 then fake.now, fake.game_time = fake.now + 3000, fake.game_time + 3000 end
    w.moves = 2 w.step(1)
    w.moves = 1 w.step(secs(1))
    top = math.max(top, math.abs(w.b.w))
  end
  eq(w.state().bumps, 0, "none counted") ok(not w.state().resting, "still at work")
  ok(top < 0.1, "nor turned by it: " .. top)
  w.step(secs(30)) ok(w.speed() > 115, "as fast as ever: " .. w.speed())
  -- in the middle of a spin as well
  spin(w, 1) w.step(secs(1))
  w.moves = 0 w.step(1) w.moves = 2 w.step(1) w.moves = 1
  ok(w.state().spin, "it goes on") w.step(secs(6))
  ok(logged("spin 1 to the right, done"), "and round")
end)

test("really flung about three times: the pushes rest until he gets in again", function()
  local w = sim()
  w.pad.rt = 1 w.step(secs(6))
  for _ = 1, 3 do w.b.vx = w.b.vx + 25 w.step(30) end
  ok(w.state().resting, "rests")
  local n = w.pushes() w.step(60) eq(w.pushes(), n, "no push")
  fake.enter(nil) w.step(30) fake.enter(w.boat) w.step(60)
  ok(w.pushes() > n, "in again: at work")
end)

test("choppy water: it still gets there, isn't flung and spins once", function()
  math.randomseed(7)
  local w = sim()
  local function chop() w.b.vx, w.b.vy, w.b.w = w.b.vx + (math.random() - 0.5) * 0.5, w.b.vy + (math.random() - 0.5) * 0.5,
    w.b.w + (math.random() - 0.5) * 0.06 end
  w.pad.rt = 1 w.step(secs(40), chop)
  ok(w.speed() > 110 and w.speed() < 145, "top " .. w.speed())
  ok(math.abs(w.b.w) < 0.4, "straight " .. w.b.w)
  spin(w, -1, chop) ok(w.state().spin)
  w.step(secs(7), chop)
  ok(logged("spin 1 to the left, done"), "spun")
  eq(w.state().bumps, 0)
end)
