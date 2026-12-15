--[[
    core/errorlog.lua
    -----------------
    Keeps the latest error from an event handler (see core/safe.lua) and
    saves it to PersistentDB under the key "lastError", so an error from a
    beta session can be read afterwards, even if the console was closed:
        python scripts/read_plugin_log.py --key lastError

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

-- The latest error: { where, message, world, firstAt, lastAt, times }, or nil.
local latest = nil
local changed = false

-- Keeps an error.
--   where   - the handler's name, e.g. "Logic"
--   message - Lua's error text, which starts with the file and line,
--             e.g. "ui/grid.lua:120: attempt to index a nil value"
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

-- The saved text: a line about when and where, then Lua's message. E.g.
--   v0.1.0, W204: error in Logic, 3 times, 21:03:05 to 21:03:09 UTC (5 errors this session)
--   ui/grid.lua:120: attempt to index a nil value
function errorlog.describe()
    if latest == nil then
        return nil
    end
    -- "x and a or b" is x ? a : b in JS.
    local world = latest.world ~= nil and ("W" .. tostring(latest.world)) or "W?"
    local times = latest.times == 1 and "once" or (latest.times .. " times")
    return "v" .. errorlog.version .. ", " .. world .. ": error in " .. latest.where .. ", " .. times
        .. ", " .. clock.formatUtc(latest.firstAt) .. " to " .. clock.formatUtc(latest.lastAt) .. " UTC"
        .. " (" .. errorlog.count .. " errors this session)\n" .. latest.message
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
