--- Play two CPUs over a set of seeds and print each game's fingerprint and the challenger's costs
--- A change meant to leave play alone (a speedup, a cleanup, less memory) must print the same fingerprint for every seed
--- as the code before it; the cost lines say what the change saved. Compare two runs with fingerprintDiff.py.
--- @required cpu  The challenger, a folder under common/engine/computerPlayers
--- @required opponent  The other player, a folder under common/engine/computerPlayers
--- @arg seeds  How many seeds to play, 5 by default
--- @arg frames  The longest a game may run, 7200 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg level  The level both play at, 10 by default
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")

local KILOBYTES = 1024

---The pass counter of a CPU built on the state-based CPU's board, nil for any other.
---@param name string
---@return integer?
local function getBoardPasses(name)
  local found, board = pcall(require, "common.engine.computerPlayers." .. name .. ".Board")
  if found and type(board) == "table" and type(board.passes) == "number" then
    return board.passes
  end

  return nil
end

---Wraps a player's getInput to count what it allocates. ComputerPlayer stops the collector around the call, so the
---heap's growth across it is what the call allocated.
---@param player ComputerPlayer
---@param costs table
local function countAllocations(player, costs)
  local implementation = player.implementation
  local getInput = implementation.getInput
  implementation.getInput = function(self)
    local before = collectgarbage("count")
    local input = getInput(self)
    local allocated = collectgarbage("count") - before
    costs.allocated = costs.allocated + allocated
    if allocated > costs.worstAllocated then
      costs.worstAllocated = allocated
    end

    return input
  end
end

---One match, the way HeadlessMatch plays it, keeping the stacks so their inputs can be read.
---@return string result, integer frames, string fingerprint, table costs
local function play(challenger, opponent, seed, maxFrames, level)
  collectgarbage("collect")
  local heapBefore = collectgarbage("count")
  local passesBefore = getBoardPasses(challenger)
  local mode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local preset = LevelPresets.getModern(level)
  local left = match:createStackWithSettings(preset, false, "controller")
  local right = match:createStackWithSettings(preset, false, "controller")
  left:setMaxRunsPerFrame(1)
  right:setMaxRunsPerFrame(1)
  match:addTarget(left, right)
  match:addTarget(right, left)
  match:start()
  local player = ComputerPlayer.load(challenger, left, match)
  match.computerPlayers[1] = player
  match.computerPlayers[2] = ComputerPlayer.load(opponent, right, match)
  local costs = {allocated = 0, worstAllocated = 0}
  countAllocations(player, costs)

  local result = "draw"
  for _ = 1, maxFrames do
    match:run()
    if match:hasEnded() then
      local winners = match:getWinners()
      if #winners == 1 then
        result = winners[1] == left and "win" or "loss"
      end
      break
    end
  end

  local fingerprint = love.data.encode("string", "hex", love.data.hash("md5",
    table.concat(left.confirmedInput) .. "|" .. table.concat(right.confirmedInput)))
  costs.think = player.thinkBudget.totalCharged
  costs.worstThink = player.thinkBudget.worstCharge
  costs.overruns = player.thinkBudget.overrunCount
  costs.passes = passesBefore and (getBoardPasses(challenger) - passesBefore)
  -- what the game still holds once it is over and collected, with the match alive
  collectgarbage("collect")
  costs.retained = collectgarbage("count") - heapBefore

  return result, left.clock, string.sub(fingerprint, 1, 16), costs
end

return function(bot)
  local challenger = bot:getArg("cpu")
  local opponent = bot:getArg("opponent")
  local seedCount = cpuRun.getNumberArg(bot, "seeds", 5)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 7200)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  cpuRun.applySwitches(bot)
  if challenger == opponent then
    bot:fail(challenger .. " cannot play itself: its modules are loaded once and the two would share them")
  end

  bot:log(string.format("fingerprints of %s vs %s at level %d", challenger, opponent, level))
  quietLogging.runQuietly(function()
    local total = {think = 0, worstThink = 0, overruns = 0, passes = 0, allocated = 0, worstAllocated = 0, retained = 0}
    for offset = 1, seedCount do
      local seed = cpuRun.getSeed(startIndex + offset)
      local result, frames, fingerprint, costs = play(challenger, opponent, seed, maxFrames, level)
      bot:log(string.format("seed %d: %s frames %d inputs %s think %.3fs worst %.2fms passes %s alloc %.0fKB worst %.0fKB retained %.0fKB",
        seed, result, frames, fingerprint, costs.think, costs.worstThink * 1000, tostring(costs.passes),
        costs.allocated, costs.worstAllocated, costs.retained))
      total.think = total.think + costs.think
      total.worstThink = math.max(total.worstThink, costs.worstThink)
      total.overruns = total.overruns + costs.overruns
      total.passes = total.passes + (costs.passes or 0)
      total.allocated = total.allocated + costs.allocated
      total.worstAllocated = math.max(total.worstAllocated, costs.worstAllocated)
      total.retained = math.max(total.retained, costs.retained)
    end
    bot:log(string.format("total over %d games: think %.1fs worst %.2fms overruns %d passes %d alloc %.1fMB worst frame %.0fKB most retained %.0fKB",
      seedCount, total.think, total.worstThink * 1000, total.overruns, total.passes, total.allocated / KILOBYTES,
      total.worstAllocated, total.retained))
  end)
end
