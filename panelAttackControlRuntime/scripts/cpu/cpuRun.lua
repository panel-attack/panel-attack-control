-- What the CPU measurement commands share: reading their numbers, the seeds and patterns they play, the puzzles they
-- score against, and starting the matches they play: a challenge stage, a puzzle and a saved replay

local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local ChallengeMode = require("client.src.ChallengeMode")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local ReplayV3 = require("common.data.ReplayV3")
local json = require("common.lib.dkjson")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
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

---A puzzle's match at a level, started, its attack pattern seated: the way the game's mission runner plays it.
---@param puzzle Puzzle
---@param level integer
---@return Match match
---@return Stack stack the puzzle's stack
function cpuRun.startPuzzleMatch(puzzle, level)
  local match = Match(puzzle:toPanelSource(false), puzzle:toGameMode().matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(level), true, "controller")
  cpuRun.seatAttacker(match, stack, puzzle)
  stack:setMaxRunsPerFrame(1)
  match:start()

  return match, stack
end

---A challenge stage's match on a seed, started, wired the way the client wires it: the stage's attack pattern sends at
---the player's stack, and what the stack sends wears the stage's health down. No player is seated yet.
---@param seed integer
---@param stage table a stage as ChallengeMode builds it
---@return Match match
---@return Stack stack the player's stack
---@return table challenger the stage's SimulatedStack
function cpuRun.startChallengeMatch(seed, stage)
  local match = Match(GeneratorSource(seed, true), GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE).matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
  stack:setMaxRunsPerFrame(1)
  local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
  match:addTarget(challenger, stack)
  match:addTarget(stack, challenger)
  match:start()

  return match, stack, challenger
end

---A two-stack match on a seed, started: both stacks are dealt the same panels at the same level, each sends to the
---other, and every stack runs one frame a run. No player is seated yet.
---@param seed integer
---@param level LevelData both stacks' level, LevelPresets.getModern's or one changed from it
---@param modeId GameModeID? two player versus by default
---@return Match match
---@return Stack left
---@return Stack right
function cpuRun.startVersusMatch(seed, level, modeId)
  local match = Match(GeneratorSource(seed, true), GameModes.getPreset(modeId or GameModes.IDs.TWO_PLAYER_VS).matchRules)
  local left = match:createStackWithSettings(level, false, "controller")
  local right = match:createStackWithSettings(level, false, "controller")
  left:setMaxRunsPerFrame(1)
  right:setMaxRunsPerFrame(1)
  match:addTarget(left, right)
  match:addTarget(right, left)
  match:start()

  return match, left, right
end

---The stage the command was given as --stage, of the challenge difficulty given as --difficulty, or the first stage of
---the run's difficulty.
---@param bot ScriptBot
---@return table stage as ChallengeMode builds it
function cpuRun.getStageArg(bot)
  local difficulty = cpuRun.getNumberArg(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY)

  return ChallengeMode.createStages(ChallengeMode, difficulty)[cpuRun.getNumberArg(bot, "stage", 1)]
end

---The text of a saved replay, from a path the process can open or one under the save directory; nil when neither has it.
---@param path string
---@return string?
function cpuRun.readReplayText(path)
  return diskFiles.readFile(path) or (love.filesystem.read(path))
end

---The saved replay at a path, read as cpuRun.readReplayText reads it; fails the command where it cannot be read or is
---not a replay.
---@param bot ScriptBot
---@param path string
---@return ReplayV3 replay
function cpuRun.loadReplay(bot, path)
  local text = cpuRun.readReplayText(path)
  if not text then
    bot:fail("cannot read " .. path)
  end
  local data = json.decode(text)
  local replay = data and ReplayV3.createFromTable(data, true)
  if not replay then
    bot:fail(path .. " is not a replay")
  end

  return replay --[[@as ReplayV3]]
end

---A saved replay's match, built and started, every stack running one frame a run.
---@param replay ReplayV3
---@return Match
function cpuRun.startReplayMatch(replay)
  local match = Match.createFromReplay(replay)
  for _, each in ipairs(match.stacks) do
    if each.setMaxRunsPerFrame then
      each:setMaxRunsPerFrame(1)
    end
  end
  match:start()

  return match
end

-- The frames a CPU may think, at its usual allowance a frame, before its first input on a mission that waits for one.
cpuRun.THINK_ALLOWANCE_FRAMES = 60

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
---@return MissionPuzzle[] missions
function cpuRun.loadEveryMission(cpu)
  local missions = HeadlessMission.loadGameMissions()
  for _, file in ipairs(cpuRun.listMissionFiles(cpu)) do
    for _, mission in ipairs(HeadlessMission.loadMissionsFromFile(file)) do
      missions[#missions + 1] = mission
    end
  end

  return missions
end

---Every puzzle a command plays: the file given as --file on its own, or every mission.
---@param bot ScriptBot
---@return MissionPuzzle[] missions
function cpuRun.loadMissionsToPlay(bot)
  local file = bot:getArg("file")
  if not file then
    return cpuRun.loadEveryMission(bot:getArg("cpu"))
  end
  local missions = HeadlessMission.loadMissionsFromFile(file)
  if #missions == 0 then
    bot:fail("no puzzles in " .. file)
  end

  return missions
end

---The first mission the command plays whose name contains the text; fails the command when none does.
---@param bot ScriptBot
---@param fragment string
---@return MissionPuzzle
function cpuRun.findMission(bot, fragment)
  local found = nil
  for _, mission in ipairs(cpuRun.loadMissionsToPlay(bot)) do
    if string.find(mission.name, fragment, 1, true) then
      found = mission
      break
    end
  end
  if not found then
    bot:fail("no mission matches " .. fragment)
  end

  return found --[[@as MissionPuzzle]]
end

---The missions a run plays: every one whose name, set or tier contains the filter, or all of them
---when the command was given none. A filter that matches nothing fails the command rather than
---quietly scoring a CPU against an empty suite. With --file, the puzzles are that file's instead of
---every mission.
---@param bot ScriptBot
---@param filter string?
---@return MissionPuzzle[] missions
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

---The pass counter of a CPU built on the state-based CPU's board, nil for any other.
---@param cpu string a folder under common/engine/computerPlayers
---@return integer?
function cpuRun.getBoardPasses(cpu)
  local found, board = pcall(require, "common.engine.computerPlayers." .. cpu .. ".Board")
  if found and type(board) == "table" and type(board.passes) == "number" then
    return board.passes
  end

  return nil
end

---Logs each name's share of the total, a line each, the largest first.
---@param bot ScriptBot
---@param counts table<string, integer> how many each name counted
---@param total integer what the shares are of
---@param limit integer? the most lines logged, every name's by default
function cpuRun.logShares(bot, counts, total, limit)
  local rows = {}
  for name, count in pairs(counts) do
    rows[#rows + 1] = {name = name, count = count}
  end
  table.sort(rows, function(a, b)
    return a.count > b.count
  end)
  for index, row in ipairs(rows) do
    if limit and index > limit then
      break
    end
    bot:log(string.format("  %5.1f%%  %s", row.count / math.max(total, 1) * 100, row.name))
  end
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
