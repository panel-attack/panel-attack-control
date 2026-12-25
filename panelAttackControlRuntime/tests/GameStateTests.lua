-- Checks which scene and match the scripts read while a scene is open over the game
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")

local match = {}
local gameScene, report = {match = match}, {}

-- Runs the function with the game's stacks holding the scenes
---@param scenes table[] the game's own
---@param overlayScenes table[] the ones open over the game
---@param check fun()
local function runWithScenes(scenes, overlayScenes, check)
  local navigationStack, overlayStack = rawget(GAME, "navigationStack"), rawget(GAME, "overlayStack")
  rawset(GAME, "navigationStack", {scenes = scenes})
  rawset(GAME, "overlayStack", {scenes = overlayScenes, isOpen = function(self)
    return #self.scenes > 0
  end})
  local passed, failure = pcall(check)
  rawset(GAME, "navigationStack", navigationStack)
  rawset(GAME, "overlayStack", overlayStack)
  assert(passed, failure)
end

runWithScenes({gameScene}, {}, function()
  assert(gameState.getTopScene() == gameScene, "the game's scene is on top with nothing open over it")
  assert(gameState.getCurrentMatch() == match, "the match is the game's scene's")
end)

runWithScenes({gameScene}, {report}, function()
  assert(gameState.getTopScene() == report, "the presses go to the scene open over the game")
  assert(gameState.getTopGameScene() == gameScene, "the game's own scene stays under it")
  assert(gameState.getCurrentMatch() == match, "the match under an open scene is still the current one")
end)

runWithScenes({}, {}, function()
  assert(gameState.findTopScene() == nil, "a game still starting has no scene")
  assert(gameState.findCurrentMatch() == nil, "and no match")
  assert(not pcall(gameState.getTopScene), "getTopScene raises an error without a scene")
end)
