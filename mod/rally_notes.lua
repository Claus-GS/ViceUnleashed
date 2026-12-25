-- Rally: pace notes. What a note in a stage file may hold, how a line is read into notes when a stage has none,
-- and when each note is called as the car comes up to it. Nothing in here calls the game.
--
-- The system is the numbered one: a corner is a direction and a number, 1 the slowest and 6 the fastest, with
-- "hairpin" and "square" under 1 and "flat" over 6, and "plus" or "minus" for the faster and the slower end of a
-- number. After a note comes what joins it to the next: "into" (under 15 m), "and" (under 30 m), or the distance
-- in metres, rounded as a co-driver rounds it (30, 40, 50, 60, 70, 80, 100, 120, 150, 200 and so on).
local geom = require("rally_geom")

local M = {}

local floor, abs, sqrt, deg, max, min = math.floor, math.abs, math.sqrt, math.deg, math.max, math.min

M.NEAR = 35          -- metres: a note is called at least this far ahead, however slow the car is
M.INTO, M.AND = 15, 30
-- When a note is called (M.update). The mod changes nothing about how a car drives, so these are a careful
-- driver's numbers on loose ground and not any one car's.
M.BRAKE = 6.0        -- m/s2: how hard the car is taken to brake for a corner
M.GAIN = 3.5         -- m/s2: how fast it is taken to gather speed out of one
M.READ = 0.6         -- of the lead: the least time between a call and the point where braking for it has to begin
M.MORE = 0.35        -- seconds earlier for each note that is called along with the first
M.IN = 10            -- metres into a corner after which its card makes way for the next note's
-- The speed a corner of each number is taken at, in m/s (0 a hairpin; a flat one is not braked for).
M.SPEED = {[0] = 8, 10, 13, 17, 22, 28, 36}
M.DISTANCES = {30, 40, 50, 60, 70, 80, 100, 120, 150, 200, 250, 300, 350, 400, 450, 500, 600, 700, 800, 900, 1000}

-- The words of a note. text: on the screen; say: read out (text when left out); clip: the sound's name.
-- kind: "mod" changes a corner, "feature" can stand alone, "danger" is a caution.
local WORDS = {
  long = {text = "long", kind = "mod"}, verylong = {text = "very long", kind = "mod"},
  short = {text = "short", kind = "mod"},
  tightens = {text = "tightens", kind = "mod", takes = true}, opens = {text = "opens", kind = "mod", takes = true},
  dontcut = {text = "don't cut", kind = "mod"}, cut = {text = "cut", kind = "mod"},
  late = {text = "late", kind = "mod"}, early = {text = "early", kind = "mod"},
  narrows = {text = "narrows", kind = "feature"}, wide = {text = "wide", kind = "mod"},
  overcrest = {text = "over crest", kind = "mod"}, badcamber = {text = "bad camber", kind = "mod"},
  keepin = {text = "keep in", kind = "mod"}, keepout = {text = "keep out", kind = "mod"},
  keepleft = {text = "keep left", kind = "feature"}, keepright = {text = "keep right", kind = "feature"},
  keepmiddle = {text = "keep middle", kind = "feature"},
  crest = {text = "crest", kind = "feature"}, jump = {text = "jump", kind = "feature"},
  smalljump = {text = "small jump", kind = "feature"},
  bigjump = {text = "big jump", kind = "feature"}, dip = {text = "dip", kind = "feature"},
  bump = {text = "bump", kind = "feature"}, bumps = {text = "bumps", kind = "feature"},
  bumpy = {text = "bumpy", kind = "feature"}, water = {text = "water", kind = "feature"},
  splash = {text = "water", kind = "feature", clip = "water"}, mud = {text = "mud", kind = "feature"},
  slippy = {text = "slippy", kind = "feature"}, junction = {text = "junction", kind = "feature"},
  bridge = {text = "bridge", kind = "feature"}, gate = {text = "gate", kind = "feature"},
  rocks = {text = "rocks", kind = "feature"}, logs = {text = "logs", kind = "feature"},
  ditch = {text = "ditch", kind = "feature"}, fence = {text = "fence", kind = "feature"},
  tree = {text = "tree", kind = "feature"}, brake = {text = "brake", kind = "feature"},
  straight = {text = "straight", kind = "feature"}, finish = {text = "finish", kind = "feature"},
  caution = {text = "caution", kind = "danger", level = 1},
  doublecaution = {text = "double caution", kind = "danger", level = 2},
  triplecaution = {text = "triple caution", kind = "danger", level = 3},
  danger = {text = "danger", kind = "danger", level = 3, clip = "triplecaution"},
}
M.WORDS = WORDS
local DIRS = {left = "L", l = "L", right = "R", r = "R"}
local DIR_WORD = {L = "left", R = "right"}
local GRADE_WORD = {[0] = "hairpin", [7] = "flat"}

