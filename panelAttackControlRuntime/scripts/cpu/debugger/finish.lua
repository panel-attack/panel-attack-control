--- Add a cut puzzle from the debugger's queue to a set of BuiltMissions.json
--- Inserts the draft's puzzle at the end of the set (a new set at the end of the file when the name is new), checks
--- the file still loads with the game's puzzle loader, and removes the draft. Logs the puzzle's tree id,
--- missions/cpu/<set>/<index>.
--- @required draft  The draft's path, absolute or under useCases/queue/
--- @required set  The set to add it to, a CPU category
--- @required description  The puzzle's Help Description
--- @arg setDescription  The new set's Description, when the set is new
--- @arg file  A puzzle file on disk to add to instead of BuiltMissions.json
--- @flag allowUnread  Add it even with keys this game's loader does not read, which hides the whole set here
local PuzzleQueue = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleQueue")

---@param path string
---@return string
local function resolveDraftPath(path)
  if string.sub(path, 1, 1) == "/" then
    return path
  end
  return PuzzleQueue.queueDirectory() .. "/" .. string.gsub(path, "^.*/", "")
end

---@param bot ScriptBot
return function(bot)
  local set = bot:getArg("set")
  local index, problem, warnings = PuzzleQueue.finish(resolveDraftPath(bot:getArg("draft")), set, bot:getArg("description"),
                                                      bot:getArg("file"), bot:getArg("setDescription"),
                                                      bot:getArg("allowUnread") and true or false)
  for _, warning in ipairs(warnings or {}) do
    bot:log("warning: " .. tostring(warning))
  end
  if not index then
    bot:fail("not added: " .. tostring(problem))
    return
  end
  bot:log(string.format("added as missions/cpu/%s/%d", set, index))
end
