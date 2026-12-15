--[[
    core/placements.lua
    -------------------
    Where the world grid window goes, remembered per screen size. Pure (no
    game API), so it can be tested outside the game.

    The "screen" is the game area the window sits on. Its size changes with
    full screen or windowed, the monitor, and the interface scaling. When
    the player drags or resizes the grid (and only then), ui/grid.lua
    remembers where it is for the current screen size, as a "placement":
        { screenWidth = 1920, screenHeight = 1080,
          x = 60, y = 80, width = 934, height = 430 }
    Up to MAX_SAVED are kept, the most recently adjusted first, so the grid
    can be set up differently for, say, full screen and a small window.

    On a screen size the player hasn't adjusted the grid on, the grid uses
    the placement of the closest saved size, moved onto the screen (and
    shrunk if it is too big) for showing only. That layout is temporary:
    nothing is saved until the player adjusts it.
]]

local placements = {}

placements.MAX_SAVED = 4

-- A PrettyUI window with a title has a thin strip round its left, right
-- and bottom sides (PrettyUI's EDGE_STRIP) that may hang past the game
-- area: dragging allows it, and snapping to a screen edge puts it there.
-- fit allows the same, so a snapped window stays where it was.
local EDGE_STRIP = 2

local function isNumber(value)
    return type(value) == "number"
end

-- A copy of a saved placement, or nil if its place or size is missing.
-- The screen size may be missing: the older save had one placement
-- without it (see fromSaved).
local function checked(saved)
    if type(saved) ~= "table" or not isNumber(saved.x) or not isNumber(saved.y)
        or not isNumber(saved.width) or not isNumber(saved.height) then
        return nil
    end
    local place = { x = saved.x, y = saved.y, width = saved.width, height = saved.height }
    if isNumber(saved.screenWidth) and isNumber(saved.screenHeight) then
        place.screenWidth, place.screenHeight = saved.screenWidth, saved.screenHeight
    end
    return place
end

-- The placements in a saved grid state (store.gridWindow), checked, most
-- recent first, at most MAX_SAVED. The saved state is
-- { open = 1 or 0, placements = { placement, ... } }; the older form,
-- { x =, y =, width =, height =, open = }, gives one placement without a
-- screen size. Anything odd is skipped.
function placements.fromSaved(state)
    local list = {}
    if type(state) ~= "table" then
        return list
    end
    if type(state.placements) ~= "table" then
        list[1] = checked(state)        -- the older form (or nil: then the list stays empty)
        return list
    end
    for _, saved in ipairs(state.placements) do
        local place = checked(saved)
        if place ~= nil and #list < placements.MAX_SAVED then
            list[#list + 1] = place
        end
    end
    return list
end

-- The placement to use on a screen of this size: the one saved for this
-- size, else the one saved for the closest size (the width and height
-- differences added up; on a tie, the more recent), else one without a
-- screen size. nil if there are none. While the screen size isn't known
-- (screenWidth nil), the most recent.
function placements.pick(list, screenWidth, screenHeight)
    if screenWidth == nil or screenHeight == nil then
        return list[1]
    end
    local best, bestDistance = nil, nil
    for _, place in ipairs(list) do
        if place.screenWidth ~= nil then
            local distance = math.abs(place.screenWidth - screenWidth)
                + math.abs(place.screenHeight - screenHeight)
            -- Only a strictly closer one replaces the best, so a tie keeps
            -- the earlier (more recent) one.
            if bestDistance == nil or distance < bestDistance then
                best, bestDistance = place, distance
            end
        end
    end
    return best or list[1]      -- "a or b": a if it isn't nil, like a ?? b in JS
end

-- A new list with place first, as the most recent. It replaces the one for
-- the same screen size; the oldest goes past MAX_SAVED; and one without a
-- screen size (from the older save) goes too, as the new one replaces it.
-- The old list is left unchanged.
function placements.remember(list, place)
    local result = { place }
    for _, old in ipairs(list) do
        local sameScreen = old.screenWidth == place.screenWidth and old.screenHeight == place.screenHeight
        if not sameScreen and old.screenWidth ~= nil and #result < placements.MAX_SAVED then
            result[#result + 1] = old
        end
    end
    return result
end

-- Where to show place on a screen of this size: a copy moved onto the
-- screen, and shrunk if it is bigger than the screen (not below minWidth x
-- minHeight). For showing only: place itself is not changed. If the
-- screen size isn't known (screenWidth nil), place's own position and size.
function placements.fit(place, screenWidth, screenHeight, minWidth, minHeight)
    local shown = { x = place.x, y = place.y, width = place.width, height = place.height }
    if screenWidth == nil or screenHeight == nil then
        return shown
    end
    shown.width = math.max(minWidth, math.min(shown.width, screenWidth))
    shown.height = math.max(minHeight, math.min(shown.height, screenHeight))
    -- The left edge can be anywhere from -EDGE_STRIP to
    -- (screen - window + EDGE_STRIP); the top from 0 (the title bar has no
    -- strip). The outer math.max is for a screen smaller than the window's
    -- minimum: then the left and top edges (and the title) stay on screen.
    shown.x = math.max(-EDGE_STRIP, math.min(shown.x, screenWidth - shown.width + EDGE_STRIP))
    shown.y = math.max(0, math.min(shown.y, screenHeight - shown.height + EDGE_STRIP))
    return shown
end

return placements
