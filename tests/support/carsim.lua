-- The stand-in world for ViceUnleashed' offline tests (tests/*.lua load it with dofile).
--
-- A small physics model stands in for the car: throttle times power, minus drag. Power below 1 is ignored, as in
-- GTA VI. A stand-in for ViceUnleashed.asi applies the speed cap the mod asks for one frame later, as the plugin does,
-- and keeps the cap on the car's whole speed (sideways too), as the game's physics cap does. With the brake and the
-- throttle both down at a standstill the car stays where it is (a burnout).
--
-- The pushes (APPLY_FORCE_TO_ENTITY...) are taken as the mod means them: an impulse (kind 1) scaled by the car's mass
-- is a change of speed, in the car's own axes. One at the car's middle changes its speed along the nose
-- (st.pushes counts them, st.pushed adds them up; opts.pushGain makes each that many times stronger, a game that
-- reads the numbers another way). One off the middle turns it: st.twist adds up push times arm (positive = to the
-- left), st.twistNet what is left over sideways (the two ends should cancel).
--
-- The cameras follow the game's rules as far as the mod relies on them: one script camera renders at a time (the last
-- one RENDER_SCRIPT_CAMS turned on), an attached camera's offset is read in the car's own axes, and a cutscene can
-- take the screen (w.cutscene(true)).

dofile("tests/support/notes.lua")

local H = {}

local function readFile(p)
  local f = io.open(p, "rb")
  if not f then return nil end
  local t = f:read("a")
  f:close()
  return t
end
H.CONFIG = assert(readFile("mod/config.lua"), "run the tests from the repository's root")
H.DT = 1 / 60
local KEY, PROP = 0xB1, 0xABC

function H.joaat(s)
  local h = 0
  for c in s:lower():gmatch(".") do
    h = (h + c:byte()) & 0xFFFFFFFF
    h = (h + (h << 10)) & 0xFFFFFFFF
    h = h ~ (h >> 6)
  end
  h = (h + (h << 3)) & 0xFFFFFFFF
  h = h ~ (h >> 11)
  return (h + (h << 15)) & 0xFFFFFFFF
end
local ACCELERATE, BRAKE = H.joaat("INPUT_VEH_ACCELERATE"), H.joaat("INPUT_VEH_BRAKE")
local HANDBRAKE = H.joaat("INPUT_VEH_HANDBRAKE")

-- A config.lua with some lines changed: H.with({drift_cam = true, cam_method = '"fixed"'})
function H.with(changes, base)
  local text = base or H.CONFIG
  for k, v in pairs(changes) do
    local n
    text, n = text:gsub("(\n%s*" .. k .. " = )[^,\n]+", "%1" .. tostring(v))
    assert(n == 1, "config.lua has no line for " .. k)
  end
  return text
