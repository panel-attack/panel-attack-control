--- Film a CPU and the recorded solution playing a mission, frame by frame
--- PNG frames and a decisions.txt per line, under cpuFilm/ in the save folder; the solution is filmed once and kept.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg mission  Every mission whose name contains this text
--- @arg stack  Instead of a mission, a board as a puzzle stack string, played as a clear puzzle
--- @arg buffer  With stack, the colors the garbage reveals, a row at a time
--- @arg stop  With stack, the stop time the board starts with, 60 by default
--- @arg name  With stack, what the film's directory is called, custom by default
--- @flag multibar  Put the stop time and health bars in the picture, left of the stack
local cpuFilm = require("tools.panelAttackControlRuntime.scripts.cpu.cpuFilm")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local Puzzle = require("common.engine.Puzzle")

return function(bot)
  local id = bot:getArg("cpu")
  -- neither of them would film the mission suite end to end, which is thousands of frames a mission
  if not bot:getArg("stack") and not bot:getArg("mission") then
    bot:fail("cpu/film needs --mission=<name fragment> or --stack=<puzzle stack>")
  end
  bot:log(id .. " = common/engine/computerPlayers/" .. id)

  local filmed
  quietLogging.runQuietly(function()
    local withMultibar = bot:getArg("multibar") and true or false
    if bot:getArg("stack") then
      local puzzle = Puzzle({stack = bot:getArg("stack"), puzzleType = "clear", moves = 0, startTiming = "firstInput",
                             garbagePanelBuffer = bot:getArg("buffer", ""), stopTime = tonumber(bot:getArg("stop", "60"))})
      filmed = cpuFilm.runPuzzle(id, bot:getArg("name", "custom"), puzzle, withMultibar)
    else
      filmed = cpuFilm.run(id, bot:getArg("mission"), withMultibar)
    end
  end)
  if #filmed == 0 then
    bot:fail("no mission matches " .. tostring(bot:getArg("mission")))
  end

  bot:log("frames written under " .. love.filesystem.getSaveDirectory())
  for _, entry in ipairs(filmed) do
    bot:log(string.format("  %s  %s  %d frames, %d panels left, %d rows revealed", entry.attempt.reason, entry.mission,
                          entry.frames, entry.attempt.panelsLeft, entry.attempt.rowsRevealed or 0))
    bot:log("    " .. entry.directory)
    local swaps = {}
    for _, frame in ipairs(entry.swaps) do
      swaps[#swaps + 1] = tostring(frame)
    end
    bot:log("    swap frames: " .. table.concat(swaps, " "))
  end
end
