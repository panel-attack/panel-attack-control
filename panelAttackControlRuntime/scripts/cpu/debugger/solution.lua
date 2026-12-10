--- Write a Solution into a puzzle of BuiltMissions.json
--- Replaces or inserts the Solution of the puzzle at that index of the set (its entry number in the file, as the tree
--- id missions/cpu/<set>/<index> numbers it), and checks the file still loads with the game's puzzle loader before
--- writing it.
--- @required set  The set the puzzle is in
--- @required index  The puzzle's entry number in its set
--- @required solution  The inputs in puzzle Solution encoding
--- @arg file  A puzzle file on disk to write instead of BuiltMissions.json
local PuzzleQueue = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleQueue")

---@param bot ScriptBot
return function(bot)
  local set, index = bot:getArg("set"), tonumber(bot:getArg("index"))
  if not index then
    bot:fail("--index has to be a number")
    return
  end
  local saved, problem = PuzzleQueue.setSolution(set, index, bot:getArg("solution"), bot:getArg("file"))
  if not saved then
    bot:fail("not saved: " .. tostring(problem))
    return
  end
  bot:log(string.format("saved the solution of missions/cpu/%s/%d", set, index))
end
