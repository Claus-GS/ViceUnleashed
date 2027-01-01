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
  eq(w.hot(), "Aircraft: Stunts on", "the cursor")
  w.key("RETURN")
  w.step(40, 0)
  ok(w.label("duster, 108 km/h"), table.concat(w.rows(), "|"))
  w.go("Camera >", "Aircraft camera >", "Cruise >")
  ok(w.label("Settings for: Planes"), "on what he flies")
  fake.mouse_state = nil
  w.key("DOWN", 3)
  w.key("RIGHT")
  w.step(1, 0)
  eq(P.set[2].look, -4, "a slider goes to the plugin at once")
  P.menu()
  ok(w.store():find('"air":{', 1, true) and w.store():find('"look":-4', 1, true), "kept as it shuts: " .. w.store())
  ok(not w.store():find('"menu":{', 1, true), "and nothing of the others'")
  fake.reload()
  P.at = 1
  P.fly("jet")
  eq(P.set[2].look, -4, "still so after a reload")
  P.menu()
  w.go("Options >")
  w.click("Reset all settings")
  w.click("Sure? Press again")
  w.step(1, 0)
  eq(P.set[2].look, -5, "Reset all settings has it too")
end)

test("presets, for planes or for helicopters", function()
  local P, w = world()
  P.fly("duster")
  P.menu()
  w.go("Camera >", "Aircraft camera >")
  ok(w.label("Settings for: Planes") and w.label("Preset: Normal"), table.concat(w.rows(), "|"))
  w.click("Preset: Normal")
  w.step(1, 0)
  ok(w.label("Preset: Far"), table.concat(w.rows(), "|"))
  eq(P.set[2].back, 1.6, "at once")
  w.click("Settings for: Planes")
  w.step(1, 0)
  ok(w.label("Settings for: Helicopters") and w.label("Preset: Normal"), "theirs stay as they are")
  w.click("Settings for: Helicopters")
  w.step(1, 0)
  ok(w.label("Settings for: Planes"), "the two, and no third")
  -- every choice says what it is, in full
  w.go("Camera >", "Aircraft camera >", "Preset: Far")
  local said = {}
  for _ = 1, 4 do
    w.step(1, 0)
    local foot = w.foot()
    ok(foot and #foot > 20 and not foot:find("%.%.$") and not said[foot], w.hot() .. ": " .. tostring(foot))
    said[foot] = true
    w.key("RIGHT")
  end
  w.go("Camera >", "Aircraft camera >", "Landing and speed >")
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
  ok(w.go("Camera >") and w.label("Aircraft camera: Resting"), "and in the menu")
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

-- R1 held and R3 pressed, as the player does it
local function combo(w)
  fake.pad_state = fake.pad_state or C.pad()
  fake.pad_state.rb = true
  w.step(3, 0)
  fake.pad_state.rs = true
  w.step(4, 0)
  fake.pad_state.rs, fake.pad_state.rb = false, false
  w.step(4, 0)
end

test("R1 + R3 in an aircraft: air camera, the game's own, first person, and round again", function()
  local P, w = world()
  P.fly("maverick")
  eq(P.state.on, 1, "the air camera") eq(P.state.first, 0, "not inside")
  combo(w) w.step(10, 0)
  eq(P.kind(), 0, "the game's own: let go of") ok(fake.noted("Camera: game's own"), "said")
  combo(w) w.step(10, 0)
  eq(P.state.first, 1, "first person") ok(fake.noted("Camera: first person"), "said")
  combo(w) w.step(10, 0)
  eq(P.state.first, 0, "outside again") eq(P.state.on, 1, "the air camera")
  -- the game's own button leaves first person: the air camera then
  combo(w) combo(w) w.step(10, 0)
  eq(P.state.first, 1, "inside")
  P.send(EV .. "left", {})
  w.step(10, 0)
  eq(P.state.first, 0, "left") eq(P.state.on, 1, "the air camera is back")
end)

test("a change with R1 + R3 is for now only; a pick in the menu is kept", function()
  local P, w = world()
  P.fly("maverick")
  combo(w) w.step(100, 0)
  fake.reload() P.at = 1
  P.fly("maverick")
  eq(P.state.on, 1, "the air camera after a restart")
  P.menu() w.go("Camera >", "Aircraft camera >") w.click("Camera: Air camera") w.step(1, 0)
  ok(w.label("Camera: Game's own"), table.concat(w.rows(), "|"))
  ok(not w.label("Preset: Normal"), "no pictures to choose from")
  P.menu() w.step(100, 0)
  fake.reload() P.at = 1
  P.fly("maverick")
  eq(P.kind(), 0, "kept off")
end)

test("the game's drones are left out of the views", function()
  local P, w = world()
  P.fly("dzy200")
  combo(w) w.step(10, 0)
  ok(not fake.noted("Camera: game's own"), "nothing changed")
  eq(P.state.on, 1, "still as it was")
end)

test("free or fixed, the lens, the swing and the height lock: for planes and helicopters apart", function()
  local P, w = world()
  P.fly("lazer")
  eq(P.set[2].swing, 0.5, "a plane's swing") eq(P.set[2].lens, 6, "and lens") eq(P.set[2].fixed, 0, "free")
  P.menu() w.go("Camera >", "Aircraft camera >")
  w.click("Camera is: Free") w.step(1, 0)
  eq(P.set[2].fixed, 1, "fixed") ok(w.label("Camera is: Fixed"), "and it says so")
  ok(not P.set[1] or P.set[1].fixed == 0, "a helicopter's stays")
  w.go("Camera >", "Aircraft camera >", "Movement >")
  for _, r in ipairs({"Swing", "Height lock"}) do
    ok(w.click(r), r)
    ok(#(w.foot() or "") > 20, r .. " says what it does")
  end
  w.go("Camera >", "Aircraft camera >", "Cruise >") ok(w.label("Wider lens"), "the lens")
end)

test("a stunt's view: behind and level for a helicopter, round with a plane, and the menu changes it", function()
  local P, w = world()
  P.fly("maverick")
  eq(P.set[1].stay, 1, "a helicopter: it stays behind")
  P.menu() w.go("Camera >", "Aircraft camera >", "Movement >")
  w.click("In a stunt it: Stays behind you") w.step(1, 0)
  eq(P.set[1].stay, 0, "round with it") ok(w.label("In a stunt it: Goes round with it"), "and it says so")
  P.fly("lazer")
  eq(P.set[2].stay, 0, "a plane: round with it, as before")
end)

test("1.5.0 begins a plane's picture anew, once, with the camera on; the rest that was set stays", function()
  local P = world({store = '{"air":{"camera":false,"plane":{"look":6,"below":0,"distance":1.1,"landing_look":0},' ..
    '"helicopter":{"look":8,"below":7}}}'})
  P.fly("lazer")
  eq(P.state.on, 1, "on") eq(P.set[2].look, -5, "a new look") eq(P.set[2].below, 11) eq(P.set[2].back, 0.55)
  eq(P.set[2].low_look, 0, "the landing stays")
  P.fly("maverick") eq(P.set[1].look, 8, "a helicopter's stays") eq(P.set[1].below, 7)
  fake.mod_vh.store.set("air", {picture = 3, plane = {look = 2}})
  fake.reload() P.at = 1
  P.fly("lazer") eq(P.set[2].look, 2, "set after that: kept")
end)

test("a weapon out behind an aircraft: the air camera lets go, and the right stick is the plugin's to aim with", function()
  local P = world()
  fake.event("viceunleashed:plugin", (C.PLUGIN:gsub("}$", ',"orbit":true,"aim":true}')))
  local held, thing = 0xAAAA, false
  fake.natives["WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH"] = function() return 0xAAAA end
  fake.natives["WEAPON::_GET_PED_CURRENT_HELD_WEAPON"] = function() return held end
  fake.natives["WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED"] = function() return true end
  fake.natives["WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX"] = function() return thing and 7 or 0 end
  local function aim()
    for i = #fake.emitted, 1, -1 do
      if fake.emitted[i].name == "viceunleashed:aim" then return fake.mod_vh.json.decode(fake.emitted[i].json) end
    end
  end
  P.fly("maverick")
  eq(P.state.on, 1) eq(aim(), nil)
  held = 0x1234
  P.w.step(30, 0)
  eq(P.state.on, 1, "the aircraft's own gun is no weapon in the hand") eq(aim(), nil)
  thing = true
  fake.pad_state.rx = 0.5
  P.w.step(30, 0)
  eq(P.state.on, 0, "the air camera lets go") eq(aim().orb, 2) eq(aim().sx, 0.5) eq(aim().air, 1) eq(aim().high, 120)
  held, thing = 0xAAAA, false
  P.w.step(30, 0)
  eq(P.state.on, 1) eq(aim().orb, 0)
end)
