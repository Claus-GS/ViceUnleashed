-- The menu's Buttons page and the keyboard's keys under it: press a row, then the new button or key.
--
-- P.on is the setting whose row waits, WAIT ms at most; then all is as it was. What is taken is kept like any value of
-- the menu's and works at once (apply). While a row waits the other rows can't be stood on (they are drawn as words),
-- so the arrows and Cross work nothing in the menu; Circle is a button like the others and doesn't leave the page; the
-- menu's own pair doesn't close it; the game gets none of the buttons until they are let go (C.capHide: L1, R1, L3 and
-- R3, beside those the open menu keeps from it anyway); and the keys that are bound do nothing (keys.hears).
--
-- Not every button can be taken, for each has its work in the game. Cross is the handbrake. Triangle gets out of the
-- car, so it is the one that says "none" here (Delete on the keyboard). The arrows are the phone and the game's hold
-- menus: only as the last of a pair, where the plugin keeps them from the game. A shift button isn't part of a pair,
-- nor is a button two quick buttons would both be pressed with. One that is refused is told why, and the row goes on
-- waiting. Shift up, shift down and the clutch change places when one is given another's button.
local C = require("core")
local SET = require("settings")
local keys = require("keys")
local cfg, HAS = SET.cfg, C.HAS
local TAG = C.TAG

local B = {on = nil, WAIT = 8000, SAID = 6000}
local row, apply  -- (B.pages is given them)

local PADS = {{"pad_up", "Shift up"}, {"pad_down", "Shift down"}, {"pad_clutch", "Clutch"},
  {"pad_menu", "This menu", true}, {"pad_view", "In-car view", true}, {"pad_toggle", "Automatic/manual", true}}
local KEYS = {{"key_up", "Shift up"}, {"key_down", "Shift down"}, {"key_clutch", "Clutch"}, {"key_menu", "This menu"},
  {"key_view", "In-car view"}, {"key_toggle", "Automatic/manual"}, {"key_ignition", "Start the engine"},
  {"key_lean_back", "Bike: lean back"}, {"key_lean_forward", "Bike: lean forward"}, {"key_hop", "Bike: hop"}}
