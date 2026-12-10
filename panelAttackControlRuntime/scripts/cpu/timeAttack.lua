--- Score a CPU over two-minute time attack games
--- The real time attack rules, including the countdown and early top-outs, over the same seeds every run.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg seeds  How many games to play, 5 by default
--- @arg level  The level it plays at, 10 by default
--- @arg start  How many seeds to skip first, 0 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")
local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")

---Plays one time attack to its engine-defined end and reports the final score.
---@param bot ScriptBot
---@param name string
---@param seed integer
---@param level integer
---@return integer score
local function play(bot, name, seed, level)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TIME_ATTACK)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
  stack:setMaxRunsPerFrame(1)
  match:start()
  local player = ComputerPlayer.load(name, stack, match)
  match.computerPlayers[1] = player
  for _ = 1, 8000 do
    HeadlessMatch.runFrame(match)
    if match:hasEnded() then
      bot:log(string.format("TIME_ATTACK name=%s seed=%d score=%d stopwatch=%d toppedOut=%s worst=%.2fms",
        name, seed, stack.score, stack.stopWatch, tostring(stack.game_over_clock > 0), player.thinkBudget:worst() * 1000))
      return stack.score
    end
  end
  error("Time attack did not end within two minutes plus countdown allowance", 0)
end

return function(bot)
  local name = bot:getArg("cpu")
  local seeds = cpuRun.getNumberArg(bot, "seeds", 5)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  if seeds <= 0 or seeds % 1 ~= 0 then
    bot:fail("--seeds must be a positive whole number")
  end

  quietLogging.runQuietly(function()
    local total = 0
    for offset = 1, seeds do
      total = total + play(bot, name, cpuRun.getSeed(startIndex + offset), level)
    end
    bot:log(string.format("TIME_ATTACK_TOTAL name=%s games=%d level=%d total=%d mean=%.1f",
      name, seeds, level, total, total / seeds))
  end)
end
