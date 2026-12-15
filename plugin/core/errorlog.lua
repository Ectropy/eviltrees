--[[
    core/errorlog.lua
    -----------------
    Keeps the latest error from an event handler (see core/safe.lua), or a
    problem main.lua notices itself (a minute in the game without knowing
    the world), and saves it to PersistentDB under the key "lastError", so
    it can be read
    afterwards, even if the console was closed:
      - by a player, on the client's settings page (ui/gridsettings.lua),
        to send to the author;
      - in a beta test:  python scripts/read_plugin_log.py --key lastError
    A saved error stays until a newer one replaces it or the player clears it.

    A broken Event.Logic handler can throw 50 times a second, so record()
    only keeps the error in memory. main.lua calls saveIfChanged() with its
    other saves (every few seconds) and at shutdown. The same error again
    only adds to its count.
]]

local clock = require("core/clock")

local errorlog = {}

errorlog.KEY = "lastError"
errorlog.version = "?"      -- main.lua sets this to the plugin's version
errorlog.count = 0          -- errors this session (any kind); the debug section shows it

-- This session's latest error: { where, message, world, firstAt, lastAt, times }, or nil.
local latest = nil
local changed = false

-- The text an earlier session saved, or nil. Shown until this session has
-- an error of its own, or the player clears it.
local savedText = nil
pcall(function() savedText = PersistentDB:GetString(errorlog.KEY) end)
if type(savedText) ~= "string" or savedText == "" then
    savedText = nil
end

-- Keeps an error.
--   where   - the handler's name, e.g. "Logic", or what main.lua was
--             doing, e.g. "finding the world"
--   message - Lua's error text, which starts with the file and line,
--             e.g. "ui/grid.lua:120: attempt to index a nil value";
--             or main.lua's own words
--   now     - clock.now(), or nil if the time isn't known yet
--   world   - the world number, or nil
function errorlog.record(where, message, now, world)
    errorlog.count = errorlog.count + 1
    if latest ~= nil and latest.where == where and latest.message == message then
        latest.times = latest.times + 1
        latest.lastAt = now
    else
        latest = { where = where, message = message, world = world, firstAt = now, lastAt = now, times = 1 }
    end
    changed = true
end

-- This session's error as text, or nil: when and where, how often, then
-- Lua's message, one per line. E.g.
--   Evil Trees v0.1.0, world 204, 2026-12-14 21:03:05 UTC
--   Error in Logic, 3 times until 21:03:09. Errors that session: 5
--   ui/grid.lua:120: attempt to index a nil value
function errorlog.describe()
    if latest == nil then
        return nil
    end
    -- "x and a or b" is x ? a : b in JS.
    local world = latest.world ~= nil and tostring(latest.world) or "?"
    local times = "once"
    if latest.times > 1 then
        times = latest.times .. " times until " .. clock.formatUtc(latest.lastAt)
    end
    return "Evil Trees v" .. errorlog.version .. ", world " .. world .. ", "
        .. clock.formatDateUtc(latest.firstAt) .. " " .. clock.formatUtc(latest.firstAt) .. " UTC\n"
        .. "Error in " .. latest.where .. ", " .. times .. ". Errors that session: " .. errorlog.count .. "\n"
        .. latest.message
end

-- The error to show a player, as a list of lines: this session's, or else
-- the one an earlier session saved. nil if there is none.
function errorlog.lines()
    local text = errorlog.describe() or savedText
    if text == nil then
        return nil
    end
    local lines = {}
    -- string.gmatch loops over every match; "[^\n]+" = a run of non-newline characters.
    for line in string.gmatch(text, "[^\n]+") do
        lines[#lines + 1] = line
    end
    return lines
end

-- Forgets the error, this session's and the saved one (the settings
-- page's Clear button).
function errorlog.clear()
    latest = nil
    savedText = nil
    changed = false
    errorlog.count = 0
    pcall(function() PersistentDB:Delete(errorlog.KEY) end)
end

-- Writes the latest error to PersistentDB, if anything changed since the last save.
function errorlog.saveIfChanged()
    if not changed then
        return
    end
    changed = false
    local text = errorlog.describe()
    pcall(function() PersistentDB:SetString(errorlog.KEY, text) end)
end

return errorlog
