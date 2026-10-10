--- Open the CPU debugger: watch any CPU game or puzzle frame by frame, read its plans, cut puzzles
--- Picks a mission, challenge stage, vs battle, solo game or online replay from a tree and plays you, the league champion and the working copy side by side. The command runs until the debugger is left with escape.
--- @arg open  A tree id to open straight away, e.g. missions/cpu/bridge/1
--- @required cpu  The folder under common/engine/computerPlayers the working copy plays
--- @arg shotAfter  How many frames --shot waits once the debugger is shown, 60 by default
--- @flag shot  Screenshot the debugger once it has been shown for a while and leave it, for automated checks
local DebuggerScene = require("tools.panelAttackControlRuntime.debugger.DebuggerScene")

local SHOT_FRAMES = 60

---@param bot ScriptBot
return function(bot)
  bot:waitForScene("MainMenu")
  local scene = DebuggerScene({open = bot:arg("open"), cpu = bot:arg("cpu")})
  GAME.navigationStack:push(scene)
  bot:waitForScene(DebuggerScene.name)

  if bot:arg("shot") then
    bot:wait(tonumber(bot:arg("shotAfter")) or SHOT_FRAMES)
    bot:log("screenshot " .. tostring(bot:shot("debugger")))
    scene:leave()
  end

  while bot:scene() == DebuggerScene.name do
    bot:wait(1)
  end
end
