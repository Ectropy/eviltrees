-- core/placements.lua: the grid window's placements per screen size.
-- Run with: node check.js <plugin dir> test_placements.lua
local placements = require("core/placements")

local failures, passes = 0, 0
local function check(label, actual, expected)
  if actual == expected then
    passes = passes + 1
  else
    failures = failures + 1
    print("FAIL " .. label .. ": got " .. tostring(actual) .. ", expected " .. tostring(expected))
  end
end

-- A placement -> "1920x1080: 60,80 934x430" (or "?: ..." without a screen size).
local function describe(place)
  if place == nil then return "nil" end
  local screen = place.screenWidth and (place.screenWidth .. "x" .. place.screenHeight) or "?"
  return screen .. ": " .. place.x .. "," .. place.y .. " " .. place.width .. "x" .. place.height
end
-- A list of placements -> their screen sizes, most recent first: "1920x1080|1280x720".
local function screensOf(list)
  local parts = {}
  for _, place in ipairs(list) do
    parts[#parts + 1] = place.screenWidth and (place.screenWidth .. "x" .. place.screenHeight) or "?"
  end
  return table.concat(parts, "|")
end
local function place(screenWidth, screenHeight, x, y, width, height)
  return { screenWidth = screenWidth, screenHeight = screenHeight, x = x, y = y, width = width, height = height }
end

---------------------------------------------------------------- fromSaved
check("F1 nothing saved", #placements.fromSaved(nil), 0)
check("F2 not a table", #placements.fromSaved("x"), 0)
local list = placements.fromSaved({ open = 1, placements = {
  place(1920, 1080, 60, 80, 934, 430),
  { x = 1, y = 2 },                                   -- no size: skipped
  place(1280, 720, 10, 20, 500, 400),
} })
check("F3 checked, in order", screensOf(list), "1920x1080|1280x720")
check("F4 numbers kept", describe(list[2]), "1280x720: 10,20 500x400")
list = placements.fromSaved({ x = 60, y = 80, width = 762, height = 330, open = 1 })
check("F5 older form: one placement, no screen size", describe(list[1]) .. " #" .. #list, "?: 60,80 762x330 #1")
check("F6 older form, broken", #placements.fromSaved({ x = 60, open = 1 }), 0)
list = placements.fromSaved({ placements = {
  place(1, 1, 0, 0, 1, 1), place(2, 2, 0, 0, 1, 1), place(3, 3, 0, 0, 1, 1),
  place(4, 4, 0, 0, 1, 1), place(5, 5, 0, 0, 1, 1),
} })
check("F7 at most MAX_SAVED", screensOf(list), "1x1|2x2|3x3|4x4")
check("F8 just open, no placements", #placements.fromSaved({ open = 0 }), 0)

---------------------------------------------------------------- pick
local saved = {
  place(1280, 720, 10, 20, 500, 400),     -- most recent
  place(1920, 1080, 60, 80, 934, 430),
  place(2560, 1440, 900, 300, 1200, 600),
}
check("P1 the same screen size", describe(placements.pick(saved, 1920, 1080)), "1920x1080: 60,80 934x430")
check("P2 the closest size", describe(placements.pick(saved, 1300, 740)), "1280x720: 10,20 500x400")
check("P3 closest by width and height together", describe(placements.pick(saved, 2400, 1300)), "2560x1440: 900,300 1200x600")
-- 1600x900 is 320 + 180 = 500 from both 1280x720 and 1920x1080: the more recent wins.
check("P4 a tie: the more recent", describe(placements.pick(saved, 1600, 900)), "1280x720: 10,20 500x400")
check("P5 screen size unknown: the most recent", describe(placements.pick(saved, nil, nil)), "1280x720: 10,20 500x400")
check("P6 none saved", placements.pick({}, 1920, 1080), nil)
local older = { { x = 60, y = 80, width = 762, height = 330 } }
check("P7 only one without a screen size: that one", describe(placements.pick(older, 1920, 1080)), "?: 60,80 762x330")

---------------------------------------------------------------- remember
local updated = placements.remember(saved, place(1920, 1080, 0, 0, 800, 400))
check("R1 replaces the same screen size, now first", screensOf(updated), "1920x1080|1280x720|2560x1440")
check("R2 the new numbers", describe(updated[1]), "1920x1080: 0,0 800x400")
check("R3 the old list left alone", describe(saved[2]), "1920x1080: 60,80 934x430")
updated = placements.remember(saved, place(1024, 768, 0, 0, 600, 400))
check("R4 a new screen size goes first", screensOf(updated), "1024x768|1280x720|1920x1080|2560x1440")
updated = placements.remember(updated, place(800, 600, 0, 0, 500, 400))
check("R5 the oldest goes past MAX_SAVED", screensOf(updated), "800x600|1024x768|1280x720|1920x1080")
updated = placements.remember(older, place(1920, 1080, 5, 5, 700, 300))
check("R6 the older save's placement is replaced", screensOf(updated), "1920x1080")
updated = placements.remember({}, place(nil, nil, 5, 5, 700, 300))
check("R7 screen size unknown: kept without one", describe(updated[1]) .. " #" .. #updated, "?: 5,5 700x300 #1")

---------------------------------------------------------------- fit
local MIN_W, MIN_H = 200, 190
local function fitted(x, y, width, height, screenWidth, screenHeight)
  local shown = placements.fit({ x = x, y = y, width = width, height = height }, screenWidth, screenHeight, MIN_W, MIN_H)
  return shown.x .. "," .. shown.y .. " " .. shown.width .. "x" .. shown.height
end
check("T1 fits: left alone", fitted(100, 50, 900, 400, 1920, 1080), "100,50 900x400")
-- The window's 2-pixel edge strip may hang off the left, right and
-- bottom (as PrettyUI's drag and snapping allow), not the top.
check("T2 off the right and bottom: moved in", fitted(1500, 900, 900, 400, 1280, 720), "382,322 900x400")
check("T3 off the left and top: moved in", fitted(-300, -40, 900, 400, 1280, 720), "-2,0 900x400")
check("T4 snapped to the left and bottom: stays", fitted(-2, 322, 900, 400, 1280, 720), "-2,322 900x400")
check("T5 snapped to the right and top: stays", fitted(382, 0, 900, 400, 1280, 720), "382,0 900x400")
check("T6 wider and taller than the screen: shrunk", fitted(0, 0, 934, 430, 800, 300), "0,0 800x300")
check("T7 never below the minimum size", fitted(20, 20, 934, 430, 150, 100), "-2,0 200x190")
check("T8 screen size unknown: as it is", fitted(1500, 900, 934, 430, nil, nil), "1500,900 934x430")
local original = { screenWidth = 1920, screenHeight = 1080, x = 1500, y = 900, width = 900, height = 400 }
placements.fit(original, 1280, 720, MIN_W, MIN_H)
check("T9 the placement itself unchanged", describe(original), "1920x1080: 1500,900 900x400")

print(string.format("%d passed, %d failed", passes, failures))
if failures > 0 then error("tests failed") end
