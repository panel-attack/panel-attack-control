-- Where the game currently is, for the scripts that have to reach into it.
--
-- Every script that plays or watches a match needs the same few answers - which scene is on top,
-- which match it is showing, which stack this client is playing - and each one used to walk the
-- navigation stack for itself. Finding them is not something a script gets to have an opinion
-- about, so they are answered here once.
---@class GameState
local gameState = {}

---The scene the player's presses go to: the one open over the game, such as a bug report, or else the game's own.
---@return table? scene
function gameState.getTopScene()
  local overlayStack = GAME and GAME.overlayStack
  if overlayStack and overlayStack:isOpen() then
    return overlayStack.scenes[#overlayStack.scenes]
  end
  return gameState.getTopGameScene()
end

---The scene on top of the game's own navigation stack, whatever is open over it.
---@return table? scene
function gameState.getTopGameScene()
  local scenes = GAME and GAME.navigationStack and GAME.navigationStack.scenes

  return scenes and scenes[#scenes]
end

---The scene whose menu the scene is, such as the main menu for a page of Settings, or the scene itself when it is no
---other's menu.
---@param scene table
---@return table
function gameState.getOwningScene(scene)
  return scene.getOwner and scene:getOwner() or scene
end

---The match the scene on top is showing, as the client holds it.
---@return table? match
function gameState.getCurrentMatch()
  local scene = gameState.getTopScene()

  return scene and scene.match
end

---The engine stack of the local human player of the match on screen, which is what a planner reads
---a board off. The engine stack, not the client one: the panels, the cursor and the row limit are
---all fields of the engine that PlayerStack wraps.
---@return table? stack
function gameState.getLocalEngineStack()
  local match = gameState.getCurrentMatch()
  local stacks = match and match.stacks or {}
  for i, player in ipairs(match and match.players or {}) do
    if player.isLocal and player.human and stacks[i] then
      return stacks[i].engine
    end
  end

  return nil
end

return gameState
