--- Film a stretch of a CPU's training game, with the stop time bar and the inputs it has left
--- Plays it headless, replays the inputs through the client's renderer, and writes a PNG per frame under cpuFilm/training/.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg seed  Which game to play, counted from 0, 0 by default
--- @arg from  The first frame filmed, 0 by default
--- @arg to  The last frame filmed, 900 by default
--- @arg level  The level it plays at, 10 by default
--- @arg width  How wide each block is, 6 by default
--- @arg height  How tall each block is, 12 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local filming = require("tools.panelAttackControlRuntime.scripts.lib.filming")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ClientMatch = require("client.src.ClientMatch")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

---Plays the game headless and returns every input pressed, and the board at the last frame.
---@return string[] inputs
---@return string board
local function playHeadless(cpu, seed, level, pattern, frames)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
  stack:setMaxRunsPerFrame(1)
  local attacker = match:createSimulatedStackWithSettings(pattern)
  match:addTarget(attacker, stack)
  match:start()
  local player = ComputerPlayer.load(cpu, stack, match)
  player.strict = false
  match.computerPlayers[1] = player
  for _ = 1, frames do
    match:run()
    if match:hasEnded() then
      break
    end
  end
  local inputs = {}
  for index, input in ipairs(stack.confirmedInput) do
    inputs[index] = input
  end

  return inputs, picture(stack, {converting = true, rowDigits = 2})
end

---A client training match of the same seed and blocks, fed by recorded inputs.
---@return ClientMatch
local function startClientMatch(seed, level, pattern)
  local player = filming.createReplayPlayer(level)
  player:setAttackEngineSettings(pattern)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
  local clientMatch = ClientMatch.createFromGameMode({player}, mode, GeneratorSource(seed, true), false)
  clientMatch:start()
  filming.prepareForFilming(clientMatch)

  return clientMatch
end

return function(bot)
  local cpu = bot:getArg("cpu")
  local seedIndex = cpuRun.getNumberArg(bot, "seed", 0)
  local seed = cpuRun.getSeed(seedIndex + 1)
  local from, to = cpuRun.getNumberArg(bot, "from", 0), cpuRun.getNumberArg(bot, "to", 900)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local pattern = cpuRun.createBasicTrainingMode(cpuRun.getNumberArg(bot, "width", 6), cpuRun.getNumberArg(bot, "height", 12))
  local directory = string.format("cpuFilm/training/%s-seed%d-%d-%d", cpu, seedIndex, from, to)

  quietLogging.runQuietly(function()
    local inputs, headlessBoard = playHeadless(cpu, seed, level, pattern, to)
    local clientMatch = startClientMatch(seed, level, pattern)
    local frames = filming.record(clientMatch, table.concat(inputs), directory,
                                  {from = from, to = to, withMultibar = true, withInputs = true})
    local same = picture(clientMatch.stacks[1].engine, {converting = true, rowDigits = 2}) == headlessBoard
    bot:log(string.format("%d frames under %s/%s", frames, love.filesystem.getSaveDirectory(), directory))
    bot:log(same and "the filmed board matches the headless game" or "THE FILMED BOARD DIFFERS FROM THE HEADLESS GAME")
  end)
end
