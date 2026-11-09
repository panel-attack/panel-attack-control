-- What the CPU measurement commands share: reading their numbers, the seeds and patterns they play,
-- and the puzzles they score against

local PuzzleSet = require("client.src.PuzzleSet")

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
function cpuRun.switches(bot)
  CPU_SWITCHES = {}
  for key, value in string.gmatch(bot:arg("set") or "", "([%w_]+)=([%w_]+)") do
    CPU_SWITCHES[key] = value
  end
end

---A number the command was given, or the default when it was not; anything else fails the command.
---@param bot ScriptBot
---@param name string
---@param default number
---@return number
function cpuRun.number(bot, name, default)
  local value = bot:arg(name)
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
function cpuRun.seed(index)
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

-- Puzzles built for situations the game's missions never reach. Never installed into the game; every
-- command that plays the missions plays these after them.
cpuRun.BUILT_MISSIONS = "tools/panelAttackControlRuntime/useCases/BuiltMissions.json"

---Every puzzle of every set in a puzzle file, in the shape HeadlessMission.all gives the game's missions, with each
---set of the file as a tier the way each set of the mission set is one. HeadlessMission only reads the game's own file,
---and a helper added to it would leave these commands unable to load in a branch that predates it.
---@param file string a path the game's filesystem can read
---@return table[] missions
local function missionsInFile(file)
  if type(Localization.init) == "function" then
    Localization:init()
  end
  local missions = {}
  local function collect(set, tier)
    for index, puzzle in ipairs(set.puzzles) do
      missions[#missions + 1] = {set = set.setName, tier = tier, index = index, name = set.setName .. "#" .. index, puzzle = puzzle}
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

---The game's missions followed by the built ones.
---@return table[] missions
function cpuRun.everyMission()
  -- Required here rather than at the top, because reading a command's numbers is not CPU machinery
  -- and a script that only wants that should not be unable to load in a branch without the missions.
  local missions = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission").all()
  for _, mission in ipairs(missionsInFile(cpuRun.BUILT_MISSIONS)) do
    missions[#missions + 1] = mission
  end

  return missions
end

---Every puzzle a command plays: the file given as --file on its own, or every mission.
---@param bot ScriptBot
---@return table[] missions
function cpuRun.allMissions(bot)
  local file = bot:arg("file")
  if not file then
    return cpuRun.everyMission()
  end
  local missions = missionsInFile(file)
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
function cpuRun.missionsMatching(bot, filter)
  local missions = cpuRun.allMissions(bot)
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
function cpuRun.thinking(budget)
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
function cpuRun.trainingPattern(width, height)
  local attackPatterns = {}
  for i = 1, 50 do
    attackPatterns[#attackPatterns + 1] = {width = width, height = height, startTime = i, metal = false, chain = false, endsChain = false}
  end

  return {delayBeforeStart = 150, delayBeforeRepeat = 900, attackPatterns = attackPatterns}
end

return cpuRun
