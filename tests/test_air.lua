-- The air camera inside the mod: it is at work in an aircraft and nowhere else, the cars' and the bikes' side keep out of
-- an aircraft, and its settings are in the one menu.
local C = dofile("tests/support/carsim.lua")
local KEY, EV = 0xA1, "viceunleashed:air_"

-- The car world, with an aircraft in it and a stand-in for the air camera's half of the plugin: P.state and P.set[kind]
-- are what that was told last, P.fly(name) puts the player into one (nil: out of it).
local function world(opts)
  opts = opts or {}
  local w = C.sim({config = opts.config or C.CONFIG, store = opts.store})
  local P = {w = w, set = {}, states = 0, at = 1, answer = {ok = true, why = "placed", speed = 30, us = 2}}
  local json = fake.mod_vh.json
  function P.send(name, v) fake.event(name, json.encode(v)) end
  local step = w.step
  function w.step(n, ...)
    for _ = 1, n or 1 do
      step(1, ...)
      for i = P.at, #fake.emitted do
        local e = fake.emitted[i]
        if e.name:sub(1, #EV) == EV then
          local v, word = json.decode(e.json), e.name:sub(#EV + 1)
          if word == "hello" then P.send(EV .. "plugin", {version = 1, build = "0"}) end
          if word == "set" then P.set[v.kind] = v end
          if word == "state" then
            P.state, P.states = v, P.states + 1
            if v.say == 1 then P.send(EV .. "flying", P.answer) end
          end
        end
      end
      P.at = #fake.emitted + 1
    end
  end
  fake.natives["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function() return 120 end
  local seat = fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"]
  fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, n)
    if v ~= nil and v == P.craft then return n == -1 and fake.player_vehicle == v and fake.player or nil end
    return seat(v, n)
  end
  function P.fly(name)
    if name then
      fake.models[KEY] = {name = name, kind = "vehicle"}
      P.craft = fake.vehicle(KEY, {x = 0, y = 0, z = 100}, 0)
      fake.enter(P.craft)
    else
      fake.enter(nil)
    end
    w.step(40, 0)
  end
  function P.kind() return P.state and P.state.kind or 0 end
  function P.menu() fake.press("F12") w.step(3, 0) end
  return P, w
end
local function engineCalls()
  local n = 0
  for _, c in ipairs(fake.calls) do
    if (type(c) == "table" and (c.name or c[1]) or c) == "VEHICLE::SET_VEHICLE_ENGINE_ON" then n = n + 1 end
  end
  return n
end

test("in an aircraft the air camera is on, and the cars' side leaves it alone", function()
  local P, w = world()
  P.fly("maverick")
  eq(P.kind(), 1, "a helicopter") eq(P.state.on, 1, "on")
  eq(P.set[1].look, 9, "its picture")
  eq(fake.mod_vh.exports.state().air, "helicopter", "said to others")
  local calls = engineCalls()
  w.step(300, 1)
  eq(engineCalls(), calls, "no key, no kick") eq(w.gear(), nil, "no gears")
  P.fly("lazer")
  eq(P.kind(), 2, "a plane")
  P.fly(nil)
  eq(P.kind(), 0, "out of it")
end)

test("with the phone out the camera is the game's own, and the air camera comes back after it", function()
  local P, w = world()
  P.fly("maverick")
  eq(P.state.on, 1, "at work")
  fake.phone_open = true
  w.step(3, 0)
  eq(P.state.on, 0, "the phone is out") eq(P.kind(), 1, "still flying: it eases over")
  fake.phone_open = false
  w.step(3, 0)
  eq(P.state.on, 1, "put away: back")
end)

test("in a car it says nothing at all", function()
  local P, w = world()
  fake.enter(w.car)
  w.step(400, 1)
  ok(w.gear(), "a car, in manual") eq(P.states, 0, "not a word to the air camera")
end)

test("the menu in an aircraft: the line at the top, the cursor on Aircraft, and what is changed there", function()
  local P, w = world()
  P.fly("duster")
  P.menu()
  ok(w.label("Plane: duster, air camera on"), "the line at the top: " .. table.concat(w.rows(), "|"))
  eq(w.hot(), "Aircraft: Air camera", "the cursor")
  w.key("RETURN")
  w.step(40, 0)
  ok(w.label("duster, 108 km/h"), table.concat(w.rows(), "|"))
  w.go("Aircraft >", "Cruise >")
  ok(w.label("Settings for: Planes"), "on what he flies")
  fake.mouse_state = nil
  w.key("DOWN")
  w.key("RIGHT")
  w.step(1, 0)
  eq(P.set[2].look, 0, "a slider goes to the plugin at once")
  P.menu()
  ok(w.store():find('"air":{', 1, true) and w.store():find('"look":0', 1, true), "kept as it shuts: " .. w.store())
  ok(not w.store():find('"menu":{', 1, true), "and nothing of the others'")
  fake.reload()
  P.at = 1
  P.fly("jet")
  eq(P.set[2].look, 0, "still so after a reload")
  P.menu()
  w.go("Options >")
  w.click("Reset all settings")
  w.click("Sure? Press again")
  w.step(1, 0)
  eq(P.set[2].look, -1, "Reset all settings has it too")
end)

test("presets, for planes or for helicopters", function()
  local P, w = world()
  P.fly("duster")
  P.menu()
  w.click("Aircraft")
  ok(w.label("Settings for: Planes") and w.label("Preset: Normal"), table.concat(w.rows(), "|"))
  w.click("Preset: Normal")
  w.step(1, 0)
  ok(w.label("Preset: Far"), table.concat(w.rows(), "|"))
  eq(P.set[2].back, 1.5, "at once")
  w.click("Settings for: Planes")
  w.step(1, 0)
  ok(w.label("Settings for: Helicopters") and w.label("Preset: Normal"), "theirs stay as they are")
  w.click("Settings for: Helicopters")
  w.step(1, 0)
  ok(w.label("Settings for: Planes"), "the two, and no third")
  -- every choice says what it is, in full
  w.go("Aircraft >", "Preset: Far")
  local said = {}
  for _ = 1, 4 do
    w.step(1, 0)
    local foot = w.foot()
    ok(foot and #foot > 20 and not foot:find("%.%.$") and not said[foot], w.hot() .. ": " .. tostring(foot))
    said[foot] = true
    w.key("RIGHT")
  end
  w.go("Aircraft >", "Landing and speed >")
  ok(w.label("Fast: shake"), "the shake is there") eq(P.set[2].shake, 0, "and off")
end)

test("the mod switched off, and on again, in flight", function()
  local P, w = world()
  P.fly("maverick")
  eq(P.kind(), 1, "at work")
  w.power()
  w.step(20, 0)
  eq(P.kind(), 0, "off: the camera is let go of")
  local n = P.states
  w.step(200, 0)
  eq(P.states, n, "and nothing more is said")
  w.power()
  w.step(40, 0)
  eq(P.kind(), 1, "on again")
end)

test("a separate Vice Flight: said once, and this one rests", function()
  local P, w = world()
  P.fly("maverick")
  eq(P.kind(), 1, "at work")
  P.send("viceflight:state", {kind = 1, on = 1})
  w.step(20, 0)
  eq(P.kind(), 0, "let go of") ok(fake.noted("take the separate one out"), "said")
  local notes = #fake.notes
  P.send("viceflight:state", {kind = 1, on = 1})
  w.step(400, 0)
  eq(#fake.notes, notes, "once") eq(P.kind(), 0, "for good")
  P.menu()
  ok(w.label("Aircraft: Resting"), "and in the menu")
  fake.enter(w.car)
  w.step(60, 1)
  ok(w.gear(), "the rest of the mod goes on")
end)

test("config.lua: the air camera's own table, and aircraft from other mods", function()
  local air = [[{camera = false, plane = {look = 11}, extra_planes = {"Concorde"}}]]
  local text = C.CONFIG:gsub("air = {.-\n  },", function() return "air = " .. air .. "," end)
  local P, w = world({config = text})
  P.fly("concorde")
  eq(P.set[2].look, 11, "its own look") eq(P.kind(), 0, "camera off: it keeps out of the game")
  eq(w.gear(), nil, "no car to the other side")
  P.menu()
  ok(w.label("Plane: concorde, the game's own camera"), table.concat(w.rows(), "|"))
end)

test("if the camera can't run it says why, and if it fails it alone is stopped", function()
  local P, w = world()
  P.fly("maverick")
  P.send(EV .. "flying", {ok = false, why = "this game build isn't 1.0.2.1"})
  w.step(30, 0)
  ok(fake.noted("this game build isn't 1.0.2.1"), "why it can't run is said")
  local emit, broke = fake.mod_vh.emit, false
  fake.mod_vh.emit = function(name, ...)
    if name == EV .. "state" and not broke then broke = true error("broken") end
    return emit(name, ...)
  end
  w.step(30, 0)
  ok(fake.noted("the air camera stopped after an error"), "stopped, and said") eq(P.kind(), 0, "let go of")
  P.menu()
  ok(w.label("Cars") and not w.label("Aircraft"), "its row is gone")
  P.menu()
  fake.enter(w.car)
  w.step(60, 1)
  ok(w.gear(), "the rest goes on")
end)
