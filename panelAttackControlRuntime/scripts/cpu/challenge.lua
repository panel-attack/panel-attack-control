--- Measure how far a CPU gets through challenge mode on a number of continues
--- Plays the game's own stages for a difficulty in order: a stage lost costs a continue and is played again on a new seed, and the run ends when the last stage is beaten or the continues are spent. The same arguments play the same run every time.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg difficulty  Which challenge difficulty to play, 1 to 8, 6 by default: the first played at level 10
--- @arg continues  How many continues the run may spend, 10 by default
--- @arg frames  The longest one game may run before it counts as lost, 36000 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
--- @arg seeds  Set to play every stage on this many seeds instead and print each stage's wins: no continues, and the same seeds for every CPU
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local ChallengeMode = require("client.src.ChallengeMode")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local tableUtils = require("common.lib.tableUtils")

---@class ChallengeGameResult
---@field won boolean
---@field frames integer
---@field toppedOut integer frames the stack stood topped out
---@field worstMillis number

---One game against one stage, wired the way the client wires it: the stage's attack pattern sends
---at the CPU, and what the CPU sends wears the stage's health down.
---@param name string
---@param seed integer
---@param stage table a stage as ChallengeMode builds it
---@param maxFrames integer
---@return ChallengeGameResult
local function play(name, seed, stage, maxFrames)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
  stack:setMaxRunsPerFrame(1)
  local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
  match:addTarget(challenger, stack)
  match:addTarget(stack, challenger)
  match:start()
  local player = ComputerPlayer.load(name, stack, match)
  match.computerPlayers[1] = player

  local result = {won = false, frames = 0, toppedOut = 0}
  for _ = 1, maxFrames do
    match:run()
    result.frames = result.frames + 1
    if stack:isToppedOut() then
      result.toppedOut = result.toppedOut + 1
    end
    if match:hasEnded() then
      local winners = match:getWinners()
      result.won = #winners == 1 and tableUtils.contains(winners, stack)
      break
    end
  end
  result.worstMillis = player.thinkBudget:worst() * 1000

  return result
end

return function(bot)
  local name = bot:arg("cpu")
  local difficulty = cpuRun.number(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY)
  local continuesAllowed = cpuRun.number(bot, "continues", cpuRun.CHALLENGE_CONTINUES)
  local maxFrames = cpuRun.number(bot, "frames", 36000)
  local startIndex = cpuRun.number(bot, "start", 0)
  -- switches a CPU under ablation reads, as NAME=VALUE pairs separated by commas: the shared game is
  -- one process, so they cannot come from the environment
  CPU_SWITCHES = {}
  for key, value in string.gmatch(bot:arg("set") or "", "([%w_]+)=([%w_]+)") do
    CPU_SWITCHES[key] = value
  end
  if difficulty < 1 or difficulty > ChallengeMode.numDifficulties or difficulty % 1 ~= 0 then
    bot:fail("--difficulty must be a whole number from 1 to " .. ChallengeMode.numDifficulties)
  end

  -- the stage table is the client's own, read off the class: building the mode itself would seat a
  -- local player and open a battle room
  local stages = ChallengeMode.createStages(ChallengeMode, difficulty)
  bot:log(string.format("%s in challenge mode, difficulty %d, %d stages at level %d, %d continues", name, difficulty, #stages,
                        stages[1].playerLevel, continuesAllowed))
  local seeds = cpuRun.number(bot, "seeds", 0)
  if seeds > 0 then
    quietLogging.quietly(function()
      local total = 0
      for _, stage in ipairs(stages) do
        local wins, frames = 0, 0
        for index = 1, seeds do
          local result = play(name, cpuRun.seed(startIndex + index), stage, maxFrames)
          wins, frames = wins + (result.won and 1 or 0), frames + result.frames
        end
        total = total + wins
        bot:log(string.format("stage %2d: won %d of %d, mean %.1fs a game", stage.index, wins, seeds, frames / seeds / 60))
      end
      bot:log(string.format("%s difficulty %d: won %d of %d games over %d stages", name, difficulty, total, seeds * #stages, #stages))
    end)

    return
  end
  quietLogging.quietly(function()
    local continues, games, totalFrames, worst, beaten = 0, 0, 0, 0, 0
    local started = love.timer.getTime()
    for _, stage in ipairs(stages) do
      local won = false
      while not won and continues <= continuesAllowed do
        games = games + 1
        local seed = cpuRun.seed(startIndex + games)
        local result = play(name, seed, stage, maxFrames)
        won = result.won
        totalFrames, worst = totalFrames + result.frames, math.max(worst, result.worstMillis)
        if not won then
          continues = continues + 1
        end
        local spent = continues > continuesAllowed and "no continues left" or "continues " .. continues
        bot:log(string.format("stage %2d seed %d: %s in %d frames (%.1fs), toppedOut=%d worst=%.1fms, %s", stage.index, seed,
                              won and "won" or (result.frames >= maxFrames and "timed out" or "lost"), result.frames,
                              result.frames / 60, result.toppedOut, result.worstMillis, spent))
      end
      if not won then
        break
      end
      beaten = beaten + 1
    end
    local verdict = beaten == #stages and "cleared" or "stopped at stage " .. (beaten + 1)
    bot:log(string.format("%s difficulty %d: %s, %d of %d stages beaten, %d continues, %d games, %.1f minutes played, worst=%.1fms (%.0fs)",
                          name, difficulty, verdict, beaten, #stages, math.min(continues, continuesAllowed), games,
                          totalFrames / 3600, worst, love.timer.getTime() - started))
  end)
end
