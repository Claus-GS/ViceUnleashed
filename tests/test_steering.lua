-- The steering wheel inside ViceUnleashed (steering.lua, ViceSteering's own file, which has the rest of its tests there):
-- it asks for the big wheel in cars only, under this mod's own messages, and has its page.
dofile("tests/support/notes.lua")
local EV, KEY = "viceunleashed:steer_", 0xF1

local function start(config)
  fake.files["config.lua"] = config
  fake.frame_ms = 16
  fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v) return v == fake.player_vehicle and fake.player or nil end
  fake.load("mod")
end
local function enter(name)
  fake.models[KEY] = {name = name, kind = "vehicle"}
  fake.enter(fake.vehicle(KEY, {x = 0, y = 0, z = 30}, 0))
  fake.frame(60)
end
local function last(name)
  for i = #fake.emitted, 1, -1 do
    if fake.emitted[i].name == EV .. name then return fake.mod_vh.json.decode(fake.emitted[i].json) end
  end
end

test("in a car the wheel is asked for, on a bike and in a boat it isn't", function()
  start()
  enter("bati") eq(last("state"), nil, "a bike")
  enter("squalo") eq(last("state"), nil, "a boat")
  enter("vigero")
  local w = last("state")
  eq(w.on, 1) eq(w.hands, 1) eq(w.lock, 900)
  ok(last("hello"), "the plugin is asked")
  for _, e in ipairs(fake.emitted) do ok(not e.name:find("^vsteer:"), "never under the separate mod's name") end
  fake.enter(nil) fake.frame(60)
  eq(last("state").on, 0, "out of it")
end)

test("its settings: the lock, the hands, off", function()
  start("return {steering_lock = 540, steering_hands = false}")
  enter("vigero")
  eq(last("state").lock, 540) eq(last("state").hands, 0)
end)
test("beside a plugin from before the new hands they are the game's own, until the game's next start", function()
  start()
  enter("vigero")
  eq(last("state").hands, 1)
  fake.event(EV .. "plugin", '{"wheel":"","hands":"","arms":2}') fake.frame(30)
  eq(last("state").hands, 1)
  fake.event(EV .. "plugin", '{"wheel":"","hands":""}') fake.frame(30)
  eq(last("state").hands, 0) eq(last("state").on, 1)
end)
test("switched off it says nothing", function()
  start("return {steering = false}")
  enter("vigero")
  eq(last("state"), nil)
end)

test("the hands can be switched off in first person: only the wheel is seen, and from outside they are there", function()
  start("return {steering_show_hands = false}")
  local cam = {x = 0, y = 0.1, z = 0.7}
  fake.natives["CAM::GET_FINAL_RENDERED_CAM_COORD"] = function() return {x = 1, y = 2, z = 3} end
  fake.natives["ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"] = function() return cam end
  enter("vigero")
  eq(last("state").hide, 1)
  cam = {x = 0, y = -5, z = 1.5}
  fake.frame(3)
  eq(last("state").hide, 0)
end)
