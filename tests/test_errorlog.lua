-- core/safe.lua's error hook and core/errorlog.lua: an error in a handler is
-- logged, kept in memory, and saved as "lastError" only when asked to save.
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
}

local safe = require("core/safe")
local errorlog = require("core/errorlog")
errorlog.version = "9.9.9"
local NOW = 1793945263000.0    -- 06:07:43 UTC (a float: fengari has 32-bit integers)
local now = NOW
safe.setOnError(function(where, message) errorlog.record(where, message, now, 204) end)

local broken = safe.handler("Logic", function() error("boom") end)
local working = safe.handler("Logic", function(a, b) return a + b end)

---------------------------------------------------------------- nothing yet
working(1, 2)
errorlog.saveIfChanged()
check("A1 no error, no save", writes, 0)
check("A2 nothing to describe", errorlog.describe(), nil)

---------------------------------------------------------------- one error
broken()
check("B1 logged", has(logged[1], "[error] in Logic"), true)
check("B2 kept, not saved yet", writes, 0)
errorlog.saveIfChanged()
check("B3 saved once", writes, 1)
check("B4 where", has(disk.lastError, "v9.9.9, W204: error in Logic, once, 06:07:43 to 06:07:43 UTC"), true)
check("B5 Lua's message", has(disk.lastError, "boom"), true)
errorlog.saveIfChanged()
check("B6 unchanged: no second save", writes, 1)

---------------------------------------------------------------- the same error again
now = NOW + 2000
broken(); broken()
check("C1 counted", errorlog.count, 3)
errorlog.saveIfChanged()
check("C2 one save for both", writes, 2)
check("C3 times and span", has(disk.lastError, "3 times, 06:07:43 to 06:07:45 UTC (3 errors this session)"), true)

---------------------------------------------------------------- a different error
local other = safe.handler("LocAdded", function() local t = nil; return t.x end)
other()
errorlog.saveIfChanged()
check("D1 replaced", has(disk.lastError, "error in LocAdded, once"), true)
check("D2 session count", has(disk.lastError, "(4 errors this session)"), true)

---------------------------------------------------------------- the hook failing
safe.setOnError(function() error("hook broke") end)
broken()                          -- must not throw out of the handler
check("E1 still logged", has(logged[#logged], "[error] in Logic"), true)

print(string.format("%d passed, %d failed", passes, failures))
if failures > 0 then error("tests failed") end
