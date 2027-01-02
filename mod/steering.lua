-- The steering wheel: it turns as far as a real car's, 900 degrees from lock to lock, and the driver's hands go round
-- with it, one letting go and taking it again further round while the other holds. The game's own wheel stops at 135
-- degrees to each side. And when he shifts by hand, the one on the gear lever's side goes to it and comes back. The
-- turning and the hands are the plugin's (plugin/steer); this file says when, and how far, and has the menu's page.
-- Nothing of how the car drives is changed: only what is seen of it.
-- The same file is in ViceSteering and in ViceUnleashed: change both.
local C = require("core")
local SET = require("settings")
local row = require("menu").row
local cfg, try = SET.cfg, C.try

local M = {}
local EV = C.STEER_EV  -- what its messages begin with: each of the two mods has its own

-- The plugin's numbers by the names config.lua has for them (steering_tune), and in its message
local TUNE = {calm = "speed_small", brisk = "speed_big", slide = "speed_slide", back = "speed_back",
  quickness = "quickness", grip = "road", life = "life", steady = "steady",
  rest = "hands_at", over = "reach_over", across = "reach_across", under = "reach_under", low = "reach_low",
  take_over = "take_over", take_under = "take_under", beyond = "take_beyond",
  change = "hands_change", cross = "arms_cross", high = "hands_low",
  step = "hand_step", move = "hand_time", quick = "hand_quick",
  lift = "hand_lift", settle = "settle", both = "both_hands", elbow = "elbow", elbow_rest = "elbow_out",
  lever_ahead = "lever_ahead", lever_down = "lever_down", lever_aside = "lever_aside", lever_half = "lever_half",
  lever_throw = "lever_throw", lever_fetch = "lever_fetch", lever_push = "lever_push", lever_stay = "lever_stay",
  lever_leave = "lever_leave",
  round = "hand_turn", forward = "grip_forward", off = "grip_off", slant = "hand_slant", grasp = "grasp",
  radius = "rim_radius", tube = "rim_half",
  up = "middle_up", right = "middle_right", out = "hands_out", closer = "hands_closer", size = "body_size",
  lead = "lead"}

local LOCKS = {360, 540, 720, 900, 1080}
-- ms between two words while he drives; and how often a plugin is asked that hasn't answered
local EVERY, AGAIN = 200, 1500
local LOOK = 30  -- ms between two looks at the gear he is in
-- The phone is out: ms for his hands to let go and the wheel to turn back to where the game has it, and then the mod is
-- out of it; and ms after it is gone, for the hand that had it to be back
local LET_GO, BACK = 450, 600
local S = {at = -1e9, said = "", askedAt = -1e9, asked = 0, on = false, lookedAt = -1e9}

vh.on(EV .. "plugin", function(_, v)
  if type(v) ~= "table" then return end
  S.plugin = {wheel = type(v.wheel) == "string" and v.wheel or "", hands = type(v.hands) == "string" and v.hands or "",
    arms = math.type(v.arms) and v.arms or 1}
end)
-- These files can be newer than the plugin in the running game, which is the old one until the game's next start. Its
-- old hands stay off.
local function old() return S.plugin ~= nil and S.plugin.arms < 2 end

local function word(on, hands)
  local t = {on = on and 1 or 0, hands = hands and 1 or 0, lock = cfg.steering_lock}
  for k, name in pairs(TUNE) do
    local n = type(cfg.steering_tune) == "table" and cfg.steering_tune[name]
    if type(n) == "number" and n == n then t[k] = n end
  end
  if S.shift then t.shift, t.was, t.gear = S.shift, S.was, S.into end
  return t
end

local function rest()
  if not S.on then return end
  S.on, S.said, S.eyes, S.gear = false, "", nil, nil
  pcall(vh.emit, EV .. "state", word(false, false))
end
M.stop = rest

-- Is he driving a car? (A bike has bars, a boat and an aircraft are left alone.)
local function car()
  local me, v, driving = C.seat()
  if not driving then return nil end
  return C.vehicle(v, me).kind == "car" and v or nil
end

-- Is a weapon out? There has to be a thing in his hand, or the game's word that it isn't put away.
local function armed()
  local me = C.seat()
  local function hash(h) return math.type(h) == "integer" and h & 0xFFFFFFFF or 0 end
  local bare = hash(try("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", me))
  if bare == 0 then bare = hash(vh.joaat("WEAPON_UNARMED")) end
  local held = hash(try("WEAPON::_GET_PED_CURRENT_HELD_WEAPON", me))
  local thing = try("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", me, 0)
  thing = thing ~= nil and thing ~= 0 and thing ~= false
  local drawn = try("WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED", me) == false
  return thing and drawn or held ~= 0 and held ~= bare and (thing or drawn)
end

-- His hands hold the phone beside the wheel, where a hand on the rim would be: the plugin can't tell the two
-- apart. So all
-- of it is the game's own while the phone is out. True: nothing more to say.
local function phone(now)
  if C.phoneOpen() then
    S.phoneLast = now
    if not S.phoneAt then S.phoneAt, S.at = now, -1e9 end  -- (at once)
  elseif S.phoneAt and now - S.phoneLast >= BACK then
    S.phoneAt, S.at = nil, -1e9
  end
  if not S.phoneAt then return false end
  if now - S.phoneAt >= LET_GO then rest() return true end
  return false
