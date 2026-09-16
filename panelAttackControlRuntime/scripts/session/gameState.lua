-- Where the game currently is, for the scripts that have to reach into it.
--
-- Every script that plays or watches a match needs the same few answers - which scene is on top,
-- which match it is showing, which stack this client is playing - and each one used to walk the
-- navigation stack for itself. Finding them is not something a script gets to have an opinion
-- about, so they are answered here once.
---@class GameState
local gameState = {}

---The scene on top of the navigation stack.
---@return table? scene
function gameState.currentScene()
  local scenes = GAME and GAME.navigationStack and GAME.navigationStack.scenes

  return scenes and scenes[#scenes]
end

---The match the scene on top is showing, as the client holds it.
---@return table? match
function gameState.currentMatch()
  local scene = gameState.currentScene()

  return scene and scene.match
end

---The same match as the engine holds it, which is what a computer player is built against.
---@return table? match
function gameState.engineMatch()
  local match = gameState.currentMatch()

  return match and match.engine or match
end

---The engine stack of the local human player of the match on screen, which is what a planner reads
---a board off. The engine stack, not the client one: the panels, the cursor and the row limit are
---all fields of the engine that PlayerStack wraps.
---@return table? stack
function gameState.localStack()
  local match = gameState.currentMatch()
  for _, player in ipairs(match and match.players or {}) do
    if player.isLocal and player.human and player.stack then
      return player.stack.engine
    end
  end

  return nil
end

return gameState
