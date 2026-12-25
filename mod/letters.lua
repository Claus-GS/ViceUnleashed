-- The fonts the mod draws with, and how wide their letters are: vh.text_width knows ViceHook's own font only.
--
-- ADV is each letter's width from the space (32) to the tilde (126), in thousandths of the text's size. MID is where
-- the middle of a capital is, from the top of the line, as a part of that size (the font's ascent less half a capital).
-- vh.draw.text puts the line's top at y.
--
-- Yellowtail (Apache 2.0) and Barlow Semi Condensed (OFL) come with the mod; Impact is ViceHook's font 1 and stands in
-- for one that can't be loaded.
local function widths(list)
  local adv = {}
  for i = 1, #list do adv[31 + i] = list[i] end
  return adv
end

local L = {}
L.IMPACT = {id = 1, mid = 0.6135, adv = widths({176, 270, 370, 626, 547, 693, 576, 185, 313, 313, 281, 533, 168, 294,
  185, 396, 536, 381, 502, 530, 500, 537, 542, 392, 535, 542, 202, 202, 533, 533, 533, 525, 775, 508, 552, 554, 553,
  416, 398, 551, 555, 288, 331, 537, 380, 717, 542, 546, 502, 546, 539, 517, 461, 547, 523, 814, 482, 473, 397, 282,
  396, 282, 483, 552, 333, 504, 520, 495, 520, 511, 289, 519, 524, 274, 280, 478, 274, 771, 523, 511, 519, 518, 358,
  471, 305, 522, 437, 669, 434, 448, 351, 370, 271, 370, 525})}
L.ROW = {file = "BarlowSemiCondensed-SemiBold.ttf", mid = 0.65, adv = widths({200, 302, 315, 642, 501, 802, 635, 153,
  298, 298, 380, 465, 232, 364, 242, 417, 509, 313, 488, 478, 522, 478, 479, 440, 484, 480, 304, 266, 465, 465, 465,
  456, 789, 552, 542, 533, 545, 513, 489, 537, 557, 243, 512, 549, 493, 627, 588, 544, 526, 521, 537, 513, 516, 557,
  540, 771, 538, 528, 480, 366, 417, 366, 439, 457, 213, 478, 498, 477, 498, 484, 333, 490, 491, 235, 231, 478, 219,
  747, 491, 490, 502, 502, 342, 446, 328, 489, 460, 677, 466, 446, 412, 334, 180, 334, 501})}
L.TEXT = {file = "BarlowSemiCondensed-Medium.ttf", mid = 0.65, adv = widths({200, 295, 286, 634, 495, 808, 619, 141,
  272, 272, 379, 468, 227, 360, 238, 395, 507, 309, 480, 471, 505, 471, 472, 431, 478, 463, 291, 260, 468, 468, 468,
  438, 791, 533, 540, 530, 544, 515, 487, 535, 560, 240, 507, 541, 488, 623, 587, 542, 522, 516, 533, 507, 507, 559,
  529, 762, 526, 514, 476, 355, 395, 355, 432, 445, 202, 471, 492, 470, 492, 478, 326, 483, 487, 233, 227, 467, 213,
  742, 487, 490, 497, 497, 341, 437, 322, 485, 445, 659, 449, 432, 408, 313, 169, 313, 492})}
L.TITLE = {file = "Yellowtail-Regular.ttf", mid = 0.66, adv = widths({208, 327, 338, 543, 434, 667, 451, 191, 366,
  366, 366, 415, 238, 317, 232, 378, 427, 228, 376, 411, 439, 388, 411, 342, 400, 399, 338, 343, 342, 429, 342, 536,
  718, 587, 684, 568, 785, 602, 581, 632, 750, 280, 642, 717, 721, 772, 647, 638, 722, 680, 733, 668, 567, 740, 668,
  896, 589, 665, 615, 366, 378, 366, 500, 385, 400, 407, 373, 365, 412, 317, 360, 418, 393, 203, 221, 368, 258, 608,
  391, 366, 391, 409, 349, 368, 215, 396, 364, 554, 371, 390, 359, 439, 375, 439, 387})}

-- The font's number for vh.draw.text, and the font whose widths go with it: Impact's if its file can't be loaded
function L.load(font)
  if font.id then return font end
  if font.tried then return font.as end
  font.tried, font.as = true, L.IMPACT
  if vh.has("font") then
    local ok, id = pcall(vh.font, font.file)
    if ok and math.type(id) == "integer" then font.id, font.as = id, font end
  end
  if not font.id then vh.log("ViceUnleashed: " .. font.file .. " can't be loaded: the menu is in Impact") end
  return font.as
end

-- How wide TEXT is at SIZE (a letter that isn't in the list, the degree sign, counts as a narrow one)
function L.width(font, text, size)
  local w = 0
  for i = 1, #text do
    local b = text:byte(i)
    if b < 128 then w = w + (font.adv[b] or 500) elseif b >= 192 then w = w + 400 end
  end
  return w * size / 1000
end

-- TEXT and the size it goes into ROOM at: smaller, down to LEAST, and then cut short
function L.fit(font, text, size, least, room)
  local w = L.width(font, text, size)
  if w <= room then return text, size, w end
  size = math.max(least, size * room / w)
  w = L.width(font, text, size)
  if w <= room + 0.01 then return text, size, w end
  local n, dots = #text, L.width(font, "..", size)
  while n > 1 and L.width(font, text:sub(1, n), size) + dots > room do n = n - 1 end
  text = text:sub(1, n):gsub("[\192-\255][\128-\191]*$", "") .. ".."  -- (never half of a letter)
  return text, size, L.width(font, text, size)
end

return L
