--- Measure how much garbage a CPU sends a minute in vs self
--- One stack with its garbage sent back to itself. The same seed plays the same game every run, so two runs that differ
--- are a determinism bug.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg seeds  How many games to play, 5 by default
--- @arg frames  The longest a game may run, 7200 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg level  The level it plays at, 10 by default
--- @arg seed  One seed to play instead of the numbered ones, such as a seed a test or a trace names
--- @arg replay  Set to save each game as a replay under this identity's replays folder, playable from the game's replay browser
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")
local Stack = require("common.engine.Stack")
local ReplayV3 = require("common.data.ReplayV3")
local consts = require("common.engine.consts")
local fileUtils = require("client.src.FileUtils")
local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")
-- The analytics table the client scores a combo by, which checkMatches only puts on Stack in a
-- checkout carrying the CPU work. Said here rather than where it is called, so a checkout without it
-- names what is missing instead of failing on a nil upvalue partway through a run.
local garbageLinesForCombo = Stack.getEstimatedGarbageLinesForCombo
assert(garbageLinesForCombo, "this checkout's Stack has no getEstimatedGarbageLinesForCombo")

-- Below this many rows the board is one the CPU could afford to raise on.
local LOW_ROWS = 8

---How many rows hold a panel or a block.
---@param stack Stack
---@return integer
local function countOccupiedRows(stack)
  local rows = 0
  for row = 1, stack.height do
    for col = 1, stack.width do
      if stack.panels[row][col].color ~= 0 then
        rows = rows + 1
        break
      end
    end
  end

  return rows
end

---Lines of garbage sent, close to the client's analytics: a chain is a line per row it grew, a shock
---block one line, and a combo block the analytics table's fraction of a line for the combo one
---wider than the block. A combo big enough to send two blocks is read as two smaller combos.
---@param stack Stack
---@return number lines
---@return integer chains
local function countLinesSent(stack)
  local lines, chains = 0, 0
  for _, garbage in ipairs(stack.outgoingGarbage.history) do
    if garbage.isChain then
      lines = lines + garbage.height
      chains = chains + 1
    elseif garbage.isMetal then
      lines = lines + garbage.height
    else
      -- A combo of n panels sends a block n - 1 wide.
      lines = lines + garbageLinesForCombo(garbage.width + 1) * garbage.height
    end
  end

  return lines, chains
end

---@class VsSelfResult
---@field frames integer
---@field lines number
---@field chains integer
---@field meanRows number
---@field lowShare number share of frames the board held fewer than LOW_ROWS rows
---@field raising integer frames the stack was manually raising
---@field toppedOut integer frames the stack stood topped out
---@field worstMillis number
---@field replayPath string? where the game was written as a replay, when it was

---Writes the game as a replay the game's replay browser lists, and returns where it went.
---@param match Match
---@param name string
---@param seed integer
---@param level integer
---@return string path
local function saveReplay(match, name, seed, level)
  local replay = match:createNewReplay()
  replay:setDuration(match.clock)
  replay:setTimestamp(os.time())
  replay.metadata.gameModeName = "vsSelf"
  replay.metadata.stacks[1] = {
    stackIndex = 1,
    renderIndex = 1,
    characterId = consts.RANDOM_CHARACTER_SPECIAL_VALUE,
    panelId = "",
    name = string.format("%s-seed%d", name, seed),
    publicId = -1,
    wins = 0,
    level = level,
  }
  ReplayV3.finalizeReplay(match, replay)
  fileUtils.saveReplay(replay)

  return love.filesystem.getSaveDirectory() .. "/" .. replay:generatePath("/") .. "/" .. replay:generateFileName() .. ".json"
end

---One vs self game.
---@param name string
---@param seed integer
---@param maxFrames integer
---@param level integer
---@param saving boolean whether to write the game as a replay
---@return VsSelfResult
local function play(name, seed, maxFrames, level, saving)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_VS_SELF)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
  stack:setMaxRunsPerFrame(1)
  match:addTarget(stack, stack)
  match:start()
  local player = ComputerPlayer.load(name, stack, match)
  match.computerPlayers[1] = player

  local result = {frames = 0, rowsSum = 0, lowFrames = 0, raising = 0, toppedOut = 0}
  for _ = 1, maxFrames do
    HeadlessMatch.runFrame(match)
    result.frames = result.frames + 1
    local rows = countOccupiedRows(stack)
    result.rowsSum = result.rowsSum + rows
    if rows < LOW_ROWS then
      result.lowFrames = result.lowFrames + 1
    end
    if stack.manual_raise then
      result.raising = result.raising + 1
    end
    if stack:isToppedOut() then
      result.toppedOut = result.toppedOut + 1
    end
    if match:hasEnded() then
      break
    end
  end
  result.lines, result.chains = countLinesSent(stack)
  result.meanRows = result.rowsSum / result.frames
  result.lowShare = result.lowFrames / result.frames
  result.worstMillis = player.thinkBudget:worst() * 1000
  if saving then
    result.replayPath = saveReplay(match, name, seed, level)
  end

  return result
end

return function(bot)
  local name = bot:getArg("cpu")
  local seedCount = cpuRun.getNumberArg(bot, "seeds", 5)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 7200)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local saving = bot:getArg("replay", "") ~= ""

  bot:log(string.format("%s vs self, level %d, up to %d frames a game", name, level, maxFrames))
  quietLogging.runQuietly(function()
    local totalLines, totalFrames, worst = 0, 0, 0
    local started = love.timer.getTime()
    for offset = 1, seedCount do
      local seed = bot:getArg("seed") and tonumber(bot:getArg("seed")) or cpuRun.getSeed(startIndex + offset)
      local result = play(name, seed, maxFrames, level, saving)
      if result.replayPath then
        bot:log("replay: " .. result.replayPath)
      end
      totalLines, totalFrames = totalLines + result.lines, totalFrames + result.frames
      worst = math.max(worst, result.worstMillis)
      bot:log(string.format("seed %d: %d frames, lines=%.1f gpm=%.1f chains=%d meanRows=%.1f under%d=%.0f%% raising=%d "
                            .. "toppedOut=%d worst=%.1fms",
                            seed, result.frames, result.lines, result.lines / (result.frames / 3600), result.chains,
                            result.meanRows, LOW_ROWS, 100 * result.lowShare, result.raising, result.toppedOut,
                            result.worstMillis))
    end
    bot:log(string.format("%s over %d games: gpm=%.1f, %.1f lines in %.1f minutes, worst=%.1fms (%.0fs)", name, seedCount,
                          totalLines / (totalFrames / 3600), totalLines, totalFrames / 3600, worst, love.timer.getTime() - started))
  end)
end
