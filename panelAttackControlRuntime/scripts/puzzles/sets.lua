--- List the puzzle set tree the puzzle menu loads, with each set's puzzle count
--- The menu addresses a set by its setName, and a script asking for one that is not in the tree is told only that it is missing.
--- @arg filter  Only the sets whose name contains this text
local PuzzleLibrary = require("client.src.PuzzleLibrary")

return function(bot)
  local filter = bot:getArg("filter")
  local root = PuzzleLibrary(GAME.scores):getDefaultPuzzleSet()

  local function walk(set, depth)
    for _, child in ipairs(set.puzzleSets or {}) do
      if not filter or string.find(child.setName, filter, 1, true) then
        bot:log(string.rep("  ", depth) .. child.setName .. " puzzles=" .. #child.puzzles)
      end
      walk(child, depth + 1)
    end
  end

  walk(root, 0)
end
