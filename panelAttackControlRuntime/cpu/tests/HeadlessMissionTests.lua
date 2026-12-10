local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

-- The mission set is what a CPU is measured against, so the runner has to hand
-- back every puzzle in it rather than whichever ones happened to parse.
local missions = HeadlessMission.loadGameMissions()
assert(#missions == 187, "the mission set holds 187 puzzles, the runner found " .. #missions)
for _, mission in ipairs(missions) do
  assert(mission.puzzle, "every mission has to carry its puzzle")
  assert(mission.set ~= nil, "every mission has to say which set it came from")
  assert(mission.set ~= "", "every mission has to say which set it came from")
  assert(mission.index >= 1, "every mission has to keep its position within that set")
end

---@param name string
---@return MissionPuzzle
local function missionNamed(name)
  for _, mission in ipairs(missions) do
    if mission.name == name then
      return mission
    end
  end

  error("no mission named " .. name)
end

-- The one measurement that makes the rest of the numbers worth anything. Each puzzle ships with the
-- input string a person actually solved it with, so a runner that cannot reproduce those is
-- measuring something other than the game, and every CPU score it prints is fiction.
local combo = missionNamed("puzzle_set_name_beginner_combos#1")
local replayed = HeadlessMission.attempt(combo.puzzle,
                                       function(_, stack) return HeadlessMission.newSolutionPlayer(combo.puzzle, stack) end)
assert(replayed.solved, "the recorded solution of " .. combo.name .. " has to solve it, got " .. replayed.reason)

-- and the other half of the same measurement: a runner that reports everything as solved would pass
-- the check above without being able to tell a solution from a board left untouched
-- A computer player that answers idle every frame: a CPU says it did not move by returning the input that means it.
local function idlePlayer(stack)
  local implementation = {
    name = "idle",
    getInput = function() return KeyDataEncoding.idle end,
    setConfig = function() end,
    getConfigs = function() return {Idle = {}} end,
  }

  return ComputerPlayer(implementation.name, "Idle", stack, implementation)
end

local idle = HeadlessMission.attempt(combo.puzzle, function(_, stack) return idlePlayer(stack) end, 600)
assert(not idle.solved, "doing nothing must not count as solving " .. combo.name)

-- A CPU's score has to mean the same thing every time it is measured, or a change cannot be
-- told apart from the noise of the harness.
local again = HeadlessMission.attempt(combo.puzzle,
                                    function(_, stack) return HeadlessMission.newSolutionPlayer(combo.puzzle, stack) end)
assert(again.solved == replayed.solved, "the same puzzle driven the same way has to end the same way")
assert(again.frames == replayed.frames, "the same puzzle driven the same way has to take as long")

-- A named computer player is built the way a client builds one, on the puzzle's own match and
-- stack, and held to the game's limits.
local named = HeadlessMission.attempt(combo.puzzle,
                                    function(match, stack) return HeadlessMission.loadPlayer("DummyCpu", match, stack) end, 600)
assert(not named.solved, "a player that presses swap and down every frame is not expected to solve a puzzle in ten seconds")
assert(cpuRun.getThinkingSpent(HeadlessMission.lastThinkBudget) >= 0,
       "the thinking a named player did is reported after the puzzle")