-- Every clip a voice can have, with the words it says: {name, text} each, in the order a voice pack lists them.
function M.clips()
  local out = {}
  local function add(name, text) out[#out + 1] = {name, text} end
  local grades = {{"hairpin", "hairpin"}, {"square", "square"}, {"1", "one"}, {"2", "two"}, {"3", "three"},
                  {"4", "four"}, {"5", "five"}, {"6", "six"}, {"flat", "flat"}}
  for _, d in ipairs({"left", "right"}) do
    for _, g in ipairs(grades) do
      add(d .. "-" .. g[1], d .. " " .. g[2])
      add(g[1] .. "-" .. d, g[2] .. " " .. d)
    end
  end
  add("left", "left") add("right", "right")
  for _, g in ipairs(grades) do add(g[1], g[2]) end
  add("plus", "plus") add("minus", "minus") add("into", "into") add("and", "and")
  local spoken = {[30] = "thirty", [40] = "forty", [50] = "fifty", [60] = "sixty", [70] = "seventy", [80] = "eighty",
    [100] = "one hundred", [120] = "one twenty", [150] = "one fifty", [200] = "two hundred",
    [250] = "two fifty", [300] = "three hundred", [350] = "three fifty", [400] = "four hundred",
    [450] = "four fifty", [500] = "five hundred",
    [600] = "six hundred", [700] = "seven hundred", [800] = "eight hundred", [900] = "nine hundred",
    [1000] = "one thousand"}
  for _, d in ipairs(M.DISTANCES) do add(tostring(d), spoken[d] or tostring(d)) end
  local names = {}
  for name, def in pairs(WORDS) do
    if not def.clip then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do add(name, WORDS[name].text) end
  return out
end

-- "Don't cut" -> "dontcut": a word as the table above names it.
local function plain(w) return (tostring(w):lower():gsub("[%s'%-_]", "")) end

-- The distance a co-driver would say for `gap` metres.
function M.rounded(gap)
  local best, off = M.DISTANCES[1], math.huge
  for _, d in ipairs(M.DISTANCES) do
    local o = abs(d - gap)
    if o < off then best, off = d, o end
  end
  return best
end

-- One note of a stage file, {d = 85, len = 30, "left", 4, "tightens", 3, "dontcut"}, as the note the mod runs
-- with. order: "number" for "4 left", else "left 4". Gives nil and why for a note without a place.
local function parse(raw, order, warn)
  if type(raw) ~= "table" or type(raw.d) ~= "number" or raw.d ~= raw.d then return nil, "a note without d" end
  local nt = {d = raw.d + 0.0, len = type(raw.len) == "number" and raw.len > 0 and raw.len + 0.0 or 0.0, level = 0}
  local hasDir = false
  for _, w in ipairs(raw) do
    if type(w) == "string" and DIRS[plain(w)] then hasDir = true end
  end
  local mods, modClips, features = {}, {}, {}
  local taker  -- the modifier a number may follow ("tightens 3")
  for _, w in ipairs(raw) do
    if type(w) == "string" and tonumber(w) then w = tonumber(w) end
    if type(w) == "number" then
      local whole = floor(w + 0.5)
      if taker and whole >= 1 and whole <= 6 then
        mods[#mods] = mods[#mods] .. " " .. whole
        modClips[#modClips + 1] = tostring(whole)
        if taker == "tightens" then nt.tight = whole end
        taker = nil
      elseif hasDir and nt.grade == nil and not nt.square and w >= 1 and w <= 6.5 then
        nt.grade = floor(w)
        if w - nt.grade >= 0.25 then nt.half = "+" end
      else
        mods[#mods + 1] = tostring(whole)
        modClips[#modClips + 1] = tostring(whole)
      end
    elseif type(w) == "string" then
      local p = plain(w)
      taker = nil
      if DIRS[p] then
        nt.dir = DIRS[p]
      elseif p == "hairpin" then nt.grade = 0
      elseif p == "square" then nt.square = true
      elseif p == "flat" then nt.grade = 7
      elseif p == "plus" or p == "+" then nt.half = "+"
      elseif p == "minus" or p == "-" then nt.half = "-"
      elseif p == "into" or p == "and" then nt.link = p
      else
        local def = WORDS[p]
        if not def then
          local shown = w:sub(1, 24)
          mods[#mods + 1] = shown
          if warn then warn(("note at %d m: \"%s\" is not a word the mod knows; it is shown as written"):format(
            floor(raw.d), shown)) end
        elseif def.kind == "danger" then
          if def.level > nt.level then nt.level, nt.dangerClip = def.level, def.clip or p end
        elseif def.kind == "feature" and not hasDir then
          features[#features + 1] = def.text
          modClips[#modClips + 1] = def.clip or p
        else
          mods[#mods + 1] = def.text
          modClips[#modClips + 1] = def.clip or p
          if def.takes then taker = p end
        end
      end
    end
  end

  local words, say = {}, {}
  if nt.level > 0 then
    words[1] = nt.dangerClip
    say[1] = (nt.level == 1 and "caution" or nt.level == 2 and "double caution" or "triple caution") .. ","
  end
  if nt.dir then
    nt.kind = "corner"
    if nt.square then
      nt.gtxt, nt.grade = "SQ", nt.grade or 1
    elseif nt.grade == nil then
      nt.grade, nt.gtxt = 4, ""  -- a direction alone: a plain bend
    elseif GRADE_WORD[nt.grade] then
      nt.gtxt = nt.grade == 0 and "HP" or "FLAT"
    else
      nt.gtxt = tostring(nt.grade) .. (nt.half or "")
    end
    local gword  -- the corner's number or name, as it is said
    if nt.square then gword = "square"
    elseif GRADE_WORD[nt.grade] then gword = GRADE_WORD[nt.grade]
    elseif nt.gtxt ~= "" then gword = tostring(nt.grade) end
    local half = gword and tonumber(gword) and nt.half and (nt.half == "+" and "plus" or "minus") or nil
    local d = DIR_WORD[nt.dir]
    local gsay = gword and (half and gword .. " " .. half or gword) or nil
    -- (the direction and the number are one clip where the voice has it, "left-4", so they are said in one breath)
    nt.corner_at = #words + 1
    if order == "number" then
      if gword then words[#words + 1] = gword end
      words[#words + 1] = d
      if gword then nt.combo, nt.corner_n = gword .. "-" .. d, 2 end
      if half then words[#words + 1] = half end
      say[#say + 1] = (gsay and gsay .. " " or "") .. d
    else
      words[#words + 1] = d
      if gword then words[#words + 1] = gword end
      if gword then nt.combo, nt.corner_n = d .. "-" .. gword, 2 end
      if half then words[#words + 1] = half end
      say[#say + 1] = d .. (gsay and " " .. gsay or "")
    end
    nt.label = (nt.dir == "L" and "L" or "R") .. nt.gtxt
  else
    nt.kind = "feature"
    if #features == 0 and #mods > 0 then features[1] = table.remove(mods, 1) end
    if #features == 0 then
      if nt.level == 0 then return nil, "a note with nothing in it" end
      features[1] = nt.level == 1 and "caution" or nt.level == 2 and "double caution" or "triple caution"
      say, words = {}, {nt.dangerClip}
    end
    nt.label = features[1]:upper()
    say[#say + 1] = features[1]
    for i = 2, #features do table.insert(mods, i - 1, features[i]) end
  end
  for _, c in ipairs(modClips) do words[#words + 1] = c end
  if #mods > 0 then
    nt.sub = table.concat(mods, ", ")
    say[#say + 1] = nt.sub
  end
  nt.say = table.concat(say, " ")
  nt.words = words
  nt.pass = nt.d + max(nt.len, 6)
  -- the speed it is braked down to: a corner's by its number (the slower end when it tightens), a little less
  -- under a caution
  if nt.kind == "corner" then
    local g = nt.square and 0 or nt.grade
    local vc = M.SPEED[g]
    if vc then
      local up = M.SPEED[g + 1]
      if nt.half == "+" and up then vc = vc + (up - vc) / 2 end
      if nt.half == "-" and g > 0 then vc = vc - (vc - M.SPEED[g - 1]) / 2 end
      if nt.tight and M.SPEED[nt.tight] and M.SPEED[nt.tight] < vc then vc = M.SPEED[nt.tight] end
      if nt.level > 0 then vc = vc * 0.9 end
      nt.vc = vc
    end
  end
  return nt
end

-- A stage's notes ready to run: sorted, those past the finish dropped, and each joined to the next.
-- Gives the list and the warnings (texts) about notes that were left out or not understood.
function M.prepare(list, finish, order)
  local out, warnings = {}, {}
  local function warn(text) if #warnings < 20 then warnings[#warnings + 1] = text end end
  if type(list) ~= "table" then return out, warnings end
  for i, raw in ipairs(list) do
    local nt, why = parse(raw, order, warn)
    if not nt then
      warn("note " .. i .. " is left out: " .. why)
    elseif nt.d < 0 or (finish and nt.d > finish - 5) then
      if nt.d < 0 then warn("note " .. i .. " is left out: it is before the start") end
    else
      out[#out + 1] = nt
    end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  for k = 1, #out - 1 do
    local nt = out[k]
    local gap = out[k + 1].d - (nt.d + nt.len)
    nt.gap = gap
    if nt.link then
      nt.close = true
    elseif gap < M.INTO then
      nt.link, nt.close = "into", true
    elseif gap < M.AND then
      nt.link, nt.close = "and", true
    else
      nt.link = tostring(M.rounded(gap))
    end
  end
  -- what comes with a note when it is the first of a call: how many more (two at most), and the slowest of them
  for k = 1, #out do
    local nt = out[k]
    local more, slow = 0, nt.vc
    local at = nt
    while at.close and more < 2 and out[k + more + 1] do
      more = more + 1
      at = out[k + more]
      if at.vc and (not slow or at.vc < slow) then slow = at.vc end
    end
    nt.more, nt.slow = more, slow
  end
  return out, warnings
end

-- ---- calling ---------------------------------------------------------------------------------------------------

-- The calls of one run. shown: the notes called and not yet behind the car, nearest first; calls: those called
-- since the list was last emptied (by whoever reads them out).
function M.caller(list)
  return {list = list, next = 1, shown = {}, calls = {}}
end

-- The car is s metres from the start at v m/s, gathering speed at a m/s2 (left out: steady). A note is called
-- `lead` seconds before the car is at it, and that is worked out from more than the speed of the moment:
--   * a car that is gathering speed is there sooner than its speed now says, so the call comes earlier;
--   * a corner the car has to brake for is called early enough that there are M.READ of the lead left before the
--     braking has to begin, however fast the car is and however slow the corner;
--   * the notes that hang on to it by "into" or "and" are called with it, three at a time at most, and each one
--     more to take in brings the call M.MORE seconds forward;
--   * a note that lies behind a slower corner still ahead waits until the car is within the lead of it by way of
--     that corner (to the corner at the speed of the moment, on from it at the corner's speed, gathering speed):
--     the car is not at it as soon as its speed on the straight says;
--   * it is never called closer than M.NEAR.
-- A card is taken off as the car comes past the end of its corner, or M.IN metres into it once the next note is
-- on the strip, so the big card is the note still to come. Gives true when what is shown changed.
function M.update(c, s, v, lead, a)
  local shown, changed = c.shown, false
  local first = shown[1]
  while first and (s > first.pass or (shown[2] and s > first.d + M.IN)) do
    table.remove(shown, 1)
    changed, first = true, shown[1]
  end
  local list = c.list
  local nt = list[c.next]
  while nt and nt.pass < s - 10 do  -- (the car came past it without it being called: a cut, a reset further on)
    c.next = c.next + 1
    nt = list[c.next]
  end
  if nt then
    local lead2 = lead + M.MORE * nt.more
    local ve = v
    if a and a > 0 then ve = v + (a < 4 and a or 4) * lead2 * 0.5 end
    local reach = ve * lead2
    local slow = nt.slow
    if slow and ve > slow then
      local need = (ve * ve - slow * slow) / (2 * M.BRAKE) + ve * lead2 * M.READ
      if need > reach then reach = need end
    end
    if reach < M.NEAR then reach = M.NEAR end
    local d = nt.d - s
    local call = d <= reach
    if call and d > M.NEAR then
      -- the slowest corner on the strip that is still ahead and slower than the car is now
      local held
      for k = 1, #shown do
        local h = shown[k]
        if h.vc and h.d > s and h.vc < v and (not held or h.vc < held.vc) then held = h end
      end
      if held then
        local gap, vp = nt.d - held.d, held.vc
        if (held.d - s) / v + (sqrt(vp * vp + 2 * M.GAIN * gap) - vp) / M.GAIN > lead2 then call = false end
      end
    end
    if call then
      local k = 0
      repeat
        shown[#shown + 1] = nt
        c.calls[#c.calls + 1] = nt
        c.next, k = c.next + 1, k + 1
        local close = nt.close
        nt = list[c.next]
      until not (close and nt and k < 3)
      changed = true
    end
  end
  return changed
end

-- The first notes read out before the start: the first note and what hangs on to it, wherever they are.
function M.first(c)
  local nt = c.list[c.next]
  if not nt or #c.shown > 0 then return false end
  local k = 0
  repeat
    c.shown[#c.shown + 1] = nt
    c.calls[#c.calls + 1] = nt
    c.next, k = c.next + 1, k + 1
    local close = nt.close
    nt = c.list[c.next]
  until not (close and nt and k < 3)
  return true
end

-- ---- reading a line --------------------------------------------------------------------------------------------

local STEP = 5
local LOW, HIGH = 0.002, 0.004  -- 1/m: a corner is where the line bends tighter than 250 m, to where it is under 500 m

-- A corner's number from its tightest radius.
function M.grade(radius)
  if radius <= 15 then return 1 end
  if radius <= 25 then return 2 end
  if radius <= 40 then return 3 end
  if radius <= 70 then return 4 end
  if radius <= 120 then return 5 end
  return 6
end

-- "plus" for a corner in the fastest third of its number's radii, "minus" for one in the slowest third, nothing
-- between (the thirds are of the radius's logarithm: 40 to 48 m is a 4 minus, 58 to 70 m a 4 plus).
local EDGES = {[0] = 8, 15, 25, 40, 70, 120, 250}
function M.half(radius, grade)
  local lo, hi = EDGES[grade - 1], EDGES[grade]
  if not lo or not hi or radius <= 0 then return nil end
  local f = math.log(radius / lo) / math.log(hi / lo)
  return f < 1 / 3 and "minus" or f > 2 / 3 and "plus" or nil
end

-- The pace of a quick car along a line, in m/s at each point (STEP apart, K its bends): what a bend lets it carry
-- on loose ground, gathering speed and braking as such a car does, from a standing start. The reference time
-- comes from it, and so does what a crest is called: a crest is a jump where a car at this pace leaves the ground.
local GRIP, TOP, SLOW = 8.0, 44.0, 7.5
local function pace(K, n)
  local v = {}
  for i = 1, n do
    local k = abs(K[i])
    v[i] = k > GRIP / (TOP * TOP) and sqrt(GRIP / k) or TOP
  end
  v[1] = 0.0
  for i = 2, n do
    local acc = 4.6 * (1 - v[i - 1] / 62)
    local reach = sqrt(v[i - 1] * v[i - 1] + 2 * acc * STEP)
    if v[i] > reach then v[i] = reach end
  end
  for i = n - 1, 1, -1 do
    local reach = sqrt(v[i + 1] * v[i + 1] + 2 * SLOW * STEP)
    if v[i] > reach then v[i] = reach end
  end
  return v
end

-- How light a car gets over a crest, in g (1: its wheels leave the ground), from the pace there and how much the
-- slope changes over 20 m (dg, negative on a crest). In a dip the same sum says how hard it is pressed down.
M.G = 9.81
local function light(v, dg) return v * v * (-dg / 20) / M.G end
-- What a crest is called by it, and from how much each name begins.
M.CREST, M.SMALL_JUMP, M.JUMP, M.BIG_JUMP = 0.25, 0.7, 1.0, 1.8
M.DIP = 0.3
local RANK = {overcrest = 1, crest = 1, smalljump = 2, jump = 3, bigjump = 4}

-- Notes read off a line, as a stage file holds them. The corners come from how the line bends (the tightest radius
-- gives the number and its plus or minus, the whole turn and the length the rest). Crests, jumps and dips come
-- from how its height changes and how fast a quick car is there: a crest where it goes light or the road falls
-- away behind it, a small jump, a jump, a big jump as it comes off the ground, a dip where the road sags or presses
-- it down. A caution stands where a slow corner follows the car going light. The last note is the finish.
-- They are a first draft: a line can't show a ditch, a rock, water or how much of a corner can be cut.
function M.generate(X, Y, Z, opts)
  opts = opts or {}
  local x, y, z = geom.resample(X, Y, Z, STEP, false)
  local n = #x
  if n < 8 then return {} end
  local finish = opts.finish or (n - 1) * STEP
  local K = geom.curvature(x, y, STEP, 2, 1)
  local Ks = geom.smooth(K, 1)
  local out = {}

  -- corners: runs of one sign
  local runs = {}
  local i = 1
  while i <= n do
    local k = Ks[i]
    local sign = k > LOW and 1 or k < -LOW and -1 or 0
    if sign == 0 then
      i = i + 1
    else
      local a = i
      while i <= n and Ks[i] * sign > LOW do i = i + 1 end
      runs[#runs + 1] = {a = a, b = i - 1, sign = sign}
    end
  end
  for _, r in ipairs(runs) do
    local peak, peakS, turn = 0.0, 0.0, 0.0
    for j = r.a, r.b do
      local k = abs(K[j])
      if k > peak then peak = k end
      if abs(Ks[j]) > peakS then peakS = abs(Ks[j]) end
      turn = turn + K[j] * STEP
    end
    local angle = abs(deg(turn))
    -- (the run is some 10 m longer at each end than the bend itself: the bend is measured over 10 m either side)
    local length = max(STEP, (r.b - r.a + 1) * STEP - 20)
    if peakS >= HIGH and peak > 0 and angle >= 10 then
      local radius = 1 / peak
      local grade = M.grade(radius)
      local keep = true
      if angle < 15 then
        if grade >= 5 and angle < 12 then keep = false end
        if grade < 6 then grade = grade + 1 end
      end
      if keep then
        local nt = {d = (r.a - 1) * STEP + 10, len = length, r.sign > 0 and "left" or "right", a = r.a, b = r.b}
        if angle >= 135 and radius <= 20 then
          nt[2], nt.grade = "hairpin", 0
        elseif angle >= 70 and angle <= 110 and radius <= 13.5 and length <= 22 then
          nt[2], nt.grade = "square", 1
        else
          -- tightens, opens: the first third of the corner against the last
          local third = (r.b - r.a + 1) // 3
          local entry, tightens, opens = grade, false, false
          if length >= 45 and third >= 2 then
            local p1, p3, m1, m3 = 0.0, 0.0, 0.0, 0.0
            for j = 0, third - 1 do
              local k1, k3 = abs(K[r.a + j]), abs(K[r.b - j])
              m1, m3 = m1 + k1, m3 + k3
              if k1 > p1 then p1 = k1 end
              if k3 > p3 then p3 = k3 end
            end
            local first = p1 > 0 and M.grade(1 / p1) or 6
            if m3 >= 1.7 * m1 and first > grade then
              entry, tightens = first, true
            elseif m1 >= 1.7 * m3 and p3 > 0 and M.grade(1 / p3) > grade then
              opens = true
            end
          end
          nt[2], nt.grade = entry, grade
          if not tightens and angle >= 15 then nt[#nt + 1] = M.half(radius, grade) end
          if grade <= 5 and length >= 150 then nt[#nt + 1] = "verylong"
          elseif grade <= 5 and length >= 80 then nt[#nt + 1] = "long"
          elseif grade >= 2 and grade <= 5 and length <= 15 and angle < 40 then nt[#nt + 1] = "short" end
          if tightens then
            nt[#nt + 1], nt[#nt + 2] = "tightens", grade
          elseif opens then
            nt[#nt + 1] = "opens"
          end
        end
        out[#out + 1] = nt
      end
    end
  end

  -- crests, jumps and dips: how fast the slope changes over 20 m, and what that does to a car at pace
  local G = geom.slope(z, STEP, 2)
  local V = pace(K, n)
  local j = 3
  while j <= n - 2 do
    local dg = G[j + 2] - G[j - 2]
    local kind = dg <= -0.07 and -1 or dg >= 0.09 and 1 or 0
    if kind == 0 then
      j = j + 1
    else
      local at, most, force = j, dg, 0.0
      while j <= n - 2 do
        local d2 = G[j + 2] - G[j - 2]
        if not ((kind < 0 and d2 <= -0.07) or (kind > 0 and d2 >= 0.09)) then break end
        if (kind < 0 and d2 < most) or (kind > 0 and d2 > most) then at, most = j, d2 end
        local f = abs(light(V[j], d2))
        if f > force then force = f end
        j = j + 1
      end
      local d = (at - 1) * STEP
      local word
      if kind > 0 then
        -- a dip: the road sags (down, then up) or the car is pressed hard into it
        local sag = G[max(1, at - 3)] <= -0.02 and G[min(n, at + 3)] >= 0.02
        if force >= 2 * M.DIP or (sag and (force >= M.DIP or most >= 0.15)) then word = "dip" end
      elseif force >= M.BIG_JUMP then word = "bigjump"
      elseif force >= M.JUMP then word = "jump"
      elseif force >= M.SMALL_JUMP then word = "smalljump"
      elseif force >= M.CREST or most <= -0.10 then word = "crest"
      end
      if word and d >= 30 then
        local inside
        for _, nt in ipairs(out) do
          if nt.a and at >= nt.a - 1 and at <= nt.b + 1 then inside = nt break end
        end
        if inside then
          if word ~= "dip" then  -- (a corner says one of them, the strongest: "over crest", or the jump)
            local add = word == "crest" and "overcrest" or word
            local have
            for k = #inside, 1, -1 do
              local r = RANK[inside[k]]
              if r and r >= RANK[add] then have = true elseif r then table.remove(inside, k) end
            end
            if not have then inside[#inside + 1] = add end
            if RANK[add] > (inside.air or 0) then inside.air = RANK[add] end
          end
        else
          out[#out + 1] = {d = d, word, vertical = true, air = RANK[word]}
        end
      end
    end
  end

  table.sort(out, function(p, q) return p.d < q.d end)
  -- cautions: a slow corner straight after the car has gone light, a corner with a jump in it, a big jump
  for k = 1, #out do
    local nt, nx = out[k], out[k + 1]
    local level = 0
    if nt.vertical and nt.air == 4 then level = 1 end
    if nt.grade and nt.air and nt.air >= 3 and nt.grade <= 4 then level = nt.grade <= 2 and 2 or 1 end
    if level > 0 then table.insert(nt, 1, level == 2 and "doublecaution" or "caution") end
    if nt.vertical and nt.air and nx and nx.grade and nx.d - nt.d <= 40 then
      local to = 0
      if nt.air >= 3 then
        to = nx.grade <= 2 and (nt.air == 4 and 3 or 2) or nx.grade <= 4 and 1 or 0
      elseif nx.grade <= 3 then
        to = 1
      end
      if to > 0 and not nx.warned then
        nx.warned = true
        table.insert(nx, 1, to == 3 and "triplecaution" or to == 2 and "doublecaution" or "caution")
      end
    end
  end
  -- the finish: the last call of a stage (a line that is not given one has none)
  if opts.finish and finish >= 100 then out[#out + 1] = {d = finish - 5, "finish"} end
  local kept = {}
  for _, nt in ipairs(out) do
    if nt.d <= finish - 5 then
      nt.a, nt.b, nt.grade, nt.vertical, nt.air, nt.warned = nil, nil, nil, nil, nil, nil
      kept[#kept + 1] = nt
    end
  end
  return kept
end

-- A reference time for a line, in seconds: a car that corners as hard as loose ground lets it (the speed a bend
-- allows from its radius), gets up to speed and brakes as a quick car does on dirt, from a standing start to a
-- flying finish. It stands in until someone has driven the stage.
function M.estimate(X, Y, Z, finish)
  local x, y = geom.resample(X, Y, Z, STEP, true)
  local n = #x
  if finish then n = min(n, floor(finish / STEP) + 1) end
  if n < 2 then return 30.0, true end
  local K = geom.curvature(x, y, STEP, 2, 1)
  local v = pace(K, n)
  local t = 0.0
  for i = 2, n do
    local mean = (v[i] + v[i - 1]) / 2
    if mean < 1.5 then mean = 1.5 end
    t = t + STEP / mean
  end
  return floor(t * 10 + 0.5) / 10, true
end

return M
