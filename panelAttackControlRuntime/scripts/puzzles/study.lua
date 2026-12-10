--- Replay every shipped puzzle's recorded solution and write down what it did
--- A JSON report of each puzzle's starting board, the swaps the solution made and every match they produced.
--- @arg output  Where the report goes, relative to the checkout, puzzleStudy.json by default
local puzzleStudy = require("client.src.debug.puzzleStudy")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

return function(bot)
  local outputPath = bot:getArg("output", "puzzleStudy.json")
  local count
  quietLogging.runQuietly(function()
    count = puzzleStudy.run(outputPath)
  end)
  bot:log("studied " .. count .. " puzzles -> " .. outputPath)
end