local NAME, ALL = {}, {}
for _, list in ipairs({PADS, KEYS}) do
  for _, r in ipairs(list) do NAME[r[1]], ALL[#ALL + 1] = r[2], r[1] end
end
local SWAP = {pad_up = "pad", pad_down = "pad", pad_clutch = "pad",
  key_up = "key", key_down = "key", key_clutch = "key"}
local ARROW = {up = true, down = true, left = true, right = true}
local ORDER = {"lb", "rb", "ls", "rs", "x", "b", "y", "a", "left", "right", "up", "down"}
local HIDE = C.bit("lb") | C.bit("rb") | C.bit("ls") | C.bit("rs")
-- keys with work of their own: the menu's (it moves by them), VODKA's, ViceMenu's, ViceHook's, and driving
local MENU_KEY = {UP = true, DOWN = true, LEFT = true, RIGHT = true}
local VODKA_KEY = {F5 = true, F6 = true, F7 = true, F8 = true, F9 = true, F10 = true}
local HOOK_KEY = {F4 = true, INSERT = true, ["0xC0"] = true}
local GAME_KEY = {W = true, A = true, S = true, D = true, SPACE = true}
local KEY_NAME = {["0x10"] = "SHIFT", ["0x11"] = "CTRL", ["0x12"] = "ALT", ["0xA0"] = "LEFT SHIFT",
  ["0xA1"] = "RIGHT SHIFT", ["0xA2"] = "LEFT CTRL", ["0xA3"] = "RIGHT CTRL", ["0xA4"] = "LEFT ALT",
  ["0xA5"] = "RIGHT ALT"}

local function lower(s) return s:sub(1, 1):lower() .. s:sub(2) end
function B.says(key)
  local v = cfg[key]
  if key:sub(1, 4) == "pad_" then
    local off = key == "pad_view" and not cfg.view_combo or key == "pad_toggle" and not cfg.toggle_combo
    return C.buttons(v) .. (v ~= "" and off and " (off)" or "")
  end
  return v == "" and "none" or KEY_NAME[v] or v
end
-- A line at the page's foot for a while, in the tip's place (another mod's name in it may be long: cut to fit)
local function tell(text, now)
  if #text > 50 then text = text:sub(1, 47) .. "..." end
  B.said, B.saidAt = text, now
end

local hearing = false
local function start(key, now, onKeys, pair)
  B.on, B.at, B.keys, B.pair, B.first, B.was, B.typed, B.said = key, now, onKeys, pair, nil, nil, nil, nil
  keys.hears = onKeys == true
  if onKeys and not hearing then  -- (asked for the first time a key is changed: vh.on_key can't be taken off again)
    hearing = true
    vh.on_key(function(name, down)
      if down and B.on and B.keys then B.typed = B.typed or name end
    end)
  end
end
-- EAT: the frame it ended in, whose Circle, Cross or Escape is still not the menu's
function B.stop(now)
  if not B.on then return end
  B.on, B.eat, B.first, B.was, B.typed = nil, now, nil, nil, nil
  keys.hears = false
end
-- Is the menu's own work with the buttons to wait: a row waits, or got its button in this frame?
function B.waits(now) return B.on ~= nil or B.eat == now end

-- Why KEY's can't be LAST alone (FIRST nil), FIRST held and LAST pressed, or a pair that begins with FIRST (LAST
-- nil). nil: it can.
local function why(key, first, last)
  if first == "a" or last == "a" then return C.button("a") .. " is the handbrake" end
  if not first then return ARROW[last] and "The arrows open the game's own menus" or nil end
  if ARROW[first] then return "Two arrows can't be held together" end
  for _, b in ipairs({first, last}) do
    if b == cfg.pad_up or b == cfg.pad_down then return C.button(b) .. " shifts" end
    if cfg.clutch and b == cfg.pad_clutch and (b == first or key == "pad_menu") then
      return C.button(b) .. " is the clutch"
    end
  end
  if not last then return nil end
  if cfg.spawn_point and first == "lb" and (last == "up" or last == "down") then
    return "L1 with that arrow is the spawn point's"
  end
  local reset = {}
  for b in cfg.rally_pad_reset:gmatch("[^+%s]+") do reset[#reset + 1] = b end
  if #reset >= 2 and SET.pairInPair({first, last}, reset) then return "That pair is for rally stages" end
  -- (the same as settings.lua says of config.lua's: the whole pair, the button pressed of the two quick ones, the
  -- menu's arrow)
  for _, q in ipairs({{"pad_view", cfg.view_combo}, {"pad_toggle", cfg.toggle_combo}, {"pad_menu", cfg.menu_combo}}) do
    local k, its = q[1], q[2]
    if k ~= key and its then
      if SET.pairInPair({first, last}, its) then return "That pair is for " .. lower(NAME[k]) end
      local menus = k == "pad_menu" or key == "pad_menu"
      for _, b in ipairs(its) do
        if b == last and (menus and ARROW[b] or not menus and b == its.last) then
          return C.button(b) .. " is for " .. lower(NAME[k])
        end
      end
    end
  end
  return nil
end

-- KEY gets VALUE; the one of the gears' three that had it gets KEY's old one. Says what else that changes.
local function take(key, value, now)
  local old = cfg[key]
  B.stop(now)
  if value == old then return end
  local other
  if value ~= "" and SWAP[key] then
    for k, kind in pairs(SWAP) do
      if k ~= key and kind == SWAP[key] and cfg[k] == value then other = k end
    end
  end
  SET.keep(key, value)
  if other then SET.keep(other, old) end
  apply()
  local pad = key:sub(1, 4) == "pad_"
  local says
  if other and (not other:find("clutch") or cfg.clutch) then says = NAME[other] .. " is " .. B.says(other) .. " now" end
  if pad and value == "rb+right" then says = "That pair opens ViceMenu too" end
  if keys.with[key] then says = "Also used by " .. keys.with[key] end
  if pad and SWAP[key] and value ~= "" then
    for k, combo in pairs({pad_menu = cfg.menu_combo or false, pad_view = cfg.view_combo or false,
        pad_toggle = cfg.toggle_combo or false}) do
      if cfg[k] ~= "" and not combo then
        says = NAME[k] .. ": its pair is off, " .. C.button(value) .. " shifts"
      elseif combo and key ~= "pad_clutch" and
             ("+" .. table.concat(combo, "+") .. "+"):find("+" .. value .. "+", 1, true) then
        says = C.button(value) .. " also begins a pair: it shifts then too"
      end
    end
  end
  vh.log(string.format("%s: %s is %s now%s", TAG, key, B.says(key), other and ", " .. other .. " " ..
    B.says(other) or ""))
  if says then tell(says, now) end
end

local function typed(key, name, now)
  name = name:upper():gsub("^0X", "0x")
  if name == "PRIOR" then name = "PAGEUP" elseif name == "NEXT" then name = "PAGEDOWN" end
  if name == "RETURN" then return end  -- (the key that pressed the row, held down)
  local vk = keys.vkOf(name) or 0
  -- (the mouse's buttons, the pad's, the Windows keys and what is no key at all)
  if vk < 8 or vk == 0x5B or vk == 0x5C or (vk >= 0xC3 and vk <= 0xDA) or vk > 0xE5 then return end
  if name == "ESCAPE" or name == "BACK" then return B.stop(now) end
  if name == "DELETE" then
    if key == "key_menu" then return tell("The menu needs a key", now) end
    return take(key, "", now)
  end
  if MENU_KEY[name] then return tell("The menu moves by that key", now) end
  if VODKA_KEY[name] then return tell(name .. " is VODKA's own key", now) end
  if HOOK_KEY[name] then return tell("ViceHook has that key", now) end
  if GAME_KEY[name] then return tell("The game drives with that key", now) end
  for _, r in ipairs(KEYS) do
    local k = r[1]
    if k ~= key then
      for n in cfg[k]:gmatch("[^,%s]+") do
        if keys.vkOf(n) == vk then
          if k == "key_menu" then return B.stop(now) end  -- (the menu's own key: he wants out)
          if not (SWAP[k] and SWAP[key]) then return tell(name .. " is for " .. lower(r[2]), now) end
          name = n  -- (its name as it is written there, so the two change places)
        end
      end
    end
  end
  -- (vh.key_down takes the names vh.hotkey takes: one it doesn't know would leave the row without a key)
  if not pcall(vh.key_down, name) then return tell("ViceHook can't use that key", now) end
  take(key, name, now)
end

-- Each frame a row waits, and after it until the buttons pressed for it are let go. Before the buttons' other work.
function B.tick(now)
  if not (B.on or C.capHide) then return end
  local pad = C.pad()
  if B.on and not C.menuOpen then B.stop(now) end  -- (a pause, the map: the menu was shut)
  if not B.on then
    if not (C.menuOpen and pad and (pad.lb or pad.rb or pad.ls or pad.rs)) then C.capHide = nil end
    return
  end
  C.capHide = HIDE
  if now - B.at >= B.WAIT then
    tell("Nothing pressed: as it was", now)
    return B.stop(now)
  end
  if B.keys then
    local name = B.typed
    B.typed = nil
    if name then typed(B.on, name, now) end
    return
  end
  if not pad then return end
  local was = B.was
  if not was then  -- (held as the row was pressed, Cross for one: no press for it until let go)
    was = {}
    for b in pairs(SET.PAD_READ) do was[b] = pad[b] == true end
    B.was = was
    return
  end
  if B.first and pad[B.first] ~= true then B.first = nil end
  local pressed
  for _, b in ipairs(ORDER) do
    local down = pad[b] == true
    if down and not was[b] and not pressed then
      -- (a pair's first: held, it waits for the other. Cross and Triangle have their say alone; two buttons in one
      -- frame: the first of ORDER is the one held)
      if B.pair and not B.first and b ~= "y" and b ~= "a" then
        local no = not ARROW[b] and why(B.on, b) or nil
        if no then tell(no, now) else B.first = b end
      else
        pressed = b
      end
    end
    was[b] = down
  end
  if not pressed then return end
  local first, last = B.pair and B.first or nil, pressed
  if last == "y" then return take(B.on, "", now) end
  if first and ARROW[first] and not ARROW[last] then first, last = last, first end
  local no = why(B.on, first, last)
  if no then return tell(no, now) end
  take(B.on, first and first .. "+" .. last or last, now)
end

local function shownRow(key)
  if key:find("clutch") then return cfg.clutch end
  if key == "key_ignition" then return cfg.ignition end
  if key:find("lean") then return cfg.wheelies or cfg.kickstart end
  if key == "key_hop" then return cfg.hop end
  return true
end
local function rows(list, onKeys)
  local now = C.now
  for _, r in ipairs(list) do
    local key, name = r[1], r[2]
    if shownRow(key) then
      if B.on == key then
        local left = math.max(0, math.ceil((B.at + B.WAIT - now) / 1000))
        row.button(string.format("%s: %s (%d)", name, onKeys and "press a key" or not B.pair and "press a button" or
          B.first and C.button(B.first) .. " + ..." or "hold one, press another", left))
      else
        local says = name .. ": " .. B.says(key)
        if B.on then row.label(says)
        elseif row.button(says, r[3] and (key == "pad_menu" and "Two buttons, held together, open and close it" or
               "Two buttons: hold one, press the other") or "Press this row, then the new " ..
               (onKeys and "key" or "button")) and B.eat ~= now then
          start(key, now, onKeys, r[3])
        end
      end
    end
  end
end
-- What the waiting row wants or what was wrong with the last button, for the page's foot (nil: the row's own tip)
local function foot()
  local now = C.now
  if B.said and now - B.saidAt < (B.on and 2500 or B.SAID) then return B.said, 0xFFB000FF end
  if B.on then return B.keys and "Delete: none. Escape: as it was" or C.button("y") .. ": none. Wait: as it was" end
end

-- The two pages, for menu.lua. APPLY: called after any button or key has changed.
function B.pages(menu, applied)
  row, apply = menu.row, applied
  local sure
  return {
    buttons = {title = "BUTTONS", size = 11, foot = foot, draw = function()
      rows(PADS, false)
      if B.on then
        row.label("Keyboard >")
        return row.label("Reset buttons")
      end
      if HAS.key_down then row.page("keys", "Keyboard", "The same for the keyboard's keys") end
      local now = C.now
      local again = sure and now - sure < 3000
      if row.button(again and "Sure? Press again" or "Reset buttons", again and
         "The buttons and keys you changed will be lost" or "Every button and key as config.lua has it") then
        if again then
          SET.forget(ALL)
          apply()
          C.note(TAG .. ": buttons and keys back to config.lua's")
        end
        sure = not again and now or nil
      end
    end},
    keys = {title = "BUTTONS: KEYBOARD", up = "buttons", size = 13, foot = foot,
      draw = function() rows(KEYS, true) end},
  }
end

return B
