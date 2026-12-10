--- Open the CPU debugger: watch any CPU game or puzzle frame by frame, read its plans, cut puzzles
--- Picks a mission, challenge stage, vs battle, solo game or online replay from a tree and plays you, the league
--- champion and the working copy side by side. The command runs until the debugger is left with escape.
--- @arg open  A tree id to open straight away, e.g. missions/cpu/bridge/1
--- @required cpu  The folder under common/engine/computerPlayers the working copy plays
--- @arg marks  A file of missions or games to badge in the tree, one per line: the set name and index as cpu/missions
---   prints them ("puzzle_set_name_novice_clear_puzzles_1#9") or a tree id ("challenge/8/3/20"), a tab, then the badge
--- @arg shotAfter  How many frames --shot waits once the debugger is shown, 60 by default
--- @flag shot  Screenshot the debugger once it has been shown for a while and leave it, for automated checks
local DebuggerScene = require("tools.panelAttackControlRuntime.cpu.debugger.DebuggerScene")
local Catalog = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Catalog")

local SHOT_FRAMES = 60

---@param path string
---@return table<string, string>
local function readMarks(path)
  local marks = {}
  for line in assert(io.open(path, "r")):lines() do
    local key, badge = string.match(line, "^([^\t]+)\t(.-)%s*$")
    if key then
      marks[key] = badge
    end
  end
  return marks
end

---@param bot ScriptBot
return function(bot)
  bot:waitForScene("MainMenuScene")
  if bot:getArg("marks") then
    Catalog.markMissions(readMarks(bot:getArg("marks")))
  end
  local scene = DebuggerScene({open = bot:getArg("open"), cpu = bot:getArg("cpu")})
  GAME.navigationStack:push(scene)
  bot:waitForScene(DebuggerScene.name)

  if bot:getArg("shot") then
    bot:wait(tonumber(bot:getArg("shotAfter")) or SHOT_FRAMES)
    bot:log("screenshot " .. tostring(bot:takeShot("debugger")))
    scene:leave()
  end

  while bot:getSceneName() == DebuggerScene.name do
    bot:wait(1)
  end
end
