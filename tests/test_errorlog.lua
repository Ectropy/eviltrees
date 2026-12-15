-- core/safe.lua's error hook and core/errorlog.lua: an error in a handler is
-- logged, kept in memory, and saved as "lastError" only when asked to save.
-- Also clock.formatDateUtc, which dates the saved error.
local failures, passes = 0, 0
local function check(label, actual, expected)
  if actual == expected then passes = passes + 1
  else failures = failures + 1; print("FAIL " .. label .. ": got " .. tostring(actual) .. ", expected " .. tostring(expected)) end
end
local function has(text, part) return text ~= nil and string.find(text, part, 1, true) ~= nil end

local logged = {}
log = function(line) logged[#logged + 1] = line end
local disk, writes = {}, 0
PersistentDB = {
  GetString = function(_, k) return disk[k] end,
  SetString = function(_, k, v) disk[k] = v; writes = writes + 1 end,
  Delete = function(_, k) disk[k] = nil end,
}

---------------------------------------------------------------- dates (floats: fengari has 32-bit integers)
local clock = require("core/clock")
check("T1 the start", clock.formatDateUtc(0.0), "1970-01-01")
check("T2 leap day", clock.formatDateUtc(951782400000.0), "2000-02-29")
check("T3 the day after", clock.formatDateUtc(951868800000.0), "2000-03-01")
check("T4 last second of a year", clock.formatDateUtc(1767225599000.0), "2025-12-31")
check("T5 end of a leap year", clock.formatDateUtc(1735646400000.0), "2024-12-31")
check("T6 unknown", clock.formatDateUtc(nil), "????-??-??")

local safe = require("core/safe")
local errorlog = require("core/errorlog")
errorlog.version = "9.9.9"
local NOW = 1793945263000.0    -- 2026-11-06 06:07:43 UTC
local now = NOW
safe.setOnError(function(where, message) errorlog.record(where, message, now, 204) end)

local broken = safe.handler("Logic", function() error("boom") end)
local working = safe.handler("Logic", function(a, b) return a + b end)

---------------------------------------------------------------- nothing yet
working(1, 2)
errorlog.saveIfChanged()
check("A1 no error, no save", writes, 0)
check("A2 nothing to describe", errorlog.describe(), nil)
check("A3 nothing to show", errorlog.lines(), nil)

---------------------------------------------------------------- one error
broken()
check("B1 logged", has(logged[1], "[error] in Logic"), true)
check("B2 kept, not saved yet", writes, 0)
errorlog.saveIfChanged()
check("B3 saved once", writes, 1)
check("B4 when and where", has(disk.lastError, "Evil Trees v9.9.9, world 204, 2026-11-06 06:07:43 UTC\nError in Logic, once. Errors that session: 1\n"), true)
check("B5 Lua's message", has(disk.lastError, "boom"), true)
errorlog.saveIfChanged()
check("B6 unchanged: no second save", writes, 1)
local lines = errorlog.lines()
check("B7 shown as three lines", #lines .. "," .. lines[2], "3,Error in Logic, once. Errors that session: 1")

---------------------------------------------------------------- the same error again
now = NOW + 2000
broken(); broken()
check("C1 counted", errorlog.count, 3)
errorlog.saveIfChanged()
check("C2 one save for both", writes, 2)
check("C3 times and span", has(disk.lastError, "Error in Logic, 3 times until 06:07:45. Errors that session: 3"), true)

---------------------------------------------------------------- a different error
local other = safe.handler("LocAdded", function() local t = nil; return t.x end)
other()
errorlog.saveIfChanged()
check("D1 replaced", has(disk.lastError, "Error in LocAdded, once."), true)
check("D2 session count", has(disk.lastError, "Errors that session: 4"), true)

---------------------------------------------------------------- clearing
errorlog.clear()
check("F1 saved error gone", disk.lastError, nil)
check("F2 nothing to show", errorlog.lines(), nil)
check("F3 count back to 0", errorlog.count, 0)
errorlog.saveIfChanged()
check("F4 nothing saved after", disk.lastError, nil)

---------------------------------------------------------------- an error an earlier session saved
disk.lastError = "Evil Trees v9.9.8, world 205, 2026-11-05 10:00:00 UTC\nError in Logic, once. Errors that session: 1\nold.lua:1: old"
package.loaded["core/errorlog"] = nil      -- load it again, as a new session would
errorlog = require("core/errorlog")
check("G1 earlier error shown", errorlog.lines()[3], "old.lua:1: old")
safe.setOnError(function(where, message) errorlog.record(where, message, now, 204) end)
broken()
check("G2 this session's error wins", errorlog.lines()[3] ~= "old.lua:1: old", true)

---------------------------------------------------------------- the hook failing
safe.setOnError(function() error("hook broke") end)
broken()                          -- must not throw out of the handler
check("E1 still logged", has(logged[#logged], "[error] in Logic"), true)

print(string.format("%d passed, %d failed", passes, failures))
if failures > 0 then error("tests failed") end
