--- Play a CPU through a file of boards with shock panels on them and count how it played each board's shock panels
--- Each board is played alone in a training game with nothing on its way, for a fixed number of frames. Per board:
--- shock panels that arrived, shock matches, shock panels taken, shock panels left standing at those matches
--- (stranded), shock rows sent, and shock panels still on the board at the end.
--- The file holds boards separated by blank lines: a name line, then the rows top row first, 0 for empty, 1 to 7 for
--- a colour, 8 for a shock panel, a letter for each cell of a block at rest.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required file  An absolute file of boards
--- @arg frames  How long each board is played, 900 by default
--- @arg level  The level played at, 10 by default
--- @arg filter  A fragment of a board's name
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local shockTally = require("tools.panelAttackControlRuntime.scripts.cpu.shockTally")
local CpuSituations = require("common.tests.engine.CpuSituations")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

local function readBoards(path)
  local boards, current = {}, nil
  for line in io.lines(path) do
    line = line:gsub("%s+$", "")
    if line == "" then
      current = nil
    elseif not current then
      current = {name = line, rows = {}}
      boards[#boards + 1] = current
    else
      current.rows[#current.rows + 1] = line
    end
  end

  return boards
end

return function(bot)
  local name = bot:getArg("cpu")
  local boards = readBoards(bot:getArg("file"))
  local frames = cpuRun.getNumberArg(bot, "frames", 900)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local filter = bot:getArg("filter", "")
  cpuRun.applySwitches(bot)

  bot:log(string.format("%s through %d boards at level %d for %d frames each", name, #boards, level, frames))
  bot:log("board\t" .. shockTally.HEADER .. "\talive")
  quietLogging.runQuietly(function()
    for _, board in ipairs(boards) do
      if string.find(board.name, filter, 1, true) then
        local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
        local match = Match(GeneratorSource(1, true), mode.matchRules)
        local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
        stack:setMaxRunsPerFrame(1)
        local attacker = match:createSimulatedStackWithSettings({delayBeforeStart = 0, delayBeforeRepeat = 100000, attackPatterns = {
          {width = 6, height = 1, startTime = 100000, metal = false, chain = false, endsChain = false}}})
        match:addTarget(attacker, stack)
        match:start()
        CpuSituations.setBoard(stack, board.rows)
        match.computerPlayers[1] = ComputerPlayer.load(name, stack, match)

        local tally = shockTally.new()
        for _ = 1, frames do
          match:run()
          shockTally.tallyFrame(tally, stack)
          if match:hasEnded() then
            break
          end
        end
        shockTally.finish(tally, stack)
        bot:log(string.format("%s\t%s\t%s", board.name, shockTally.formatLine(tally), stack:game_ended() and "died" or "alive"))
      end
    end
  end)
end