end
-- The tests drive a car whose engine runs; tests/test_ignition.lua turns the ignition on
-- (and bikes that start by themselves: tests/test_both.lua and tests/test_bike_kick.lua have the kickstart)
-- (nor the menu's own buttons: the ported tests press R1 + D-pad right. tests/test_menu.lua has the ones it comes with)
H.SHIPPED = H.CONFIG
H.CONFIG = H.with({ignition = false, kickstart = false, pad_menu = '"rb+right"'})

local function tops(vmax, n, spacing)
  local t = {}
  for i = 1, n do t[i] = vmax * (i / n) ^ (spacing or 0.75) end
  return t
end
H.tops = tops
H.T = tops(68.6, 6)  -- every car gets the same gears: 6th to 247 km/h

H.PLUGIN = '{"version":2,"build":"0.1.0","hooked":true,"chase":true,"rule":true,"looks":true,"brief":true}'
H.PLACED = '{"ok":true,"frames":30,"calls":60,"first":false,"lens":true,"far":0}'

function H.sim(opts)
  opts = opts or {}
  fake.frame_ms = 16
  fake.files["config.lua"] = opts.config or H.CONFIG
  if opts.store then fake.files["store.json"] = opts.store end
  fake.models[KEY] = {name = opts.name or "banshee", kind = "vehicle"}
  fake.models[PROP] = {name = "prop_am_bag_clutch_01a", kind = "object"}
  local car = fake.vehicle(KEY, {x = 0, y = 0, z = 0}, 0)
  local st = {speed = 0, power = 1, vmax = opts.vmax or 74.35, accel = 9, wheels = true, bike = opts.bike == true,
    setSpeeds = 0, powerSets = 0, driver = true, lateral = 0, cap = 0, hide = 0, states = 0,
    plugin = opts.plugin ~= false, fwd = {x = 0, y = 1},
    cams = {}, alive = {}, rendering = nil, renderOffs = 0, fovSets = 0, camAttaches = 0, propAttaches = 0,
    propDeleted = 0, propDetached = 0, destroyed = 0}
  local N = fake.natives
  -- st.other: another at the wheel (the player, "using" the car, is still getting in: a car taken from its driver)
  N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, seat)
    if v ~= car or seat ~= -1 then return nil end
    if st.other then return st.other end
    if st.driver and fake.player_vehicle == car then return fake.player end
  end
  -- On his way in, still on foot: st.entering, the game says which car he is getting into ("early": only asked the
  -- one way, "door": only the other, true: both; st.enteringCar: another car than the one of the tests); st.jacking,
  -- he is pulling somebody out; st.last, who last sat at the car's wheel. As it comes the game says none of the three.
  N["PED::GET_VEHICLE_PED_IS_ENTERING"] = function(p, early)
    if p == fake.player and fake.player_vehicle == nil and
       (st.entering == true or st.entering == (early and "early" or "door")) then
      return st.enteringCar or car
    end
  end
  N["PED::IS_PED_JACKING"] = function(p) return p == fake.player and st.jacking == true end
  N["VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT"] = function(v, seat)
    if v == car and seat == -1 then return st.last end
  end
  -- What the game tells of a dead engine: its health (1000 whole; opts.health: another, 0 for a game whose call
  -- tells nothing), a wreck (st.wreck), how much of the car is under water (st.wet). A dead engine doesn't run
  -- (H.dead), and st.deadStarts counts the times the game was asked to put one on.
  st.health, st.wreck, st.wet, st.deadStarts = opts.health or 1000, false, opts.wet or 0, 0
  N["VEHICLE::GET_VEHICLE_ENGINE_HEALTH"] = function(v) return v == car and st.health or 0 end
  N["ENTITY::IS_ENTITY_DEAD"] = function(e) return e == car and st.wreck == true end
  N["ENTITY::GET_ENTITY_SUBMERGED_LEVEL"] = function(e) return e == car and st.wet or 0 end
  local function dead() return st.broken == true end
  N["PED::IS_PED_SITTING_IN_ANY_VEHICLE"] = function() return fake.player_vehicle ~= nil end
  N["VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS"] = function() return st.bike and 0 or 2 end
  N["PED::IS_PED_ON_ANY_BIKE"] = function() return st.bike end
  N["VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED"] = function() return st.vmax end
  N["ENTITY::GET_ENTITY_SPEED"] = function() return math.sqrt(st.speed ^ 2 + st.lateral ^ 2) end
  N["ENTITY::GET_ENTITY_FORWARD_VECTOR"] = function() return {x = st.fwd.x, y = st.fwd.y, z = 0} end
  -- the ground's shape (opts.ground): loaded round the place the car was last at home, and after a move of more than
  -- GROUND_FAR metres only groundMs later; what the game says of it is true (the default here, as in a game that
  -- tells nothing: false), "lies" (never loaded, it says) or "none" (the call fails). A car on ground that isn't
  -- loaded, and not put anywhere in that frame, falls (st.fell)
  st.ground = opts.ground
  st.groundMs = opts.groundMs or 1500
  st.groundAsked, st.groundReads, st.puts = 0, 0, 0
  local function groundLoaded() return st.groundAt == nil or fake.now >= st.groundAt end
  st.groundLoaded = groundLoaded
  N["ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY"] = function()
    st.groundReads = st.groundReads + 1
    if st.ground == "none" then error("no such native here") end
    if st.ground == "lies" then return st.lied ~= true end  -- (true where it drives, false after the first move)
    if st.ground == nil then return false end
    return groundLoaded()
  end
  N["STREAMING::REQUEST_COLLISION_AT_COORD"] = function() st.groundAsked = st.groundAsked + 1 end
  N["ENTITY::SET_ENTITY_COORDS"] = function(e, v)
    if e == nil then return end
    local dx, dy = v.x - e.pos.x, v.y - e.pos.y
    e.pos = {x = v.x, y = v.y, z = v.z}
    st.puts, st.putOn = st.puts + 1, st.frameNo
    st.lied = true
    if dx * dx + dy * dy > 300 * 300 then st.groundAt = fake.now + st.groundMs end
  end
  N["ENTITY::GET_ENTITY_COORDS"] = function(e) return {x = e.pos.x, y = e.pos.y, z = e.pos.z} end
  N["VEHICLE::IS_VEHICLE_ON_ALL_WHEELS"] = function() return st.wheels end
  N["ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING"] = function()  -- st.hit: it hit something this frame
    st.hitChecks = (st.hitChecks or 0) + 1
    return st.hit == true
  end
  N["VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE"] = function(_, p) st.power, st.powerSets = p, st.powerSets + 1 end
  N["VEHICLE::SET_VEHICLE_FORWARD_SPEED"] = function(_, s) st.speed, st.setSpeeds = s, st.setSpeeds + 1 end
  N["PAD::IS_CONTROL_PRESSED"] = function(_, h)
    return (h == ACCELERATE and st.keyThrottle == true) or (h == BRAKE and st.keyBrake == true) or
           (h == HANDBRAKE and st.handbrake == true)
  end
  -- the engine: off, the throttle does nothing; and the game starts it again by itself on the throttle unless it
  -- was told not to (opts.engineStaysOn: a game that doesn't take it being turned off). Asked for "not at once",
  -- the game starts it its own way: the starter turns, and is heard, for opts.starterMs (0.7 s), then the engine
  -- runs (opts.starterNever: it doesn't). Anything asked "at once" meanwhile ends the starter: st.starterCut, and
  -- st.starterRan says how long it had turned
  st.engine, st.noAutoStart, st.starters = true, false, 0
  N["VEHICLE::SET_VEHICLE_ENGINE_ON"] = function(v, on, atOnce, noAuto)
    if v ~= car or (not on and opts.engineStaysOn) then return end
    if on and dead() then st.deadStarts = st.deadStarts + 1 end
    if on and atOnce == false then
      st.noAutoStart = noAuto == true
      if not st.engine and not st.starterUntil then
        st.starters, st.starterFrom = st.starters + 1, fake.now
        st.starterUntil = opts.starterNever and math.huge or fake.now + (opts.starterMs or 700)
      end
      return
    end
    if st.starterUntil then st.starterCut, st.starterRan, st.starterUntil = true, fake.now - st.starterFrom, nil end
    st.engine, st.noAutoStart = on, noAuto == true
  end
  st.pushes, st.pushed, st.twist, st.twistNet, st.twists = 0, 0, 0, 0, 0
  st.brakeOff = 0  -- frames the game's brake control was disabled on (it then doesn't brake on the next)
  N["PAD::DISABLE_CONTROL_ACTION"] = function(_, h, on)
    if h == BRAKE and on then st.brakeOff, st.brakeOffNow = st.brakeOff + 1, true end
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS"] = function(e, kind, v, _, rel, byMass)
    if e ~= car or kind ~= 1 or not rel or not byMass then st.badPush = true return end
    st.pushes, st.pushed, st.pushedX = st.pushes + 1, st.pushed + v.y, (st.pushedX or 0) + v.x
    -- the part of the push along the way the car goes (st.speed is along st.travel in a slide, the nose otherwise)
    local d, f = st.travel or st.fwd, st.fwd
    local along = v.x * (d.x * f.y - d.y * f.x) + v.y * (d.x * f.x + d.y * f.y)
    st.pushedAlong = (st.pushedAlong or 0) + along
    st.speed = st.speed + along * (opts.pushGain or 1)
  end
  N["ENTITY::APPLY_FORCE_TO_ENTITY"] = function(e, kind, v, at, _, rel, relAt, byMass)
    if e ~= car or kind ~= 1 or not rel or not relAt or not byMass then st.badPush = true return end
    st.twists = st.twists + 1
    st.twist = st.twist - v.x * at.y  -- the nose pushed to the left (-x) turns the car left
    st.twistNet = st.twistNet + v.x
  end

  -- cameras
  local nextCam = 7
  N["CAM::CREATE_CAMERA_WITH_PARAMS"] = function(_, at, _, fov, active)
    local id = nextCam
    nextCam = nextCam + 1
    st.cams[#st.cams + 1] = id
    st.alive[id], st.camAt, st.fov = true, at, fov
    if active then st.active = id end
    return id
  end
  -- the game blends from one camera to the other; here it is there at once
  N["CAM::SET_CAM_ACTIVE_WITH_INTERP"] = function(to, _, dur)
    st.active, st.interps = to, (st.interps or 0) + 1
    st.blends = st.blends or {}
    st.blends[#st.blends + 1] = {at = fake.now, dur = dur, yaw = st.yawOf(to)}
    if st.rendering and st.rendering ~= 99 then st.rendering = to end
  end
  N["CAM::SET_CAM_ACTIVE"] = function(c, on)  -- with script cameras showing, the active one shows at once (a cut)
    if on then
      st.active = c
      if st.rendering and st.rendering ~= 99 then st.rendering, st.cuts = c, (st.cuts or 0) + 1 end
    end
  end
  N["CAM::IS_CAM_INTERPOLATING"] = function() return false end
  st.camOffs = {}
  -- what a script did to the camera that shows (that makes the game take each frame for a cut: DLSS grain)
  st.touchedShowing = 0
  local function touch(c) if st.steady and c == st.rendering then st.touchedShowing = st.touchedShowing + 1 end end
  N["CAM::DOES_CAM_EXIST"] = function(c) return st.alive[c] == true end
  N["CAM::RENDER_SCRIPT_CAMS"] = function(on)
    if on then st.rendering = st.active else st.rendering, st.renderOffs = nil, st.renderOffs + 1 end
  end
  N["CAM::IS_CAM_RENDERING"] = function(c) return st.rendering == c end
  N["CAM::IS_GAMEPLAY_CAM_RENDERING"] = function() return st.rendering == nil end
  N["CAM::DESTROY_CAM"] = function(c) st.alive[c], st.destroyed = nil, st.destroyed + 1 end
  N["CAM::SET_CAM_FOV"] = function(c, f) touch(c) st.fov, st.fovSets = f, st.fovSets + 1 end
  N["CAM::SET_CAM_COORD"] = function(c) touch(c) st.camMoved = true end
  N["CAM::SET_CAM_ROT"] = function(c) touch(c) end
  N["CAM::POINT_CAM_AT_COORD"] = function(c) touch(c) end
  st.camRel = {}
  N["CAM::ATTACH_CAM_TO_ENTITY"] = function(c, e, off, rel)
    touch(c)
    st.camAttaches = st.camAttaches + 1
    if e == car then
      st.camOff, st.camOnProp, st.camOffs[c] = off, false, off
      -- the game reads the offset in the car's axes when told to (or always, as opts.carAxesOnly pretends)
      st.camRel[c] = rel ~= false or opts.carAxesOnly == true
    else
      st.camOnProp = true
    end
  end
  N["ENTITY::ATTACH_ENTITY_TO_ENTITY"] = function(_, _, _, off)
    st.propOff, st.propAttaches = off, st.propAttaches + 1
  end
  N["ENTITY::DELETE_ENTITY"] = function() st.propDeleted = st.propDeleted + 1 end
  N["ENTITY::DETACH_ENTITY"] = function() st.propDetached = st.propDetached + 1 end
  -- where the game puts the camera: its offset read in the car's own axes (x right, y ahead)
  function st.placed(cam)
    cam = cam or st.rendering
    local o = st.camOnProp and st.propOff or (cam and st.camOffs[cam]) or st.camOff
    if not o then return nil end
    if not st.camOnProp and cam and st.camRel[cam] == false then  -- world axes: the position follows, not the turn
      return {x = car.pos.x + o.x, y = car.pos.y + o.y, z = car.pos.z + o.z}
    end
    local f = st.fwd
    return {x = car.pos.x + o.x * f.y + o.y * f.x, y = car.pos.y - o.x * f.x + o.y * f.y, z = car.pos.z + o.z}
  end
  -- the way a camera looks at the car, in degrees (90 = up +y)
  function st.yawOf(cam)
    local at = st.placed(cam)
    return at and math.deg(math.atan(car.pos.y - at.y, car.pos.x - at.x))
  end
  N["CAM::GET_CAM_COORD"] = function(c) return st.placed(c) or {x = 0, y = 0, z = 0} end
  N["MISC::GET_FRAME_TIME"] = function() return H.DT end
  -- a world point in the car's own axes (x right, y ahead, z up), as the game gives it (here the car is level)
  N["ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"] = function(e, at)
    local f, dx, dy = st.fwd, at.x - e.pos.x, at.y - e.pos.y
    st.offsetCalls = (st.offsetCalls or 0) + 1
    return {x = dx * f.y - dy * f.x, y = dx * f.x + dy * f.y, z = at.z - e.pos.z}
  end

  fake.load(opts.dir or "mod")
  -- ViceUnleashed.asi as the release has it: it keeps the shift buttons from the game, and places the drift camera on
  -- every frame drawn (plugin/ViceShift.cpp; what it does there is plugin/test/hook_test.cpp's to check)
  local hello = opts.pluginJson or H.PLUGIN
  if st.plugin then fake.event("viceunleashed:plugin", hello) end

  -- The drift camera, as far as this side goes: the mod's word to the plugin on each of its frames
  -- ("viceunleashed:chase"). st.camOn: asked for on the last frame; st.chase: that word's numbers; st.chaseWords: how
  -- many came. The plugin answers twice a second that it places the view (opts.chased: another answer; false: none).
  local seen, frames = 0, 0
  local loaded = #fake.emitted  -- (the hello asked for at this load is answered above)
  st.chaseWords, st.camOn, st.camStarts, st.camOffs = 0, false, 0, 0
  local function plugin()  -- what the mod sent since the last frame
    local word, again
    for i = seen + 1, #fake.emitted do
      local e = fake.emitted[i]
      if e.name == "viceunleashed:state" and st.plugin then
        st.cap = tonumber(e.json:match('"cap":([%d%.e%-]+)')) or 0
        st.hide = tonumber(e.json:match('"hide":(%d+)')) or 0
        st.wait = tonumber(e.json:match('"wait":(%d+)')) or 0
        st.with = tonumber(e.json:match('"with":(%d+)')) or 0
        st.lead = tonumber(e.json:match('"lead":(%d+)')) or 0
        st.mates = tonumber(e.json:match('"mates":(%d+)')) or 0
        st.states = st.states + 1
      elseif e.name == "viceunleashed:chase" then
        word = {}
        for k, n in e.json:gmatch('"(%w+)":(%-?[%d%.]+e?[%+%-]?%d*)') do word[k] = tonumber(n) end
        if word.part == 1 then  -- (only what moves: the rest is as the last whole word had it, as in the plugin)
          local whole = {}
          for k, n in pairs(st.chaseWhole or {}) do whole[k] = n end
          for k, n in pairs(word) do if k ~= "part" then whole[k] = n end end
          word = whole
        else
          st.chaseWhole = word
        end
        st.chaseWords = st.chaseWords + 1
      elseif e.name == "viceunleashed:hello" and st.plugin and i > loaded then
        again = true  -- (the mod asks who is there, as it does after a reload: the plugin says hello again)
      end
    end
    seen = #fake.emitted
    if again then fake.event("viceunleashed:plugin", hello) end
    local on = word ~= nil and word.on == 1
    if on and not st.camOn then st.camStarts = st.camStarts + 1 end
    if st.camOn and not on then st.camOffs = st.camOffs + 1 end
    st.camOn = on
    if word then st.chase = word end
    frames = frames + 1
    if st.plugin and st.camOn and frames % 30 == 0 and st.chased ~= false then
      fake.event("viceunleashed:chased", st.chased or H.PLACED)
    end
  end
  st.chased = opts.chased

  local w = {car = car, st = st}
  function w.step(n, throttle, brake)
    for _ = 1, n or 1 do
      local t = throttle or 0
      if st.keyThrottle then t = 1 end
      if not opts.noPad then  -- (opts.noPad: a keyboard alone; st.keyThrottle is its throttle)
        local pad = fake.pad_state or {}
        pad.rt, pad.lt = st.keyThrottle and 0 or (throttle or 0), brake or 0
        fake.pad_state = pad
      end
      if st.starterUntil and fake.now >= st.starterUntil then  -- the starter has turned its time: it runs
        st.engine, st.starterRan, st.starterUntil = true, fake.now - st.starterFrom, nil
      end
      if not st.engine and t > 0 and not st.noAutoStart and not st.starterUntil and st.driver and
         fake.player_vehicle == car and not dead() then
        st.engine = true  -- the game's own start
      end
      if dead() then st.engine = false end  -- (whatever was asked of it)
      if not st.engine then t = 0 end
      local p = math.max(1, st.power)
      local a
      local braking = st.brakeOffNow and 0 or (brake or 0)  -- the mod took the brake from the game last frame
      st.brakeOffNow = false
      if braking > 0 and st.speed > 0 then a = -12 * braking
      elseif braking > 0 and t > 0.5 and st.speed > -0.05 then a = 0  -- a burnout: it stays where it is
      elseif braking > 0 and st.speed <= 0.05 then a = st.engine and -4 * braking or 0  -- (backing up: on the engine)
      else
        local v = math.abs(st.speed)
        local resist = math.min(0.3 + 0.004 * v ^ 1.5, v / H.DT) * (st.speed >= 0 and 1 or -1)
        a = t * st.accel * p * math.max(0, 1 - (math.max(st.speed, 0) / st.vmax) ^ 2) - resist
      end
      st.speed = st.speed + a * H.DT
      if st.holdLateral then st.lateral = st.holdLateral end  -- a drift that the driver holds
      if st.cap > 0 then
        local total = math.sqrt(st.speed ^ 2 + st.lateral ^ 2)
        if total > st.cap then
          local k = st.cap / total
          st.speed, st.lateral = st.speed * k, st.lateral * k
        end
      end
      local d = st.travel or st.fwd  -- where it goes: the nose, or (in a slide) somewhere else
      car.pos.x = car.pos.x + (d.x * st.speed + d.y * st.lateral) * H.DT
      car.pos.y = car.pos.y + (d.y * st.speed - d.x * st.lateral) * H.DT
      st.frameNo = (st.frameNo or 0) + 1
      fake.frame(1)
      if not st.groundLoaded() and st.putOn ~= st.frameNo then st.fell = true end  -- (nothing under it, and let go)
      plugin()
    end
  end
  function w.press(button)
    fake.pad_state = fake.pad_state or {}
    fake.pad_state[button] = true
    w.step(2, fake.pad_state.rt)
    fake.pad_state[button] = false
    w.step(1, fake.pad_state.rt)
  end
  -- a cutscene's camera takes the screen (true) or gives it back (false)
  function w.cutscene(on)
    if on then st.rendering = 99 else st.rendering = nil end
  end
  -- a text drawn plain, or in a style (its size and alignment then come from the style)
  local function asText(d)
    if d.kind == "text" then return d end
    if d.kind == "text_styled" then
      local sty = fake.text_styles[d.style + 1] or {}
      return {kind = "text", text = d.text, x = d.x, y = d.y, size = sty.size, align = sty.align or 0, font = sty.font,
              color = sty.color}
    end
  end
  function w.texts()
    local t = {}
    for _, d in ipairs(fake.draws) do t[#t + 1] = asText(d) end
    return t
  end
  function w.text(pred)
    for _, d in ipairs(w.texts()) do if pred(d) then return d end end
  end
  function w.label(s) return w.text(function(d) return d.text == s end) end
  dofile("tests/support/menu.lua")(w)
  function w.has(s) return w.text(function(d) return type(d.text) == "string" and d.text:find(s, 1, true) end) end
  -- the gear is the biggest left-aligned text on the panel
  function w.gear()
    local best
    for _, d in ipairs(w.texts()) do
      if (d.align or 0) == 0 and (not best or (d.size or 0) > (best.size or 0)) then best = d end
    end
    return best and best.text
  end
  -- the speed on the panel: its digits, right-aligned (align 1), read from the right
  function w.speed()
    local ds = {}
    for _, d in ipairs(w.texts()) do if d.align == 1 and d.text:match("^%d$") then ds[#ds + 1] = d end end
    table.sort(ds, function(a, b) return a.x < b.x end)
    local t = {}
    for _, d in ipairs(ds) do t[#t + 1] = d.text end
    return tonumber(table.concat(t))
  end
  function w.kmh() return st.speed * 3.6 end
  function w.count(pattern)
    local n = 0
    for _, l in ipairs(fake.logs) do if tostring(l):find(pattern, 1, true) then n = n + 1 end end
    return n
  end
  -- the drift camera: asked of the plugin on the last frame (and no script camera, ever); how often it came
  function w.camOn() return st.camOn == true and #st.cams == 0 end
  function w.starts() return st.camStarts end
  -- where the view looks along, in degrees (90 = up +y): this side's own swing with a held look on top, as said
  function w.camYaw() return st.camOn and st.chase and math.deg(st.chase.yaw) or nil end
  function w.logged(pattern)
    for _, l in ipairs(fake.logs) do if tostring(l):find(pattern, 1, true) then return true end end
    return false
  end
  -- the natives called in one more frame
  function w.calls(throttle)
    local before = #fake.calls
    w.step(1, throttle)
    local t = {}
    for i = before + 1, #fake.calls do local c = fake.calls[i] if c.name then t[#t + 1] = c.name end end
    return t
  end
  function w.store() return fake.files["store.json"] or "" end
  return w
end

-- What the mod keeps to itself, for the few tests that need it. The rally side's place (rally.lua, loaded only if the
-- file is there) stands on the same base as the rest, so a stand-in for it can look at the gears' state and say a few
-- things in the log when asked: fake.files["rally.lua"] = H.PEEK before the mod loads, then
-- fake.event("test:peek", "{}"), a frame, and H.peeked().
H.PEEK = [[
local S = require("gears").S
vh.on("test:peek", function()
  vh.log(string.format("peek: ease %s, nose rate %.3f, nose kept %s", tostring(S.handEase ~= nil), S.noseRate or 0,
    tostring(S.prevNose ~= nil)))
end)
return {frame = function() end, stop = function() end}
]]
-- The last answer: is a change of camera kind still being eased in, how fast the mod takes the nose to turn (rad/s),
-- and whether it remembers where the nose pointed.
function H.peeked()
  for i = #fake.logs, 1, -1 do
    local e, r, k = tostring(fake.logs[i]):match("peek: ease (%a+), nose rate (%-?[%d%.]+), nose kept (%a+)")
    if e then return e == "true", tonumber(r), k == "true" end
  end
end

-- Another person of the rig, as the game hands one over (GONE: one who is no longer there). Not one of fake.entities.
function H.person(gone)
  local p = fake.vehicle(0xBEEF, {x = 0, y = 0, z = 0})
  table.remove(fake.entities)
  p.kind, p.deleted = "ped", gone
  return p
end

-- Drives through the gears to gear G at full throttle, shifting at 97 % of each gear's top.
function H.upTo(w, g, T)
  T = T or H.T
  while tonumber(w.gear() or 1) < g do
    local at = tonumber(w.gear() or 1)
    local guard = 0
    while w.st.speed < T[at] * 0.97 and guard < 60 * 30 do w.step(1, 1) guard = guard + 1 end
    w.press("b")
  end
end

return H
