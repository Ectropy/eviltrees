--[[
    core/safe.lua
    -------------
    Two small helpers for calling code that might throw an error.

    The plugin API is new and some calls can fail (e.g. reading an interface
    that isn't loaded yet). Lua's pcall ("protected call") runs a function and
    catches any error, like try/catch in JS.
]]

local safe = {}

-- Runs fn and returns its result, or nil if it threw an error.
-- JS equivalent: try { return fn() } catch { return undefined }
function safe.try(fn)
    local ok, result = pcall(fn)
    if ok then
        return result
    end
    return nil
end

-- Called as onError(name, message) after a handler's error is logged.
-- main.lua sets it (safe.setOnError) to keep the error in core/errorlog.lua.
-- It's a setter, not a require: core/clock.lua uses this file, so this file
-- can't use errorlog (which uses clock) without a require loop.
local onError = nil

function safe.setOnError(fn)
    onError = fn
end

-- Wraps an event handler so that an error is logged instead of being lost.
-- "..." means "whatever arguments the event passes", forwarded unchanged.
function safe.handler(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then
            local message = tostring(err)
            log("[error] in " .. name .. ": " .. message)
            if onError ~= nil then
                -- Also protected: a failure while keeping the error must not escape.
                pcall(onError, name, message)
            end
        end
    end
end

return safe