end

-- Is he seen from his own eyes? By where the picture is taken from, whosever camera that is: near his head, in his own
-- axes (right, ahead, up). Sitting in a car those begin about 35 cm ahead of his eyes, and NeckFX takes the eyes back
-- by as much again as the car pulls away. Any camera that looks at him from outside is further off than this.
local function eyes()
  local me = C.seat()
  local cam = try("CAM::GET_FINAL_RENDERED_CAM_COORD")
  local p = cam and try("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", me, cam)
  if type(p) ~= "table" and type(p) ~= "userdata" then return S.eyes == true end  -- (not known: as it was)
  local more = S.eyes and 0.15 or 0  -- (so that it doesn't come and go at the edge)
  local at = math.abs(p.x) < 0.9 + more and p.y > -1.35 - more and p.y < 0.9 + more and p.z > -0.1 - more and
    p.z < 1.3 + more
  return at, p
end

local function hiding()
  if cfg.steering_show_hands then S.eyes = false return end
  local was, p = S.eyes
  S.eyes, p = eyes()
  if was == S.eyes then return end
  S.at = -1e9  -- (at once)
  S.told = (S.told or 0) + 1
  if p and S.told <= 6 then
    vh.log(string.format("%s: the steering wheel: the camera is %.2f m to his right, %.2f ahead and %.2f up: %s", C.TAG,
      p.x, p.y, p.z, S.eyes and "first person, without his hands" or "his hands are there"))
  end
end

-- He shifts by hand: another gear than a moment ago, in the same car. (C.gearNow: the gear, and nil when the car shifts
-- by itself. In ViceUnleashed it is its own, in ViceSteering that of the mod beside it that has the gears.)
local function gears(now)
  if now - S.lookedAt < LOOK then return end
  S.lookedAt = now
  local off = type(cfg.steering_tune) == "table" and cfg.steering_tune.shift_hand == 0
  local _, v = C.seat()
  local g = not off and C.gearNow() or nil
  if g and S.gear and g ~= S.gear and v == S.gearCar then
    S.shift, S.was, S.into = now, S.gear, g
    S.at = -1e9  -- (at once)
  end
  S.gear, S.gearCar = g, v
end

function M.frame(now)
  if S.on then hiding() gears(now) end
  if (S.on or S.phoneAt) and phone(now) then return end
  if now - S.at < EVERY then return end
  S.at = now
  if not (cfg.mod_on and cfg.steering) or C.rival then return rest() end
  if not car() then return rest() end
  if not S.plugin and now - S.askedAt >= AGAIN and S.asked < 10 then
    S.askedAt, S.asked = now, S.asked + 1
    vh.emit(EV .. "hello", {})
    if S.asked == 10 then
      vh.log(C.TAG .. ": the steering wheel stays the game's: " .. C.TAG .. ".asi doesn't answer")
    end
  end
  S.on = true
  if S.phoneAt then  -- (270 is the game's own wheel, and it goes back to that quickly)
    local w = word(true, false)
    w.lock, w.grip, w.life, w.quickness = 270, 0, 0, 14
    w.calm, w.brisk, w.back, w.slide = 900, 900, 900, 900
    return vh.emit(EV .. "state", w)
  end
  -- (with a weapon out his arms are the game's: it aims with them, and they are seen)
  local gun = armed()
  local w = word(true, cfg.steering_hands and not gun and not old())
  w.hide = S.eyes and not gun and 1 or 0
  vh.emit(EV .. "state", w)
end

-- ---- the menu -------------------------------------------------------------------------------------------------------

-- What is wrong, if anything is
function M.trouble()
  if not S.plugin then return S.asked >= 10 and C.TAG .. ".asi isn't loaded" or nil end
  if S.plugin.wheel ~= "" then return "Not working: " .. S.plugin.wheel end
  if S.plugin.hands ~= "" then return "The hands don't work: " .. S.plugin.hands end
  if old() then return "The new hands are there after a restart of the game" end
end
function M.sum() return cfg.steering and cfg.steering_lock .. "°" or "Off" end

function M.rows()
  row.switch("steering", "Real steering wheel", "Turns as far as a real one. Off: the game's own")
  if not cfg.steering then return end
  local names, at = {}, 4
  for i, d in ipairs(LOCKS) do
    names[i] = d .. "°"
    if math.abs(d - cfg.steering_lock) < math.abs(LOCKS[at] - cfg.steering_lock) then at = i end
  end
  local new = row.pick("Lock to lock", names, at, "How far the wheel turns in all. A road car: 900")
  if new then SET.keep("steering_lock", LOCKS[new]) end
  row.switch("steering_show_hands", "Hands in first person", "Off: only the wheel is seen. From outside they stay")
end
M.pages = {steering = {title = "Steering wheel", up = "cars", draw = M.rows,
  status = function()
    local t = M.trouble()
    if t then return t, 0xFF6B5BFF end
  end}}

-- (for the tests)
function M.inside() return S end

return M
