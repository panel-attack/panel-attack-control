-- What the CPU measurement commands share: reading their numbers, the seeds and patterns they play,
-- and the puzzles they score against

local KeyDataEncoding = require("common.data.KeyDataEncoding")
local PuzzleSet = require("client.src.PuzzleSet")
-- The game's guard on what a player cannot see, in a checkout that has it: an older one plays without the check.
local hasUnseenGuard, UnseenGuard = pcall(require, "client.tests.StateBasedCPUUnseenGuard")

local cpuRun = {}

-- every runner's seeds start here, so a game with the same index is the same game in any of them
local FIRST_SEED = 20260826
local SEED_STEP = 101

-- The challenge run's shape: the first difficulty played at level 10, and how many continues a run
-- may spend. Here rather than in the command, so the run being watched is the run being measured.
cpuRun.CHALLENGE_DIFFICULTY = 6
cpuRun.CHALLENGE_CONTINUES = 10

---Sets the switches a CPU under ablation reads from the global CPU_SWITCHES, from --set as NAME=VALUE pairs separated
---by commas: the shared game is one process, so they cannot come from the environment. None given clears them.
---@param bot ScriptBot
function cpuRun.applySwitches(bot)
  CPU_SWITCHES = {}
  for key, value in string.gmatch(bot:getArg("set") or "", "([%w_]+)=([%w_]+)") do
    CPU_SWITCHES[key] = value
  end
end

---A number the command was given, or the default when it was not; anything else fails the command.
---@param bot ScriptBot
---@param name string
---@param default number
---@return number
function cpuRun.getNumberArg(bot, name, default)
  local value = bot:getArg(name)
  if value == nil then
    return default
  end
  local number = tonumber(value)
  if not number then
    bot:fail("--" .. name .. " must be a number, got " .. value)
  end

  return number --[[@as number]]
end

---The seed of a run's nth game.
---@param index integer
---@return integer
function cpuRun.getSeed(index)
  return FIRST_SEED + index * SEED_STEP
end

---Seats the stack that sends a puzzle's attack pattern at the puzzle's stack, the way the game seats it for a puzzle
---with one. Does nothing for a puzzle without one, or on a game branch whose puzzles cannot carry one. Call it before
---match:start().
---@param match table
---@param stack table the puzzle's stack
---@param puzzle table
function cpuRun.seatAttacker(match, stack, puzzle)
  local attackSettings = puzzle.attackSettings and puzzle:attackSettings()
  if attackSettings then
    local attacker = match:createSimulatedStackWithSettings(attackSettings)
    attacker:setMaxRunsPerFrame(1)
    match:addTarget(attacker, stack)
  end
end


-- The frames a CPU may think, at its usual allowance a frame, before its first input on a mission that waits for one.
cpuRun.THINK_ALLOWANCE_FRAMES = 60

---The level a set's name asks its missions to be played at, " at level 8" at its end; nil for the usual level.
---@param setName string
---@return integer?
local function getLevelAskedBy(setName)
  return tonumber(string.match(setName, " at level (%d+)$"))
end

---Every puzzle of every set in a puzzle file, in the shape HeadlessMission.loadGameMissions gives the game's missions, with each
---set of the file as a tier the way each set of the mission set is one. HeadlessMission only reads the game's own file,
---and a helper added to it would leave these commands unable to load in a branch that predates it.
---@param file string a path the game's filesystem can read
---@return table[] missions
local function loadMissionsFromFile(file)
  if type(Localization.init) == "function" then
    Localization:init()
  end
  local missions = {}
  local function collect(set, tier)
    for index, puzzle in ipairs(set.puzzles) do
      missions[#missions + 1] = {set = set.setName, tier = tier, index = index, name = set.setName .. "#" .. index, puzzle = puzzle,
                                 level = getLevelAskedBy(set.setName)}
    end
    for _, subset in ipairs(set.puzzleSets) do
      collect(subset, tier == "" and subset.setName or tier)
    end
  end
  for _, set in ipairs(PuzzleSet.loadFromFile(file) or {}) do
    collect(set, set.setName)
  end

  return missions
end

---The folder in the game checkout a CPU keeps missions of its own in.
---@param cpu string a folder under common/engine/computerPlayers
---@return string
function cpuRun.getMissionFolder(cpu)
  return "client/tests/" .. cpu .. "Missions"
end

-- Puzzles built for situations the game's missions never reach, kept with the state-based CPU's missions: the debugger
-- finishes cut puzzles into it.
cpuRun.BUILT_MISSIONS = cpuRun.getMissionFolder("StateBasedCPU") .. "/BuiltMissions.json"

