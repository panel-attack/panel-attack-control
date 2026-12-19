local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Returns the scene the menus helper asked a navigation stack with the one method to go back to
---@param method string the method the checkout's stack goes back with
---@param sceneClass table
---@return any
local function findPoppedScene(method, sceneClass)
  local popped
  local navigationStack = GAME.navigationStack
  GAME.navigationStack = {[method] = function(_, scene)
    popped = scene
  end}
  local ok, failure = pcall(menus.popToScene, sceneClass)
  GAME.navigationStack = navigationStack
  assert(ok, failure)
  return popped
end

local function testGoingBackToASceneFindsItByItsClass()
  local sceneClass = {name = "LobbyScene"}
  assert(findPoppedScene("popToLowest", sceneClass) == sceneClass)
end

local function testGoingBackToASceneFindsItByItsNameOnAnOlderCheckout()
  assert(findPoppedScene("popToName", {name = "LobbyScene"}) == "LobbyScene")
end

testGoingBackToASceneFindsItByItsClass()
testGoingBackToASceneFindsItByItsNameOnAnOlderCheckout()
