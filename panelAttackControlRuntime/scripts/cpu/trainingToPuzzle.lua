--- Cut a board out of a CPU's training game as a clear puzzle
--- Plays the game headless to a frame and logs the puzzle the board makes: the stack with its block, the stop and shake
--- time, the cursor, and the rows the block reveals next.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required frame  The frame the board is cut at
--- @arg seed  Which game to play, counted from 0, 0 by default
--- @arg reveals  How many of the block's rows the puzzle has to reveal to be won, 2 by default
--- @arg level  The level it plays at, 10 by default
--- @arg width  How wide each block is, 6 by default
--- @arg height  How tall each block is, 12 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
require("common.engine.Puzzle")

return function(bot)
  local cpu = bot:getArg("cpu")
  local seed = cpuRun.getSeed(cpuRun.getNumberArg(bot, "seed", 0) + 1)
  local frame = cpuRun.getNumberArg(bot, "frame", 0)
  local reveals = cpuRun.getNumberArg(bot, "reveals", 2)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local pattern = cpuRun.createBasicTrainingMode(cpuRun.getNumberArg(bot, "width", 6), cpuRun.getNumberArg(bot, "height", 12))

  quietLogging.runQuietly(function()
    local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
    local source = GeneratorSource(seed, true)
    local match = Match(source, mode.matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
    stack:setMaxRunsPerFrame(1)
    local attacker = match:createSimulatedStackWithSettings(pattern)
    match:addTarget(attacker, stack)
    match:start()
    local player = ComputerPlayer.load(cpu, stack, match)
    player.strict = false
    match.computerPlayers[1] = player
    while stack.clock < frame and not match:hasEnded() do
      match:run()
    end

    local rows = {}
    for row = 1, #stack.panels do
      rows[row] = stack.panels[row]
    end
    local revealed = {}
    local upcoming = stack.panelSource:clone(stack)
    for index = 1, reveals do
      revealed[index] = upcoming:getGarbagePanelRowString(stack)
    end
    local rising = {}
    for col = 1, stack.width do
      rising[col] = tostring(stack.panels[0][col].color)
    end

    bot:log(picture(stack, {converting = true, rowDigits = 2}))
    bot:log(string.format("clock %d  stop %d  pre %d  shake %d  health %d  displacement %s  rise_timer %s", stack.clock, stack.stop_time,
                          stack.pre_stop_time, stack.shake_time, stack.health, tostring(stack.displacement), tostring(stack.rise_timer)))
    bot:log("Stack: " .. Puzzle.toPuzzleString(rows))
    bot:log(string.format("Stop: %d  Shake: %d", stack.stop_time + stack.pre_stop_time, stack.shake_time))
    bot:log(string.format("CursorStartLeft: Row %d Column %d", stack.cur_row, stack.cur_col))
    bot:log("GarbagePanelBuffer: " .. table.concat(revealed))
    bot:log("PanelBuffer (the row under the board): " .. table.concat(rising))
  end)
end
