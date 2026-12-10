-- The Challenge mode branch: difficulty 1-8, then each stage, then every seed the league can play that stage on
local ChallengeMode = require("client.src.ChallengeMode")
local GameModes = require("common.data.GameModes")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local Setups = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Setups")

local Challenge = {}

-- how many games each stage lists at least, so cpu/challenge --seeds=N --start=S games past the climb's reach open too
Challenge.GAMES_LISTED = 40

-- The seed of a run's nth game: cpu/challenge plays its nth game on cpuRun.getSeed(n), in the climb (a lost stage is
-- played again on the next game's seed) and in seeds mode (every stage on games start+1..start+N) alike
---@param game integer
---@return integer
function Challenge.getSeed(game)
  return cpuRun.getSeed(game)
end

-- How many games a stage lists: every game number the league's climb can reach it on, the stages before it each
-- lost up to every continue, and at least GAMES_LISTED
---@param stageCount integer
---@return integer
function Challenge.countListedGames(stageCount)
  return math.max(stageCount + cpuRun.CHALLENGE_CONTINUES, Challenge.GAMES_LISTED)
end

-- The client's own stage table for a difficulty, read off the class so no battle room is opened
---@param difficulty integer
---@return table[]
local function getStages(difficulty)
  return ChallengeMode.createStages(ChallengeMode, difficulty)
end

-- One stage wired as cpu/challenge wires it: the stage's attack pattern sends at the stack, and what the stack sends
-- wears the stage's health down. The stage is read again for every match, so no match shares its settings.
---@param difficulty integer
---@param stageIndex integer
---@param seed integer
---@param spec TrackSpec
---@return MatchSetup
local function buildStage(difficulty, stageIndex, seed, spec)
  local stage = getStages(difficulty)[stageIndex]
  local match, stacks = Setups.buildGeneratedMatch(GameModes.IDs.ONE_PLAYER_CHALLENGE, seed, stage.playerLevel, spec)
  local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
  match:addTarget(challenger, stacks[1])
  match:addTarget(stacks[1], challenger)

  return {match = match, seed = seed, level = stage.playerLevel, maxFrames = Setups.MAX_FRAMES.challenge}
end

---@param difficulty integer
---@param stage table
---@param game integer the run's game number the stage is played as
---@return TreeNode
local function newGameLeaf(difficulty, stage, game)
  local id = string.format("challenge/%d/%d/%d", difficulty, stage.index, game)
  local seed = Challenge.getSeed(game)
  local item = {
    kind = "challenge",
    id = id,
    title = string.format("Difficulty %d stage %d, game %d (seed %d)", difficulty, stage.index, game, seed),
    tracks = Setups.listSoloTracks(),
    buildMatch = function(spec)
      return buildStage(difficulty, stage.index, seed, spec)
    end,
    source = {kind = "challenge", difficulty = difficulty, stage = stage.index, seed = seed},
  }
  local firstTry = game == stage.index and "  climb, no loss" or ""
  return {id = id, label = string.format("Game %d  seed %d%s", game, seed, firstTry), item = item}
end

---@param difficulty integer
---@param stage table
---@param stageCount integer
---@return TreeNode
local function newStageNode(difficulty, stage, stageCount)
  return {
    id = string.format("challenge/%d/%d", difficulty, stage.index),
    label = string.format("Stage %d  level %d", stage.index, stage.playerLevel),
    children = function()
      local nodes = {}
      for game = 1, Challenge.countListedGames(stageCount) do
        nodes[#nodes + 1] = newGameLeaf(difficulty, stage, game)
      end
      return nodes
    end,
  }
end

---@param difficulty integer
---@return TreeNode
local function newDifficultyNode(difficulty)
  return {
    id = "challenge/" .. difficulty,
    label = "Difficulty " .. difficulty,
    children = function()
      local nodes = {}
      local stages = getStages(difficulty)
      for _, stage in ipairs(stages) do
        nodes[#nodes + 1] = newStageNode(difficulty, stage, #stages)
      end
      return nodes
    end,
  }
end

-- The "challenge" node
---@return TreeNode
function Challenge.newRootNode()
  return {
    id = "challenge",
    label = "Challenge mode",
    children = function()
      local nodes = {}
      for difficulty = 1, ChallengeMode.numDifficulties do
        nodes[#nodes + 1] = newDifficultyNode(difficulty)
      end
      return nodes
    end,
  }
end

return Challenge
