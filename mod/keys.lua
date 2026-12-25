-- The mod's keys and buttons, bound and said in one place. A part says once what a setting's key does (K.on) or what
-- a setting's pad buttons are for (K.pad); K.bind binds them all, and does it again when the menu has changed one.
--
-- ViceMenu's Keys in use page shows what is said here, and ViceHook.log names any other mod or plugin that uses the
-- same (K.with: what it says of each setting's). What was bound and said before is given back first, and on unload, so
-- neither a change nor a reload clashes with itself.
local SET = require("settings")
local cfg = SET.cfg
local TAG = "ViceUnleashed"

local K = {with = {}, hears = false}  -- hears: a row of the menu waits for a key, which then does nothing else
local acts, bound, claims = {}, {}, {}
local CLAIM = vh.has("input_claim")

-- Virtual-key codes for the key names vh.hotkey takes, for vh.input_claim
local VK = {PAGEUP = 0x21, PRIOR = 0x21, PAGEDOWN = 0x22, NEXT = 0x22, END = 0x23, HOME = 0x24, INSERT = 0x2D,
  DELETE = 0x2E, SPACE = 0x20, TAB = 0x09, LEFT = 0x25, UP = 0x26, RIGHT = 0x27, DOWN = 0x28, RETURN = 0x0D,
  ENTER = 0x0D, ESCAPE = 0x1B, BACK = 0x08, MULTIPLY = 0x6A, ADD = 0x6B, SUBTRACT = 0x6D, DECIMAL = 0x6E, DIVIDE = 0x6F}
function K.vkOf(name)
  name = name:upper()
  local f = name:match("^F(%d+)$")
  if f and tonumber(f) >= 1 and tonumber(f) <= 24 then return 0x6F + tonumber(f) end
  if name:match("^%u$") or name:match("^%d$") then return name:byte() end
  local np = name:match("^NUMPAD(%d)$")
  if np then return 0x60 + tonumber(np) end
  local hex = name:match("^0[xX](%x+)$")
  if hex then return tonumber(hex, 16) end
  return VK[name]
end
local PAD_VK = {a = 0xC3, b = 0xC4, x = 0xC5, y = 0xC6, rb = 0xC7, lb = 0xC8, up = 0xCB, down = 0xCC, left = 0xCD,
  right = 0xCE, ls = 0xD1, rs = 0xD2}

-- SETTING's key does FN (nil: a part looks at the key itself). WHEN says whether it is in use now (nil: always).
function K.on(setting, label, fn, when)
  acts[#acts + 1] = {setting = setting, label = label, fn = fn, when = when}
end
-- SETTING's pad buttons, one or up to three held together, are for LABEL
function K.pad(setting, label, when) acts[#acts + 1] = {setting = setting, label = label, pad = true, when = when} end

local function claim(setting, label, codes)
  if not CLAIM or #codes == 0 then return end
  local ok, id, with = pcall(vh.input_claim, codes, label)
  if ok and id then
    claims[#claims + 1] = id
    if type(with) == "string" and with ~= "" then K.with[setting] = with end
  end
end

function K.free()
  for _, key in ipairs(bound) do pcall(vh.hotkey, key, nil) end
  for _, id in ipairs(claims) do pcall(vh.input_release, id) end
  bound, claims, K.with = {}, {}, {}
end

function K.bind()
  K.free()
  for _, a in ipairs(acts) do
    local value = cfg[a.setting]
    if value ~= "" and (a.when == nil or a.when()) then
      if a.pad then
        local codes = {}
        for b in value:gmatch("[^+%s]+") do if #codes < 3 then codes[#codes + 1] = PAD_VK[b] end end
        claim(a.setting, a.label, codes)
      elseif a.fn then
        local ok, err = pcall(vh.hotkey, value, function() if not K.hears then a.fn() end end)
        if ok then
          bound[#bound + 1] = value
          claim(a.setting, a.label, {K.vkOf(value)})
        else
          vh.log(TAG .. ": can't use key " .. value .. ": " .. tostring(err))
        end
      else
        for name in value:gmatch("[^,%s]+") do claim(a.setting, a.label, {K.vkOf(name)}) end
      end
    end
  end
end

-- Is this key one of the mod's own?
-- (Asked for several keys on every frame: each setting's text is taken apart once, and again only when it has changed.)
local names = {}  -- by setting: {text = as it was, [key's name] = true}
function K.mine(name)
  for i = 1, #acts do
    local a = acts[i]
    if not a.pad then
      local text, known = cfg[a.setting], names[a.setting]
      if not known or known.text ~= text then
        known = {text = text, has = {}}
        for n in text:gmatch("[^,%s]+") do known.has[n:upper()] = true end
        names[a.setting] = known
      end
      if known.has[name] then return true end
    end
  end
  return false
end

return K
