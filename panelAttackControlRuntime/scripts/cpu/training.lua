--- Measure how long a CPU survives the training menu's block pattern
--- Large Garbage by default: fifty blocks six wide and twelve tall a volley. The same seed plays the same game every run.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg seeds  How many games to play, 5 by default
--- @arg frames  The longest a game may run, 18000 by default
--- @arg level  The level it plays at, 10 by default
--- @arg width  How wide each block is, 6 by default
--- @arg height  How tall each block is, 12 by default
--- @arg start  How many seeds to skip first, 0 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")
local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")

---@class TrainingResult
---@field frames integer
---@field garbageCleared integer block panels cleared
---@field panelsCleared integer panels matched, the engine's own count
---@field chains integer chains started, counted the frame the counter passes one
---@field toppedOut integer frames the stack stood topped out
---@field worstMillis number

---One training game.
---@param name string
---@param seed integer
---@param maxFrames integer
---@param level integer
---@param attackSettings table
---@return TrainingResult
local function play(name, seed, maxFrames, level, attackSettings)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
  stack:setMaxRunsPerFrame(1)
  local attacker = match:createSimulatedStackWithSettings(attackSettings)
  match:addTarget(attacker, stack)
  match:start()
  local player = ComputerPlayer.load(name, stack, match)
  match.computerPlayers[1] = player

  local result = {frames = 0, toppedOut = 0, garbageCleared = 0, chains = 0}
  -- The engine keeps no count of block panels matched, so the call that matches them is counted
  -- here on this stack alone.
  local matchGarbagePanels = stack.matchGarbagePanels
  stack.matchGarbagePanels = function(self, garbagePanels, ...)
    result.garbageCleared = result.garbageCleared + #garbagePanels
    return matchGarbagePanels(self, garbagePanels, ...)
  end
  local chaining = false
  for _ = 1, maxFrames do
    HeadlessMatch.runFrame(match)
    result.frames = result.frames + 1
    local inChain = (stack.chain_counter or 0) > 1
    if inChain and not chaining then
      result.chains = result.chains + 1
    end
    chaining = inChain
    if stack:isToppedOut() then
      result.toppedOut = result.toppedOut + 1
    end
    if match:hasEnded() then
      break
    end
  end
  result.panelsCleared = stack.panels_cleared or 0
  result.worstMillis = player.thinkBudget:worst() * 1000

  return result
end

return function(bot)
  local name = bot:getArg("cpu")
  local seedCount = cpuRun.getNumberArg(bot, "seeds", 5)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 18000)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local width = cpuRun.getNumberArg(bot, "width", 6)
  local height = cpuRun.getNumberArg(bot, "height", 12)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  local attackSettings = cpuRun.createBasicTrainingMode(width, height)

  bot:log(string.format("%s in training, level %d, blocks %dx%d, up to %d frames a game", name, level, width, height, maxFrames))
  quietLogging.runQuietly(function()
    local totalFrames, totalCleared, worst = 0, 0, 0
    local started = love.timer.getTime()
    for offset = 1, seedCount do
      local seed = cpuRun.getSeed(startIndex + offset)
      local result = play(name, seed, maxFrames, level, attackSettings)
      totalFrames, totalCleared = totalFrames + result.frames, totalCleared + result.garbageCleared
      worst = math.max(worst, result.worstMillis)
      bot:log(string.format("seed %d: %d frames (%.1fs), block=%d panels=%d chains=%d toppedOut=%d worst=%.1fms", seed,
                            result.frames, result.frames / 60, result.garbageCleared, result.panelsCleared, result.chains,
                            result.toppedOut, result.worstMillis))
    end
    bot:log(string.format("%s over %d games: mean %.0f frames (%.1fs), block=%d, worst=%.1fms (%.0fs)", name, seedCount,
                          totalFrames / seedCount, totalFrames / seedCount / 60, totalCleared, worst, love.timer.getTime() - started))
  end)
end
