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

local rows = {selectedIndex = 1, menuItems = {{}, {}}}
local columnPlayer = {isLocal = true, human = true, settings = {wantsReady = false}}
local column = {player = columnPlayer, menu = rows}
local matchSetup = {name = "MatchSetupScene", columns = {column}}

assert(gameState.describeSetupSelections(gameScene) == nil, "a scene without columns has no setup selections")
local seen = {}
-- Fails unless the columns are described differently than at every check before
---@param change string
local function assertDescribedAnew(change)
  local description = assert(gameState.describeSetupSelections(matchSetup))
  assert(description == gameState.describeSetupSelections(matchSetup), "the description stays while nothing changes")
  assert(not seen[description], change .. " changes the description")
  seen[description] = true
end
assertDescribedAnew("nothing yet")
rows.selectedIndex = 2
assertDescribedAnew("another selected row")
column.picker = {menu = {selectedIndex = 1, menuItems = {{selectedButtonIndex = 1}}}, options = {folder = {}}}
assertDescribedAnew("an opened picker")
column.picker.menu.menuItems[1].selectedButtonIndex = 2
assertDescribedAnew("another selected tile")
column.picker = nil
columnPlayer.settings.wantsReady = true
assertDescribedAnew("a ready player")
matchSetup.columns[2] = {player = columnPlayer, menu = {selectedIndex = 1, menuItems = {{}}}}
assertDescribedAnew("a second player's column")
