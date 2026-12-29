-- Stunts in helicopters and planes: hold X (Cross) and move the left stick. stuntfly.lua does the flying; this file is
-- what joins it to the mod: the button, the menu's rows (on the Aircraft page) and when it keeps out.
--
-- X has no work of the mod's in an aircraft, and it is kept from nothing: the game gets it as well.
local C = require("core")
local SET = require("settings")
local keys = require("keys")
local row = require("menu").row
local cfg = SET.cfg

local M = {}

-- What the button is called: X on a PlayStation pad, as players say it (claus, 2026-12-28), A on an Xbox pad
local function button()
  local name = C.button("a")
  return name == "Cross" and "X" or name
end

local settings = {}
for k, v in pairs(cfg.stunt_turn) do settings[k] = v end
-- (aircraft from other mods, as the air camera is told of them)
for _, k in ipairs({"extra_helicopters", "extra_planes"}) do settings[k] = cfg.air[k] end

local TOLD = 3  -- so many flights begin with how it is done
local greeted = false
local function first(kind)
  if greeted or not C.HAS.pad then return end
  greeted = true
  local told = tonumber(vh.store.get("stunts_told", 0)) or 0
  if told >= TOLD then return end
  vh.store.set("stunts_told", told + 1)
  C.note(string.format("Stunts: hold %s and move the left stick to %s", C.pad() and button() or cfg.key_stunt,
    kind == "plane" and "loop or roll" or "flip or roll"))
end

keys.on("key_stunt", "stunts, in an aircraft", nil, function() return cfg.stunts end)
local badKey
local function held(pad)
  if pad and pad.a == true then return true end
  local key = cfg.key_stunt
  if key == "" or key == badKey or not C.HAS.key_down then return false end
  local good, down = pcall(vh.key_down, key)
  if not good then
    badKey = key
    vh.log(C.TAG .. ": key_stunt: can't use key " .. key)
  end
  return good and down == true
end

local P = require("stuntfly").start({
  tag = C.TAG .. ", stunts", settings = settings, seat = C.seat, held = held, first = first, note = C.note,
  phone = C.phoneOpen,
  busy = function() return C.menuOpen or C.menuDrain == true or C.viceMenu or keys.hears end,
  least = function() return cfg.stunt_limit and cfg.stunt_height or nil end,
})

-- Off, beside a mod the whole of this one stands aside for, or beside a separate Vice Stunts: both would push
function M.frame(now)
  if not (cfg.mod_on and cfg.stunts) or C.rival or C.stuntsTwice then return P.rest() end
  P.frame(now, P.flying() and C.pad() or nil)
end
M.inside = P.inside
C.stunting = P.stunting  -- (for the air camera)
function M.stop()
  C.stunting = nil
  P.stop()
end

-- The rows on the Aircraft page
function M.rows()
  if C.stuntsTwice then return row.label("Stunts rest: take the separate Vice Stunts out", 0xFFB000FF) end
  if row.switch("stunts", "Stunts", "Hold " .. button() .. " and move the left stick: flips, rolls") then
    keys.bind()
  end
  if not cfg.stunts then return end
  row.switch("stunt_limit", "Starting height limit", "Off: stunts at any height, once you are in the air")
  if cfg.stunt_limit then row.slider("stunt_height", "Lowest start", "No stunt begins lower than this") end
end

return M
