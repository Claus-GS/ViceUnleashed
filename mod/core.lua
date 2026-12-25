-- The base both halves of the mod stand on. Whatever only one of them may do at a time, or both have to agree on, is
-- decided here and nowhere else:
--   * what the player is on: one check says car, motorbike, quad, bicycle or something else, and both halves go by it;
--   * who may turn the engine off: the key for a car, the kick for a motorbike or a quad, nobody for the rest;
--   * the one word to ViceUnleashed.asi in a frame: the speed cap, and every button the halves want kept from the game;
--   * the game's own screens: while one is up, or coming, nothing of the mod's is drawn;
--   * the pad, the phone, the clock and the screen's size, asked once a frame.
local SET = require("settings")
local keys = require("keys")
local cfg = SET.cfg

local C = {
  TAG = "ViceUnleashed", VERSION = SET.VERSION, PROTOCOL = 2, EV = "viceunleashed:",
  -- the plugin: nil still asked for, true there, false not there; what it said of itself; does it hide buttons
  plugin = nil, pluginInfo = nil, hooked = false, hellos = 0, helloAt = 0,
  paused = false, faded = false, shy = false, menuOpen = false, viceMenu = false, drew = false,
  nav = nil, navLook = nil, comboSince = nil, arrowHide = 0, sentHide = 0,
  aside = nil,      -- (the cars' half: standing in a shop or a garage)
  wheelie = false,  -- (the bikes' half: a wheelie or a stoppie is up)
  padUsedAt = nil,  -- when the controller was last in the player's hands
  hide = {},        -- by half: the buttons it wants kept from the game in this frame
  locked = false,   -- (the rally side: a stage has begun, or a recording: nothing works in it but driving, C.stage)
  menuDrain = nil,  -- the menu is shut, but the buttons that worked it are still down
  padKind = nil,    -- which pad it is, from the plugin: 1 Xbox, 2 PlayStation, 3 another
  staging = false,  -- (the rally side: a stage or a recording is on, from the way to its start to the finish)
  drive = nil,      -- the cars' half: the speed cap and the gear, for the plugin
  rev = 0,          -- goes up when a vehicle turns out to be of another kind than was thought
}
local TAG = C.TAG

local HAS = {
  draw = vh.has("draw.rect"), gradient = vh.has("draw.gradient"), layers = vh.has("layer_begin"),
  phone = vh.has("phone.is_open"), pad = vh.has("pad"), screen = vh.has("screen"), ui = vh.has("ui.window"),
  perf = vh.has("perf"), game_time = vh.has("game_time"),
  key_down = vh.has("key_down"), tint = vh.has("ui.push_color"),
  styled = vh.has("text_style") and vh.has("draw.text_styled"), block = vh.has("block_input"),
}
C.HAS = HAS

-- ---- natives -------------------------------------------------------------------------------------------------------

-- A native that may be missing on this game build or runner: three failures in a row stop it for this run (logged
-- once), never the mod.
local failures = {}
C.broken = {}
function C.try(name, ...)
  if C.broken[name] then return nil end
  local ok, r = pcall(vh.native, name, ...)
  if ok then failures[name] = nil return r end
  local n = (failures[name] or 0) + 1
  failures[name] = n
  if n == 1 then vh.log(TAG .. ": " .. name .. " failed: " .. tostring(r)) end
  if n >= 3 then
    C.broken[name] = true
    vh.log(TAG .. ": " .. name .. " is not used again this run")
  end
  return nil
end
-- A native whose failure only matters to the caller (clean-up, where it may be refused during a reload).
function C.call(name, ...)
  local ok, r = pcall(vh.native, name, ...)
  return ok, r
end
local try = C.try

-- ---- one question a frame ------------------------------------------------------------------------------------------

-- Outside a frame (a key, a timer) each is asked afresh.
local F = {on = false}
function C.pad()
  if not HAS.pad then return nil end
  if not F.on then return vh.pad() end
  if F.pad == nil then F.pad = vh.pad() or false end
  return F.pad or nil
end
function C.phoneOpen()
  if not HAS.phone then return false end
  if not F.on then return vh.phone.is_open() == true end
  if F.phone == nil then F.phone = vh.phone.is_open() == true end
  return F.phone
end
function C.gameTime()
  if not HAS.game_time then return nil end
  if not F.on then return vh.game_time() end
  if not F.gtAsked then F.gtAsked, F.gt = true, vh.game_time() end
  return F.gt
end
-- Who the player is, the vehicle he is using (nil: none) and whether he is at its wheel or its bars, and who is
function C.seat()
  if not (F.on and F.seated) then
    F.me = vh.native("PLAYER::PLAYER_PED_ID")
    F.car = F.me and vh.native("PED::GET_VEHICLE_PED_IS_USING", F.me, false) or nil
    F.at = F.car ~= nil and try("VEHICLE::GET_PED_IN_VEHICLE_SEAT", F.car, -1) or nil  -- (who is at its wheel)
    F.driving = F.car ~= nil and F.at == F.me
    F.seated = true
    C.me = F.me
  end
  return F.me, F.car, F.driving, F.at
end
function C.frameTime()
  if not F.on then return try("MISC::GET_FRAME_TIME") end
  if not F.ftAsked then F.ftAsked, F.ft = true, try("MISC::GET_FRAME_TIME") end
  return F.ft
end
function C.screen()
  if not F.on then return vh.screen() end
  if not F.swAsked then
    F.swAsked = true
    F.sw, F.sh = vh.screen()
  end
  return F.sw, F.sh
end

-- ---- notes ---------------------------------------------------------------------------------------------------------

-- One line at the top of the screen for a few seconds. The mod draws it itself: one of vh.notify's can't be taken
-- back, and stayed over a pause menu that came while it was up.
C.NOTE_MS = 4500
C.noteY = 0.05  -- (the rally side has it lower while its pace notes are at the top of the screen)
function C.note(text)
  if not HAS.draw then return vh.notify(text) end
  C.said = {text = text, at = vh.ticks()}
end
local noteStyle, noteSize
function C.drawNote(now)
  local n = C.said
  if not n then return end
  if now - n.at >= C.NOTE_MS then C.said = nil return end
  if C.shy or C.paused or C.faded then return end
  C.drew = true
  local size = 24 / 1080
  local x = C.menuOpen and C.menuRight and (1 + C.menuRight) / 2 or 0.5  -- (beside the open menu, not across it)
  if HAS.styled then
    if noteSize ~= size then
      noteSize = size
      noteStyle = vh.text_style({size = size, font = 1, color = 0xFFFFFFFF, align = 1, outline = size * 0.07,
        outline_color = 0x12061AFF}) or false
    end
    if noteStyle then return vh.draw.text_styled(n.text, x, C.noteY, 0, 0, noteStyle) end
  end
  vh.draw.text(n.text, x, C.noteY, size, 0xFFFFFFFF, 1, 1)
end

-- ---- what the player is on -----------------------------------------------------------------------------------------

local function set(list)
  local s = {}
  for n in list:gmatch("%S+") do s[n] = true end
  return s
end
-- The models' names, from ViceHook's spawn lists (GTA VI 1.0.2.1). One list for the whole mod: with two, a bike that
-- was missing from one of them was a bike to one mod and a car to the other, and got the kick and the key at once.
local BICYCLES = set("aphid bmx cruiser crusher eboost erode lombike nimbe scorcher tribike")
local MOTORBIKES = set([[akuma alvinov1 avarus bagger bati bati2 bf400 carbonrs chimera cliffhanger daemon daemon2
  defiler diablous diablous2 double enduro esskey faggio faggio2 faggio3 fcr fcr2 gargoyle hakuchou hakuchou2 hexer
  innovation lectro manchez manchez2 manchez3 nemesis nightblade nightblade2 pcj powersurge pulsebike ragno ratbike
  reever rrocket ruffian sanchez sanchez2 sanctus sfb1000 shinobi shotaro sovereign sovereign107 stryder thrust vader
  vindicator vortex wolfsbane zombiea zombieb]])
local QUADS = set("blast blazer blazer2 blazer3 blazer4 blazer5 verus")
-- boats, aircraft, trains and what else is no car and no bike: the mod leaves them alone
local OTHER = set([[mobilityscooter wheelchair
  cretacean fortune hemming inflatableflamingo inflatabletowring kayak marquis bombora dinghy lurepredator skivvy tao
  blade500 clarion nepa rhode speeder700gt squalo azure seashark sedna airgator seacab flatdeck pontoon calder dibnah
  seaenchantress shasa torlan yakuruna
  216cstreamer buzzard cargobob crake dodo duster duster2 dzy dzy200 dzy80 jet jet2 lazer mallard mammatus maverick
  nimbus polmav seasparrow shamal supervolito swift valkyrie volatus
  airmule freight freightcar freightgrain metromule metrotrain2 tankercar train traincar2]])
local CARS = {}
for list, names in pairs({[MOTORBIKES] = cfg.bike_models, [QUADS] = cfg.quad_models, [CARS] = cfg.car_models}) do
  for _, n in ipairs(names) do if type(n) == "string" then list[n:lower()] = true end end
end
-- (an aircraft the air camera is told of is no car either)
for _, list in ipairs({"extra_helicopters", "extra_planes"}) do
  for _, n in ipairs(type(cfg.air[list]) == "table" and cfg.air[list] or {}) do
    if type(n) == "string" then OTHER[n:lower()] = true end
  end
end
local SKIP = {}
for _, n in ipairs(cfg.skip_models) do if type(n) == "string" then SKIP[n:lower()] = true end end

local known  -- the vehicle asked about last: {car =, kind =, ...}

-- What a vehicle that no list names looks like, for the ones the game doesn't call a bike either. Doors or more than
-- two seats: a car. Neither: it may be a buggy or a motorbike nobody has listed yet. Then its wheels say: a car has a
-- front left and a front right one and no handlebars. SURE false: it could be either, and it is treated with care
-- (no key and no kick, so its engine is the game's) until the bikes' half has seen how it leans (C.learn).
local function lookOver(car)
  local model = try("ENTITY::GET_ENTITY_MODEL", car)
  local seats = model and try("VEHICLE::GET_VEHICLE_MODEL_NUMBER_OF_SEATS", model)
  local doors = try("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS", car)
  local boat = model and try("VEHICLE::IS_THIS_MODEL_A_BOAT", model) == true
  local train = model and not boat and try("VEHICLE::IS_THIS_MODEL_A_TRAIN", model) == true
  if boat or train then return "other", true, false, boat and "a boat" or "a train" end
  if type(seats) == "number" and seats > 2 then return "car", true, false, "its seats" end
  if type(doors) == "number" and doors > 0 then return "car", true, false, "its doors" end
  -- (a game that says neither: a car, as a vehicle nobody knows always was)
  if type(seats) ~= "number" and type(doors) ~= "number" then return "car", true, true, "nothing says otherwise" end
  local function bone(n)
    local i = try("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", car, vh.joaat(n))  -- (GTA VI takes the name's hash)
    return type(i) == "number" and i >= 0
  end
  if bone("wheel_lf") and bone("wheel_rf") and not bone("handlebars") then
    return "car", true, true, "its four wheels"
  end
  return "car", false, true, "not sure"
end

-- What the player is on: {car, name, kind, sure, look, how}. KIND: "car", "motorbike", "quad", "bicycle" or "other".
-- LOOK: it may still turn out to be a motorbike (the bikes' half watches how it leans).
function C.vehicle(car, me)
  if known and known.car == car and known.rev == C.rev then return known end
  local key = vh.model_key and vh.model_key(car)
  local name = key and vh.model_name and vh.model_name(key)
  local v = {car = car, name = name, rev = C.rev, sure = true, look = false, how = "by name"}
  local learnt = vh.store.get("bikes", {})
  if name and CARS[name] then v.kind = "car"
  elseif name and OTHER[name] then v.kind = "other"
  elseif name and QUADS[name] then v.kind = "quad"
  elseif name and BICYCLES[name] then v.kind = "bicycle"
  elseif name and MOTORBIKES[name] then v.kind = "motorbike"
  elseif try("PED::IS_PED_ON_ANY_BIKE", me) == true then v.kind, v.how = "motorbike", "the game says so"
  elseif name and type(learnt) == "table" and learnt[name] == true then v.kind, v.how = "motorbike", "by its lean"
  else v.kind, v.sure, v.look, v.how = lookOver(car) end
  v.skip = (name and SKIP[name] == true) or (not name and not cfg.unknown_models) or false
  if not v.sure and not v.skip then
    vh.log(string.format("%s: %s has no doors, two seats at most and no name on the mod's lists: a buggy or a " ..
      "motorbike. Its engine is left to the game. (bike_models or car_models in config.lua settles it)", TAG,
      name or "this vehicle"))
  end
  known = v
  return v
end

-- The bikes' half has seen that it is a motorbike after all (KEEP: kept for good). Both halves set it up anew.
function C.learn(car, name, keep)
  if name then
    MOTORBIKES[name] = true
    if keep then
      local found = vh.store.get("bikes", {})
      if type(found) ~= "table" then found = {} end
      found[name] = true
      vh.store.set("bikes", found)
    end
  end
  C.rev = C.rev + 1
  known = {car = car, name = name, kind = "motorbike", sure = true, look = false, rev = C.rev,
    how = keep and "by its lean" or "the game says so", skip = name and SKIP[name] == true or false}
end

function C.isBike(kind) return kind == "motorbike" or kind == "quad" end

-- Is it a bike, a quad or a bicycle, the last one asked about?
function C.onTwo() return known ~= nil and known.kind ~= "car" and known.kind ~= "other" end

-- What the player is on now, if the mod knows (for the menu's status line)
function C.nowOn(car) return known and known.car == car and known or nil end

-- What opens the menu, for a note: its key, or with none the pad's buttons (nil: nothing does).
function C.opener()
  if cfg.key_menu ~= "" and not (cfg.menu_combo and C.onPad()) then return cfg.key_menu end
  if not cfg.menu_combo then return nil end
  return C.buttons(table.concat(cfg.menu_combo, "+"))
end

-- A pad button's name as it is written on the pad in use, and a pair as the settings write it ("rb+rs")
function C.button(b)
  return (C.padKind == 1 or C.padKind == 3) and SET.XBOX_NAME[b] or SET.PAD_NAME[b] or b
end
function C.buttons(text)
  if text == "" then return "none" end
  return (text:gsub("%s", ""):gsub("[^+]+", C.button):gsub("%+", " + "))
end
-- Is the controller in his hands: touched in the last quarter of a minute?
function C.onPad() return C.pad() ~= nil and vh.ticks() - (C.padUsedAt or -1e9) <= 15000 end

-- ---- the engine ----------------------------------------------------------------------------------------------------

-- One gate to the engine's switch. Only one half may ever hold an engine off, by what the vehicle is: "key" a car's,
-- "kick" a motorbike's or a quad's. The same goes for turning one on: the key's hold of a car just started must not
-- run the bike he jumps on a second later. (A vehicle he has left is given back by whoever had it off.)
-- STARTER: not at once but the game's own start, its starter turning and heard.
-- Returns true if the game took the call, false if it didn't, nil if the vehicle is gone.
C.ENGINE = "VEHICLE::SET_VEHICLE_ENGINE_ON"
function C.engine(who, car, on, auto, starter)
  if known and known.car == car then
    local bike = C.isBike(known.kind)
    if (not known.sure and not on) or (who == "key") ~= (known.kind == "car") or (who == "kick") ~= bike then
      if not C.engineSaid then
        C.engineSaid = true
        vh.log(string.format("%s: the %s asked for the engine of %s (%s): refused", TAG, who, known.name or "?",
          known.kind))
      end
      return false
    end
  end
  local ok, exists = C.call("ENTITY::DOES_ENTITY_EXIST", car)
  if ok and not exists then return nil end
  -- (the vehicle, running or not, at once, and whether the game may not start it by itself)
  return (pcall(vh.native, C.ENGINE, car, on, not starter, not auto))
end

-- The kick, as the cars' half sees it (the gears are the same on a bike): the bikes' half fills these in.
function C.kickWaiting() return false end  -- (car) is this bike's engine off until it is kicked over?
function C.kickAgain() return false end    -- (car, now) a bike stalled: has it to be kicked over again?
function C.keyWaiting() return false end   -- (car) is this car's engine off until its key is turned?
function C.placed() end                    -- (car) the rally side has just put it somewhere else, standing
-- Is the mod keeping this engine off, and what starts it: "kick", "key", or nil (it runs, or it is the game's)
function C.engineOff(car)
  return C.kickWaiting(car) and "kick" or C.keyWaiting(car) and "key" or nil
end

-- ---- the plugin ----------------------------------------------------------------------------------------------------

C.lead, C.leadWith = 0, 0  -- (R1 at the wheel: leadTick)
local MENU_HIDE = 0
local MENU_BUTTONS = {"up", "down", "left", "right", "a", "b", "x", "y"}
for _, b in ipairs(MENU_BUTTONS) do
  MENU_HIDE = MENU_HIDE | (1 << SET.SDL_BUTTON[b])
end
-- The buttons the game gets back while one of its own menus on the D-pad's arrows is up
local NAV_FREE = (1 << SET.SDL_BUTTON.lb) | (1 << SET.SDL_BUTTON.rb) | (1 << SET.SDL_BUTTON.rs)

function C.bit(button)
  local n = SET.SDL_BUTTON[button or ""]
  return n and (1 << n) or 0
end

local function hello(now)
  -- the plugin answers a hello; ask every 2 s for half a minute, as either side may start first
  if C.plugin ~= nil or now - C.helloAt <= 2000 then return end
  C.hellos, C.helloAt = C.hellos + 1, now
  vh.emit(C.EV .. "hello", {})
  if C.hellos >= 15 then
    C.plugin = false
    vh.log(TAG .. ": ViceUnleashed.asi didn't answer: no rev limiter, no drift camera, no in-car view, and the " ..
      "mod's buttons still do their usual job too. Is it in the mods folder next to ViceHook.dll?")
  end
end

-- R1 at the wheel fires the weapon that is out, and with none out the driver raises his middle finger, at the press.
-- The mod's pairs begin with R1, so each of them came with the finger (claus, Dec 25). So with no weapon out the
-- plugin holds a fresh press of R1 back ("lead": its bit). With another button of one of the pairs ("mates") it is the
-- pair's, and the game never gets it. Let go by itself, or held on, it is the game's after all: the finger, a moment
-- later. With a weapon out, or when the game doesn't say, R1 is the game's at once: a shot mustn't wait. So it is on
-- foot, as a passenger, in a boat and in an aircraft, and with an arrow of the game's hold menus down (Quick Navigation
-- uses R1).
local LEAD = {at = -1e9, armed = true, BUTTON = "rb", LOOK_MS = 200}
-- The weapon in his hand as the game says it three ways (at the wheel it may say only one of them): its name, the bare
-- hands' name, whether it is holstered, whether there is a weapon object in the hand; and OUT, the weapon that is out
-- (nil: none). A weapon object in the hand is a weapon out, whatever "holstered" says: at the wheel the game says
-- "holstered" of a pistol held out in plain view (recorded Dec 20).
function C.weapon(me)
  local function hash(h) return math.type(h) == "integer" and h & 0xFFFFFFFF or 0 end
  local bare = hash(try("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", me))
  if bare == 0 then bare = hash(vh.joaat("WEAPON_UNARMED")) end
  local held = hash(try("WEAPON::_GET_PED_CURRENT_HELD_WEAPON", me))
  local holstered = try("WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED", me)
  local thing = try("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", me, 0)
  thing = thing ~= nil and thing ~= 0 and thing ~= false
  local named = held ~= 0 and held ~= bare
  local out = (named and (thing or holstered ~= true) and held) or (thing and holstered == false and 1) or nil
  return out, held, bare, holstered, thing
end
-- the other buttons of the pairs that have R1 in them and work now, as bits
local function leadMates()
  local bits = 0
  local function add(combo)
    local has, rest = false, 0
    for _, b in ipairs(combo or {}) do
      if b == LEAD.BUTTON then has = true else rest = rest | C.bit(b) end
    end
    if has then bits = bits | rest end
  end
  add(cfg.menu_combo)
  if C.locked then
    if LEAD.text ~= cfg.rally_pad_reset then
      LEAD.text, LEAD.reset = cfg.rally_pad_reset, {}
      for b in LEAD.text:gmatch("[^+%s]+") do LEAD.reset[#LEAD.reset + 1] = b end
    end
    add(LEAD.reset)
  else
    add(cfg.view_combo)
    add(cfg.toggle_combo)
  end
  return bits
end
local function leadTick(now)
  local pad = C.plugin == true and cfg.mod_on and not (C.rival or C.paused) and C.pad() or nil
  local me, car, driving
  if pad then me, car, driving = C.seat() end
  local on = driving and C.nowOn(car)
  if not on or on.kind == "other" then
    C.lead, C.leadWith, LEAD.at = 0, 0, -1e9
    return
  end
  -- (R1 down: as it was at the press, so that a press once held back is seen through)
  if pad[LEAD.BUTTON] == true then return end
  if now - LEAD.at >= LEAD.LOOK_MS then
    LEAD.at = now
    local out, _, _, holstered = C.weapon(me)
    local player = try("PLAYER::GET_PLAYER_INDEX")
    LEAD.armed = out ~= nil or holstered == nil or
      (player ~= nil and try("PLAYER::IS_PLAYER_FREE_AIMING", player) == true)
  end
  C.lead, C.leadWith = 0, 0
  if LEAD.armed or C.nav or C.elsewhere() then return end
  local mates = leadMates()
  if mates ~= 0 then C.lead, C.leadWith = C.bit(LEAD.BUTTON), mates end
end

-- Once a frame, after both halves: every button either of them wants kept from the game, the open menu's and an
-- arrow of the mod's, with the cars' speed cap, in one message. At every change and five times a second; when it
-- stops (the game paused, the mod off or failed) the plugin gives everything back after 0.4 s.
local sent = {cap = 0, hide = 0, gear = 0, native = 0, wait = 0, with = 0, lead = 0, mates = 0, at = 0}
local function tell(now)
  if C.plugin == false then return end
  leadTick(now)
  local d = not C.paused and C.drive or nil
  local hide = 0
  if not C.paused then
    for _, m in pairs(C.hide) do hide = hide | m end
    if C.nav then hide = hide & ~NAV_FREE end
    if C.menuOpen or C.menuDrain then hide = hide | MENU_HIDE end
    if C.capHide then hide = hide | C.capHide end  -- (a row of the menu waits for a button: buttons.lua)
    hide = hide | C.arrowHide
  end
  local cap, gear, native = d and d.cap or 0, d and d.gear or 0, d and d.native or 0
  local wait = not C.paused and C.arrowWait or 0
  local with = wait ~= 0 and C.arrowWith or 0
  local same = math.abs(cap - sent.cap) <= 0.01 and hide == sent.hide and gear == sent.gear and
    native == sent.native and wait == sent.wait and with == sent.with and
    C.lead == sent.lead and C.leadWith == sent.mates
  if not same or ((d or hide ~= 0 or wait ~= 0 or C.lead ~= 0) and now - sent.at >= 200) then
    vh.emit(C.EV .. "state", {cap = cap + 0.0, hide = hide, gear = gear, native = native, wait = wait, with = with,
      lead = C.lead, mates = C.leadWith})
    sent.cap, sent.hide, sent.gear, sent.native, sent.at = cap, hide, gear, native, now
    sent.wait, sent.with, sent.lead, sent.mates = wait, with, C.lead, C.leadWith
    C.sentHide = hide
  end
end

-- What the plugin is told of the screen: whether anything of the mod's was drawn in this frame, at every change and
-- a few times a second while something is. While it was, it holds a press of the pause or the map back until the
-- picture is gone.
local toldShown, toldAt = 0, 0
local function shownSay(now)
  C.drewLast = C.drew
  if C.plugin ~= true then return end
  local on = C.drew and 1 or 0
  if on ~= toldShown or (on == 1 and now - toldAt >= 150) then
    vh.emit(C.EV .. "shown", {on = on})
    toldShown, toldAt = on, now
  end
end

-- ---- the game's own screens ----------------------------------------------------------------------------------------

-- Nothing of the mod's lies over the game's own screens and menus. There are two kinds.
--
-- The pause menu and the map hold the game's scripts, and ViceHook runs its mods from one of them: no frame of the
-- mod's runs while such a screen is up, and ViceHook goes on showing the last picture the mod drew. So the picture
-- has to be gone before the screen comes. Options opens the pause menu and Share (or the touchpad) the map: from the
-- frame one of them is seen down the menu is shut and nothing is drawn, until MS after it was last down (no screen
-- came after all) or until frames that stopped for GAP come again (one did). The plugin makes it certain: it holds
-- such a press back from the game until the picture is gone, a frame or two, and says so ("hold").
-- Escape counts as well, but in the mod's menu, where it goes back a page.
local SHY = {MS = 2000, GAP = 400, BUTTONS = {"start", "back"}, KEY = "ESCAPE",
  -- the same on the keyboard, in a runner's own bindings: V is the map, the arrows and E the hold menus. Asked for
  -- only while something of the mod's is on the screen, and never a key the mod uses itself
  KEYS = {"V"}, ARROW_KEYS = {"DOWN", "LEFT", "RIGHT", "E"}, HELD = 200, TAIL = 400}
local function anyKey(names)
  if not HAS.key_down or C.menuOpen or not (C.drewLast or C.shy) then return false end
  for _, k in ipairs(names) do
    if not keys.mine(k) then
      local good, down = pcall(vh.key_down, k)
      if good and down == true then return true end
    end
  end
  return false
end
-- An arrow key held: off the screen for as long, and after more than a tap a moment longer, while the game's menu
-- closes. Only on two wheels: E is a car's horn, and a driver on the keyboard would lose the gears at each toot.
local function keysHeld(now)
  if C.onTwo() and anyKey(SHY.ARROW_KEYS) then
    SHY.keyAt = SHY.keyAt or now
    if now - SHY.keyAt >= SHY.HELD then SHY.keyTill = now + SHY.TAIL end
    return true
  end
  SHY.keyAt = nil
  return SHY.keyTill ~= nil and now < SHY.keyTill
end
-- The D-pad's arrows held down, right and left are the game's Quick Navigation, vehicle menu and partner menu. The
-- game runs on under those: nothing is drawn from the frame an arrow goes down, for as long as the game is getting
-- it, and after it for as long again as it was held, TAIL at most, while the game's menu closes.
-- An arrow is the game's unless the mod has it: it is kept from the game already (the mod's menu is open, L1 is held
-- with it for the spawn point, it is a shift button), or the menu's combo takes it within GRACE of its going down.
-- An arrow the mod has had stays kept from the game until it is let go: handed over held down, up came its menu.
-- D-pad up is the game's phone and no hold menu: it is looked at only as the arrow of the menu's combo, nothing is
-- hidden for it, and with the phone out it is the phone's.
local HOLD = {ARROWS = {"down", "left", "right"}, WITH_UP = {"down", "left", "right", "up"}, TAIL = 500, GRACE = 350,
  TAP = 250, st = {}}

-- Is every button of the menu's combo down but SKIP, one of its arrows?
local function comboRest(pad, skip)
  local combo, n, has = cfg.menu_combo, 0, false
  if not combo then return false end
  for _, b in ipairs(combo) do
    if b == skip then has = true
    elseif pad[b] ~= true then return false
    else n = n + 1 end
  end
  return has and n > 0
end
local function holdArrows()
  for _, b in ipairs(cfg.menu_combo or {}) do if b == "up" then return HOLD.WITH_UP end end
  return HOLD.ARROWS
end
-- With D-pad up in the combo: its bit and the bits of the combo's other buttons. The plugin holds a fresh press of it
-- back from the game for a moment (0.15 s), to see whether the rest of the combo comes with it: pressed together, the
-- arrow is often the first by a hair, and the phone was out before R1 was down.
local function upWait()
  local up, with = 0, 0
  for _, b in ipairs(cfg.menu_combo or {}) do
    local bit = C.bit(b) or 0
    if b == "up" then up = bit
    elseif bit == 0 then return 0, 0  -- (a trigger: no button of the pad's that the plugin could look at)
    else with = with | bit end
  end
  if with == 0 then return 0, 0 end
  return up, with
end
local function holdTail(now, seen)
  local till = now + math.min(HOLD.TAIL, now - seen)
  if not HOLD.till or till > HOLD.till then HOLD.till = till end
end
-- (with the phone, ViceMenu or a shop up the arrows work those: nothing is hidden for them, nothing taken)
function C.elsewhere() return C.viceMenu == true or C.aside ~= nil or C.phoneOpen() end

-- True while the mod is to keep off the screen for one of the arrows' menus. STALE: the mod wasn't run for a while,
-- so what it knew of the arrows is old.
local function holdTick(now, pad, stale)
  if C.paused or not pad then
    if next(HOLD.st) then HOLD.st = {} end
    C.arrowHide, C.arrowWait, HOLD.till = 0, 0, nil
    return false
  end
  if stale and next(HOLD.st) then HOLD.st = {} end
  local kept = (stale or C.plugin ~= true) and 0 or C.sentHide
  local other  -- (nil: not asked yet)
  local hide, held, game, had = 0, false, false, 0
  local arrows = holdArrows()
  if arrows == HOLD.ARROWS then HOLD.st.up = nil end
  for _, name in ipairs(HOLD.ARROWS) do
    local st = HOLD.st[name]
    if st and not st.mine and pad[name] == true then had = had + 1 end
  end
  for _, name in ipairs(arrows) do
    local bit = C.bit(name)
    local st = HOLD.st[name]
    if pad[name] == true then
      if other == nil then other = C.elsewhere() end
      -- (without the plugin nothing keeps it from the game: a tap works the mod's menu, held it is the game's)
      if st and st.mine and C.plugin ~= true and C.menuOpen and now - st.at > HOLD.TAP and
         not comboRest(pad, name) then st.mine = false end
      local others = had - ((st and not st.mine and name ~= "up") and 1 or 0)
      if not st then
        st = {at = now, mine = C.menuOpen or kept & bit ~= 0}
        HOLD.st[name] = st
      end
      if not st.mine and (kept & bit ~= 0 or
         (others == 0 and not other and now - st.at <= HOLD.GRACE and comboRest(pad, name))) then
        st.mine = true
        if st.seen then holdTail(now, st.seen) end
        st.seen = nil
      end
      if st.mine then
        hide = hide | bit
      elseif name ~= "up" then
        game = true
        if not other then
          st.seen = st.seen or now
          held = true
        end
      end
    elseif st then
      if st.seen then holdTail(now, st.seen) end
      HOLD.st[name] = nil
    end
  end
  -- the combo's arrow is kept from the game before it is pressed (not with an arrow of the game's held)
  if not (game or other or C.menuOpen) then
    for _, name in ipairs(arrows) do
      if not HOLD.st[name] and comboRest(pad, name) then
        if other == nil then other = C.elsewhere() end
        if other then break end
        hide = hide | C.bit(name)
      end
    end
  end
  C.arrowHide = hide
  -- (not where the arrow is somebody else's: the phone, a shop, another menu, the game's hold menus)
  C.arrowWait = 0
  if C.plugin == true and arrows == HOLD.WITH_UP and not (game or C.menuOpen) then
    if other == nil then other = C.elsewhere() end
    if not other then C.arrowWait, C.arrowWith = upWait() end
  end
  if held then return true end
  if HOLD.till and now < HOLD.till then return true end
  HOLD.till = nil
  return false
end

local function shyTick(now, pad)
  local gap = C.frameAt and now - C.frameAt or 0
  C.stale = gap > SHY.GAP  -- (the mod wasn't run for a while)
  C.frameAt = now
  local hold = holdTick(now, pad, gap > SHY.GAP)
  hold = keysHeld(now) or hold
  local down = C.shyAsk == true  -- (a press the plugin holds back)
  C.shyAsk = nil
  if pad then for _, b in ipairs(SHY.BUTTONS) do down = down or pad[b] == true end end
  if SHY.KEY and HAS.key_down then
    local ok, esc = pcall(vh.key_down, SHY.KEY)
    if not ok then SHY.KEY = nil end  -- (a ViceHook that doesn't know the key's name)
    esc = ok and esc == true
    -- (a press that began in the mod's menu is that menu's until the key is let go)
    if not esc then SHY.escMenu = false elseif C.menuOpen then SHY.escMenu = true end
    down = down or (esc and not SHY.escMenu)
  end
  down = down or anyKey(SHY.KEYS)
  if gap > SHY.GAP then
    if C.drewLast and (SHY.late or 0) < 5 then
      SHY.late = (SHY.late or 0) + 1
      vh.log(string.format("%s: no frames for %.1f s (the pause menu, the map, or the game out of view) with the " ..
        "mod's picture still up as that came", TAG, gap / 1000))
    end
    SHY.till, SHY.wait = nil, down
  end
  -- (the press that closed the screen, still down: it counts for nothing until it is let go)
  if SHY.wait then
    if down then return hold end
    SHY.wait = false
  end
  if down then SHY.till = now + SHY.MS
  elseif SHY.till and now >= SHY.till then SHY.till = nil end
  return SHY.till ~= nil or hold
end

-- Whose L1, R1 and R3 are while an arrow is held. The game's Quick Navigation uses all three, so as long as an arrow
-- is held they are the game's: no clutch, no spawn point, no look. L1 held before the arrow stays the mod's (the
-- clutch isn't let out by a tap on an arrow; with the down arrow it is the spawn point), and then only the looks are
-- blocked, by the left and right arrows.
local navFree
local function navTick(pad)
  if C.menuOpen then pad = nil end
  local down = pad ~= nil and pad.down == true
  local side = pad ~= nil and (pad.left == true or pad.right == true)
  if not (down or side) then navFree = nil
  elseif navFree == nil then navFree = pad.lb ~= true end
  C.nav = navFree == true or nil
  C.navLook = C.nav or side or nil
end
local NAV_KEYS = {lb = true, rb = true, rs = true}
function C.navKey(button) return C.nav == true and NAV_KEYS[button] == true end

-- The game's clock stops while it is paused. Trusted once it has been seen to move.
local gtWas, gtAt, gtMoves = nil, 0, 0
local function pausedNow(now)
  local gt = C.gameTime()
  if type(gt) ~= "number" then return false end
  if gt ~= gtWas then
    if gtWas then gtMoves = math.min(gtMoves + 1, 10) end
    gtWas, gtAt = gt, now
  end
  return gtMoves >= 3 and now - gtAt > 150
end

-- ---- the frame -----------------------------------------------------------------------------------------------------

-- Is the controller in the player's hands: a button down, a trigger pressed or a stick moved?
local AXES = {"lx", "ly", "rx", "ry", "lt", "rt"}
local function touched(pad)
  if (pad.buttons or 0) ~= 0 then return true end
  for b in pairs(SET.PAD_READ) do if pad[b] == true then return true end end
  for _, a in ipairs(AXES) do
    local v = pad[a]
    if type(v) == "number" and math.abs(v) > 0.3 then return true end
  end
  return false
end
C.touched = touched

function C.begin(now)
  F.on, F.pad, F.phone, F.gtAsked, F.swAsked = true, nil, nil, false, false
  F.seated, F.ftAsked = false, false
  C.lookForOld(now)
  C.drew, C.drive, C.now = false, nil, now
  for k in pairs(C.hide) do C.hide[k] = nil end
  local pad = C.pad()
  if pad and now - (C.padUsedAt or -1e9) >= 250 and touched(pad) then C.padUsedAt = now end
  C.shy = shyTick(now, pad)
  navTick(pad)
  C.paused = pausedNow(now)
  if not C.paused then hello(now) end
  if cfg.mod_on and now - (C.fadeAt or -1e9) >= 150 then
    C.fadeAt = now
    C.faded = try("CAM::IS_SCREEN_FADED_OUT") == true
  end
end
function C.finish(now)
  tell(now)
  shownSay(now)
  F.on = false
end

-- ---- other mods' menus --------------------------------------------------------------------------------------------

-- Circle and Square in one mod's menu shifted another mod's gears. So a mod says as its menu opens and closes
-- ("menu_opened", "menu_closed", with its name BY), and the others keep their hands still in between: this one does
-- both. Its own has closed only once the buttons that worked it are up: the press that shut it is nobody else's, nor
-- the game's (C.menuDrain). Two rules every one of these mods goes by: a mod whose menu is still open says so again
-- when it hears another's "menu_closed" or that a mod was loaded, so any "closed" ends them all but those; and
-- ViceMenu alone doesn't say it again, so with ViceMenu open this mod's "closed" waits for ViceMenu's.
local MENUS = {open = {}, told = false, owed = false}
local ME = "viceunleashed"
local function menuSay(open) pcall(vh.emit, open and "menu_opened" or "menu_closed", {by = ME}) end
-- Once a frame, after the menu. FORCE: the mod is going, whatever is held.
function C.menuTold(force)
  if C.menuOpen then C.menuDrain = true
  elseif C.menuDrain then
    local pad, down = not force and C.pad() or nil, false
    if pad and not (C.paused or C.shy) then
      for _, b in ipairs(MENU_BUTTONS) do down = down or pad[b] == true end
    end
    C.menuDrain = down or nil
  end
  local open = C.menuOpen or C.menuDrain == true
  if MENUS.told == open then return end
  MENUS.told, MENUS.owed = open, false
  pcall(vh.emit, C.EV .. "menu", {open = open})
  if open or not MENUS.open.ViceMenu then menuSay(open) else MENUS.owed = true end
end
local function menuHeard(v, open)
  local by = type(v) == "table" and type(v.by) == "string" and v.by or "ViceMenu"
  if by == ME then return end
  if open then
    MENUS.open[by] = true
  else
    MENUS.open = by ~= "ViceMenu" and MENUS.open.ViceMenu and {ViceMenu = true} or {}
  end
  C.viceMenu = next(MENUS.open) ~= nil
  if open then return end
  if MENUS.told then
    menuSay(true)
  elseif MENUS.owed and not MENUS.open.ViceMenu then
    MENUS.owed = false
    menuSay(false)
  end
end
vh.on("menu_opened", function(_, v) menuHeard(v, true) end)
vh.on("menu_closed", function(_, v) menuHeard(v, false) end)
-- (Vice Rally by itself leaves its "menu_closed" out while it takes another's menu for open; this one it always says)
vh.on("vicerally:menu", function(_, v)
  if type(v) ~= "table" or v.open ~= false then return end
  MENUS.open["vice-rally"] = nil
  C.viceMenu = next(MENUS.open) ~= nil
end)
vh.on("mod_loaded", function() if MENUS.told then menuSay(true) end end)

vh.on(C.EV .. "hold", function() C.shyAsk = true end)
vh.on(C.EV .. "plugin", function(_, v)
  local info = type(v) == "table" and v or {}
  local first, was = C.plugin ~= true, C.hooked
  C.plugin, C.pluginInfo, C.hooked = true, info, info.hooked == true
  C.padKind = tonumber(info.pad) or C.padKind
  -- (a stand-in for ViceHook, VISE's, may lack some of its drawing, which vh.has can't tell: plain drawing then)
  if info.gradient == false then HAS.gradient = false end
  if info.styled == false then HAS.styled = false end
  if first then
    vh.log(TAG .. ": ViceUnleashed.asi" .. (type(info.build) == "string" and " " .. info.build or "") .. " is there")
    if (tonumber(info.version) or 1) < C.PROTOCOL then
      vh.log(TAG .. ": ViceUnleashed.asi is older than these scripts: copy in the one from the same zip")
    end
  end
  if info.family == true and not C.leftover then
    C.leftover = true
    vh.log(TAG .. ": ViceShift.asi or ViceThrottle.asi is still in the mods folder, so the shift buttons also do " ..
      "what they do in the game. Take it out and start the game again")
    if not C.rival then C.note("Take ViceShift.asi and ViceThrottle.asi out of the mods folder") end
  end
  if C.hooked ~= was and (C.hookSaid or 0) < 6 then
    C.hookSaid = (C.hookSaid or 0) + 1
    vh.log(TAG .. (C.hooked and ": the mod's buttons are kept from the game" or
      ": the mod's buttons aren't kept from the game any more (ViceUnleashed.asi's own line says why)"))
  end
  for _, f in ipairs(C.onPlugin) do f(first) end
end)
C.onPlugin = {}  -- told when the plugin says hello: (is it the first time)

-- ---- the mods this one is made of ----------------------------------------------------------------------------------

-- Vice Shift, Vice Wheelie and Vice Bike move the same cars and bikes and use the same buttons. While one of them
-- runs, this mod does nothing at all, so there are never two of them at one engine; the player is told which.
local OLD = "Vice Throttle"  -- (this mod's own name up to 0.2.1)
local RIVALS = {["vicethrottle:"] = OLD, ["viceshift:"] = "Vice Shift", ["vicewheelie:"] = "Vice Wheelie",
  ["vicebike:"] = "Vice Bike"}
-- (what their scripts say, not their plugins: ViceShift.asi or ViceThrottle.asi left behind without its script only
-- keeps this mod's plugin off the shift buttons, which the plugin finds out itself: C.leftover)
local RIVAL_WORDS = {["vicethrottle:"] = {"hello", "state", "shown"},
  ["viceshift:"] = {"hello", "state", "shown"}, ["vicewheelie:"] = {"hello", "state", "shown"},
  ["vicebike:"] = {"hello", "alive", "state"}}
function C.oldSaid() C.note(TAG .. " is off: take " .. OLD .. " out, that is its old version") end
local function oldThere()
  if C.rival then return end
  C.rival, C.old = OLD, true
  vh.log(TAG .. ": " .. OLD .. " is installed too. That is this mod's old name: " .. TAG .. " stays off until it is " ..
    "taken out (install.bat -RemoveMod vice-throttle) and the game is started again")
  C.oldSaid()
end
-- (on foot it may say nothing at all for a long time, so the list of running mods is looked at as well: every two
-- seconds of the first minute, whichever of the two was loaded first)
local looks, lookAt = 0, -1e9
function C.lookForOld(now)
  if looks >= 30 or now - lookAt < 2000 then return end
  looks, lookAt = looks + 1, now
  local ok, list = pcall(vh.imports)
  if ok and type(list) == "table" and list["vice-throttle"] then oldThere() end
end
for prefix, words in pairs(RIVAL_WORDS) do
  for _, word in ipairs(words) do
    vh.on(prefix .. word, function()
      if C.rival then return end
      if RIVALS[prefix] == OLD then return oldThere() end
      C.rival = RIVALS[prefix]
      vh.log(TAG .. ": " .. C.rival .. " is installed too. ViceUnleashed has it built in and stands aside until " ..
        "it is taken out (install.bat -RemoveMod) and the game is started again")
      C.note(TAG .. " is off: take " .. C.rival .. " out first, it is built in")
    end)
  end
end
-- Vice Rally by itself touches no engine and no camera, so it is no rival; but it is built in here as well, and two
-- clocks for one stage are one too many. Said once.
for _, word in ipairs({"state", "menu"}) do
  vh.on("vicerally:" .. word, function()
    if C.rallyTwice then return end
    C.rallyTwice = true
    vh.log(TAG .. ": Vice Rally is installed too. It is built in here: take it out (install.bat -RemoveMod vice-rally)")
    C.note("Vice Rally is built into " .. TAG .. ": take the separate one out")
  end)
end

-- The same for a separate Vice Flight: with two of them the camera would be re-framed twice, so the one in here rests.
for _, word in ipairs({"hello", "state"}) do
  vh.on("viceflight:" .. word, function()
    if C.flightTwice then return end
    C.flightTwice = true
    vh.log(TAG .. ": Vice Flight is installed too. It is built in here, and rests until the other is taken out " ..
      "(install.bat -RemoveMod vice-flight) and the game is started again")
    C.note("Vice Flight is built into " .. TAG .. ": take the separate one out")
  end)
end

C.helloAt = vh.ticks()
C.loadedAt = C.helloAt
vh.emit(C.EV .. "hello", {})
-- ViceHook sets its screen hooks up at a mod's first question about the phone, and that takes about half a second.
-- Asked here it falls in the game's loading and not in the first seconds of a drive.
if HAS.phone and cfg.mod_on then pcall(vh.phone.is_open) end
if SET.trouble then C.note(SET.trouble) end

return C
