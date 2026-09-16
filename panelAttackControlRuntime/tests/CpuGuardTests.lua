local CpuGuard = require("tools.panelAttackControlRuntime.scripts.league.CpuGuard")

-- A decision that fails is one idle frame, never the end of the client: the headless arena skips a
-- failed decision and plays on, and the online arena holds a CPU to the same rule or the two
-- measure different games. A CPU that fails every frame idles, and is said so once per run of them.
local guard = CpuGuard.new("idle")

local input, failure = guard:decide(function() return "swap" end)
assert(input == "swap" and failure == nil, "a decision that succeeds is returned as is")

input, failure = guard:decide(function() error("the swap was refused", 0) end)
assert(input == "idle", "a decision that fails is an idle frame")
assert(failure == "the swap was refused", "and the first failure is reported so it can be logged")

input, failure = guard:decide(function() error("the swap before frame 2 was refused", 0) end)
assert(input == "idle" and failure == nil, "the frames after it in the same run are not reported again")
assert(guard.failedFrames == 2 and guard.lastFailure == "the swap before frame 2 was refused")

for _ = 1, 10000 do
  input = guard:decide(function() error("still failing", 0) end)
end
assert(input == "idle", "however long it goes on, a failing CPU idles rather than ending anything")

input, failure = guard:decide(function() return "left" end)
assert(input == "left" and guard.failedFrames == 0, "a success ends the run")
input, failure = guard:decide(function() error("again", 0) end)
assert(failure == "again", "and the next failure after it is reported")
