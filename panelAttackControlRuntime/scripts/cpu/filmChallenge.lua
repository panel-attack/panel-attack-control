--- Film a stretch of a CPU's game against one challenge stage, with the stop time bar and the inputs it has left
--- Plays it headless as cpu/challenge does, replays the inputs through the client's renderer against the same stage, and writes a PNG per frame under cpuFilm/challenge/.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required stage  Which stage of the difficulty to play
--- @required seed  The seed the game is dealt from, as cpu/trace/challenge takes it
--- @arg difficulty  Which challenge difficulty, 6 by default
--- @arg from  The first frame filmed, 0 by default
--- @arg to  The last frame filmed, 900 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local filming = require("tools.panelAttackControlRuntime.scripts.lib.filming")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ChallengeMode = require("client.src.ChallengeMode")
local ChallengeModePlayer = require("client.src.ChallengeModePlayer")
local ClientMatch = require("client.src.ClientMatch")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

---Plays the game headless and returns every input pressed, and the board at the last frame.
---@return string[] inputs
---@return string board
local function playHeadless(cpu, seed, stage, frames)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
  stack:setMaxRunsPerFrame(1)
  local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
  match:addTarget(challenger, stack)
  match:addTarget(stack, challenger)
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

---A client challenge match of the same seed and stage, fed by recorded inputs: the player, and the stage as the
---second player the way ChallengeMode seats it.
---@return ClientMatch
local function startClientMatch(seed, stage, stageIndex)
  local player = filming.createReplayPlayer(stage.playerLevel)
  local challenger = ChallengeModePlayer(2)
  challenger:setAttackEngineSettings(stage.attackSettings)
  challenger.settings.healthSettings = stage.healthSettings
  challenger.settings.level = stageIndex
  challenger:setCharacterForStage(stageIndex)
  challenger:setStage("")
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE)
  local clientMatch = ClientMatch.createFromGameMode({player, challenger}, mode, GeneratorSource(seed, true), false)
  clientMatch:start()
  filming.prepareForFilming(clientMatch)

  return clientMatch
end

return function(bot)
  local cpu = bot:getArg("cpu")
  local difficulty = cpuRun.getNumberArg(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY)
  local stageIndex = cpuRun.getNumberArg(bot, "stage", 1)
  local stage = ChallengeMode.createStages(ChallengeMode, difficulty)[stageIndex]
  local seed = cpuRun.getNumberArg(bot, "seed", 1)
  local from, to = cpuRun.getNumberArg(bot, "from", 0), cpuRun.getNumberArg(bot, "to", 900)
  local directory = string.format("cpuFilm/challenge/%s-d%d-s%d-seed%d-%d-%d", cpu, difficulty, stageIndex, seed, from, to)

  quietLogging.runQuietly(function()
    local inputs, headlessBoard = playHeadless(cpu, seed, stage, to)
    local clientMatch = startClientMatch(seed, stage, stageIndex)
    local frames = filming.record(clientMatch, table.concat(inputs), directory,
                                  {from = from, to = to, withMultibar = true, withInputs = true})
    local same = picture(clientMatch.stacks[1].engine, {converting = true, rowDigits = 2}) == headlessBoard
    bot:log(string.format("%d frames under %s/%s", frames, love.filesystem.getSaveDirectory(), directory))
    bot:log(same and "the filmed board matches the headless game" or "THE FILMED BOARD DIFFERS FROM THE HEADLESS GAME")
  end)
end
