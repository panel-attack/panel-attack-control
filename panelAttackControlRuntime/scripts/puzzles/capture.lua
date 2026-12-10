--- Film the shipped puzzles' recorded solutions as PNG frames
--- One folder per puzzle under capture/ in the save folder, drawn by the game's own renderer.
--- @arg set  Only the sets whose name contains this text, or a puzzle number to film just that puzzle
--- @flag one  Film only the first puzzle of each set
local puzzleCapture = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleCapture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

return function(bot)
  local captured
  quietLogging.runQuietly(function()
    captured = puzzleCapture.run(bot:getArg("set"), bot:getArg("one") ~= nil)
  end)

  bot:log("frames written under " .. love.filesystem.getSaveDirectory())
  local failed = 0
  for _, entry in ipairs(captured) do
    bot:log(string.format("  %3d %4d frames  %s%s", entry.index, entry.frames, entry.set,
                          entry.error and (" ERROR " .. entry.error) or ""))
    if entry.error then
      failed = failed + 1
    end
  end
  if failed > 0 then
    bot:fail(failed .. " of " .. #captured .. " puzzles could not be filmed")
  end
end
