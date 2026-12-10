-- The one-stack modes branch: vs self, time attack and training, each on the league's seeds
local GameModes = require("common.data.GameModes")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local Setups = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Setups")

local Solo = {}

-- the league benchmark plays each solo measurement on this many seeds from the first, cpuRun.getSeed(1) on
Solo.SEEDS = 5
-- the training command's default block, six wide and twelve tall
local TRAINING_WIDTH = 6
local TRAINING_HEIGHT = 12

---@alias SoloMode "vsSelf"|"timeAttack"|"training"

---@class SoloModeDef
---@field mode SoloMode
---@field label string
---@field build fun(seed: integer, spec: TrackSpec): MatchSetup

-- One stack with its garbage sent back to itself, as cpu/vsSelf plays it
---@param seed integer
---@param spec TrackSpec
---@return MatchSetup
local function buildVsSelf(seed, spec)
  local match, stacks = Setups.buildGeneratedMatch(GameModes.IDs.ONE_PLAYER_VS_SELF, seed, Setups.LEVEL, spec)
  match:addTarget(stacks[1], stacks[1])
  return {match = match, seed = seed, level = Setups.LEVEL, maxFrames = Setups.MAX_FRAMES.vsSelf}
end

-- The real time attack rules, as cpu/timeAttack plays them
---@param seed integer
---@param spec TrackSpec
---@return MatchSetup
local function buildTimeAttack(seed, spec)
  local match = Setups.buildGeneratedMatch(GameModes.IDs.ONE_PLAYER_TIME_ATTACK, seed, Setups.LEVEL, spec)
  return {match = match, seed = seed, level = Setups.LEVEL, maxFrames = Setups.MAX_FRAMES.timeAttack}
end

-- The training menu's block pattern sent at the stack, as cpu/training plays it by default
---@param seed integer
---@param spec TrackSpec
---@return MatchSetup
local function buildTraining(seed, spec)
  local match, stacks = Setups.buildGeneratedMatch(GameModes.IDs.ONE_PLAYER_TRAINING, seed, Setups.LEVEL, spec)
  local attacker = match:createSimulatedStackWithSettings(cpuRun.createBasicTrainingMode(TRAINING_WIDTH, TRAINING_HEIGHT))
  match:addTarget(attacker, stacks[1])
  return {match = match, seed = seed, level = Setups.LEVEL, maxFrames = Setups.MAX_FRAMES.training}
end

---@type SoloModeDef[]
local MODES = {
  {mode = "vsSelf", label = "Vs self", build = buildVsSelf},
  {mode = "timeAttack", label = "Time attack", build = buildTimeAttack},
  {mode = "training", label = "Training", build = buildTraining},
}

---@param def SoloModeDef
---@param index integer
---@return TreeNode
local function newGameLeaf(def, index)
  local id = string.format("solo/%s/%d", def.mode, index)
  local seed = cpuRun.getSeed(index)
  local item = {
    kind = "solo",
    id = id,
    title = string.format("%s game %d (seed %d)", def.label, index, seed),
    tracks = Setups.listSoloTracks(),
    buildMatch = function(spec)
      return def.build(seed, spec)
    end,
    source = {kind = "solo", mode = def.mode, seed = seed},
  }
  return {id = id, label = string.format("Game %d  seed %d", index, seed), item = item}
end

---@param def SoloModeDef
---@return TreeNode
local function newModeNode(def)
  return {
    id = "solo/" .. def.mode,
    label = def.label,
    children = function()
      local nodes = {}
      for index = 1, Solo.SEEDS do
        nodes[#nodes + 1] = newGameLeaf(def, index)
      end
      return nodes
    end,
  }
end

-- The "solo" node
---@return TreeNode
function Solo.newRootNode()
  return {
    id = "solo",
    label = "Vs self / Time attack / Training",
    children = function()
      local nodes = {}
      for _, def in ipairs(MODES) do
        nodes[#nodes + 1] = newModeNode(def)
      end
      return nodes
    end,
  }
end

return Solo