---The puzzle files played after the game's missions: every one in the CPU's mission folder, none for a CPU without one.
---@param cpu string?
---@return string[] files
function cpuRun.listMissionFiles(cpu)
  local folder = cpu and cpuRun.getMissionFolder(cpu)
  if not folder or not love.filesystem.getInfo(folder, "directory") then
    return {}
  end
  local files = {}
  for _, item in ipairs(love.filesystem.getDirectoryItems(folder)) do
    if string.find(item, "%.json$") then
      files[#files + 1] = folder .. "/" .. item
    end
  end
  table.sort(files)

  return files
end

---The game's missions followed by the CPU's own.
---@param cpu string? a folder under common/engine/computerPlayers
---@return table[] missions
function cpuRun.loadEveryMission(cpu)
  -- Required here rather than at the top, because reading a command's numbers is not CPU machinery
  -- and a script that only wants that should not be unable to load in a branch without the missions.
  local missions = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission").loadGameMissions()
  for _, file in ipairs(cpuRun.listMissionFiles(cpu)) do
    for _, mission in ipairs(loadMissionsFromFile(file)) do
      missions[#missions + 1] = mission
    end
  end

  return missions
end

---Every puzzle a command plays: the file given as --file on its own, or every mission.
---@param bot ScriptBot
---@return table[] missions
function cpuRun.loadMissionsToPlay(bot)
  local file = bot:getArg("file")
  if not file then
    return cpuRun.loadEveryMission(bot:getArg("cpu"))
  end
  local missions = loadMissionsFromFile(file)
  if #missions == 0 then
    bot:fail("no puzzles in " .. file)
  end

  return missions
end

---The missions a run plays: every one whose name, set or tier contains the filter, or all of them
---when the command was given none. A filter that matches nothing fails the command rather than
---quietly scoring a CPU against an empty suite. With --file, the puzzles are that file's instead of
---every mission.
---@param bot ScriptBot
---@param filter string?
---@return table[] missions
function cpuRun.loadMissionsMatching(bot, filter)
  local missions = cpuRun.loadMissionsToPlay(bot)
  if not filter then
    return missions
  end

  local kept = {}
  for _, mission in ipairs(missions) do
    -- a fragment of a puzzle's name counts too, so one board of a tier can be run on its own
    if mission.name == filter or string.find(mission.name, filter, 1, true)
    or string.find(mission.set, filter, 1, true)
    or string.find(mission.tier, filter, 1, true) then
      kept[#kept + 1] = mission
    end
  end
  if #kept == 0 then
    bot:fail("no mission matches " .. filter)
  end

  return kept
end

---What the checks every mission is played under found: swaps the engine refused, frames that left more presses inside
---the input window than the budget allows, and, on a mission that waits for the first input or swap, the frames the CPU
---thought before its first input and whether that was past the allowance. And where it read what a player cannot see
---while it thought (client/tests/StateBasedCPUUnseenGuard).
---@class MissionChecks
---@field refusedSwaps integer
---@field overBudget integer
---@field thought integer
---@field late boolean
---@field unseenReads UnseenReads

---Checks before a mission is played, all clear.
---@return MissionChecks
function cpuRun.newChecks()
  return {refusedSwaps = 0, overBudget = 0, thought = 0, late = false, unseenReads = {count = 0, sites = {}}}
end

---Counts into checks what a CPU seated on a mission pressed that the game refused or the budget did not allow, and, when
---the mission waits for its first input or swap, how long it thought before its first input. Thinking starts on frame 2,
---frames 0 and 1 setting the match up. A player with an implementation has its reads of the unseen counted too.
---@param player table the computer player
---@param match table
---@param stack table the mission's stack
---@param checks MissionChecks
---@return table player
function cpuRun.attachChecks(player, match, stack, checks)
  if hasUnseenGuard and player.implementation then
    UnseenGuard.watch(player, match, stack, checks.unseenReads)
  end
  stack:connectSignal("swapDenied", checks, function()
    checks.refusedSwaps = checks.refusedSwaps + 1
  end)
  local delay = stack.behaviours.delaySimulationUntil
  local waiting = delay == "firstInput" or delay == "firstSwap"
  local run = player.run
  player.run = function(self, playing)
    if waiting and playing.clock > 1 then
      checks.thought = checks.thought + 1
      checks.late = checks.thought > cpuRun.THINK_ALLOWANCE_FRAMES
    end
    run(self, playing)
    if waiting and playing.confirmedInput[#playing.confirmedInput] ~= KeyDataEncoding.idle then
      waiting = false
    end
    -- beta's computer players keep no input budget
    if self.inputBudget then
      self.inputBudget:forget(playing.clock)
      if self.inputBudget:count() > self.inputBudget.limit then
        checks.overBudget = checks.overBudget + 1
      end
    end
  end

  return player
end

---A run's tally, a line per name in name order.
---@param bot ScriptBot
---@param tally table<string, {solved: integer, attempted: integer}>
---@param title string
function cpuRun.reportTally(bot, tally, title)
  local names = {}
  for name in pairs(tally) do
    names[#names + 1] = name
  end
  table.sort(names)

  bot:log(title)
  for _, name in ipairs(names) do
    bot:log(string.format("  %-52s %2d/%2d", name, tally[name].solved, tally[name].attempted))
  end
end

---What a computer player's ThinkBudget spent. The StateBasedCPU line's ThinkBudget names its readings differently
---from beta's, and the league still measures that line's entries.
---@param budget ThinkBudget
---@return number totalSeconds
---@return number longestSeconds
---@return integer overrunFrames
function cpuRun.getThinkingSpent(budget)
  if budget.totalThinkingSeconds then
    return budget:totalThinkingSeconds(), budget:longestThinkingSeconds(), budget:overrunFrameCount()
  end

  return budget:charged(), budget:worst(), budget:overruns()
end

---The attack settings the training menu builds for its named patterns: a volley of fifty blocks,
---one a frame, after a delay, repeated after a longer one. Shared, so that the command which traces
---a training game plays the same pattern as the command which scored it - a trace that explains a
---score it did not actually measure is worth less than no trace at all.
---@param width integer
---@param height integer
---@return table
function cpuRun.createBasicTrainingMode(width, height)
  local attackPatterns = {}
  for i = 1, 50 do
    attackPatterns[#attackPatterns + 1] = {width = width, height = height, startTime = i, metal = false, chain = false, endsChain = false}
  end

  return {delayBeforeStart = 150, delayBeforeRepeat = 900, attackPatterns = attackPatterns}
end

return cpuRun
