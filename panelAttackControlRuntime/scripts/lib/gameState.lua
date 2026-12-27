-- Where the game currently is, for the scripts that have to reach into it.
--
-- Every script that plays or watches a match needs the same few answers - which scene is on top,
-- which match it is showing, which stack this client is playing - and each one used to walk the
-- navigation stack for itself. Finding them is not something a script gets to have an opinion
-- about, so they are answered here once.
---@class GameState
local gameState = {}

---The scene on top of the game's own navigation stack, whatever is open over it.
---@return table? scene # nil while the game starts, before it has a scene
function gameState.findTopGameScene()
  local scenes = GAME and GAME.navigationStack and GAME.navigationStack.scenes

  return scenes and scenes[#scenes]
end

---The scene the player's presses go to: the one open over the game, such as a bug report, or else the game's own.
---@return table? scene # nil while the game starts, before it has a scene
function gameState.findTopScene()
  local overlayStack = GAME and GAME.overlayStack
  if overlayStack and overlayStack:isOpen() then
    return overlayStack.scenes[#overlayStack.scenes]
  end
  return gameState.findTopGameScene()
end

---The scene findTopScene finds, for a script that runs once the game has started.
---@return table scene
function gameState.getTopScene()
  return assert(gameState.findTopScene(), "the game has no scene yet")
end

---The first local human player's column of settings on match setup, nil on another scene or an older checkout's grid.
---@param scene table
---@return table? column
function gameState.findSetupColumn(scene)
  -- the scene has no columns until it is loaded
  if scene.name ~= "MatchSetupScene" or not scene.columns then
    return nil
  end
  for _, column in ipairs(scene.columns) do
    if column.player.isLocal and column.player.human then
      return column
    end
  end
end

-- what the older grid called the element of each setting that isn't named after its setting alone
local SETUP_ELEMENTS = {ready = "readyButton", input = "changeInputButton"}

---The setting whose row the player has selected, by the name the older grid gave its element, such as levelSelection.
---@param column table
---@return string
function gameState.getSetupElement(column)
  local setting = column:getSelectedSetting()
  return SETUP_ELEMENTS[setting] or setting .. "Selection"
end

---What every player's column on match setup shows: whether they are ready, the selected row, and in an open picker the folder,
---row and tile. Nil on another scene or an older checkout's grid.
---@param scene table
---@return string? description
function gameState.describeSetupSelections(scene)
  if not gameState.findSetupColumn(scene) then
    return nil
  end
  local parts = {}
  for _, column in ipairs(scene.columns) do
    local picker = column.picker
    local menu = (picker or column).menu
    local row = menu.menuItems[menu.selectedIndex]
    parts[#parts + 1] = table.concat({tostring(column.player.settings.wantsReady), tostring(picker and picker.options.folder),
                                      tostring(menu.selectedIndex), tostring(row and row.selectedButtonIndex)}, ":")
  end

  return table.concat(parts, ",")
end

---The scene findTopGameScene finds, for a script that runs once the game has started.
---@return table scene
function gameState.getTopGameScene()
  return assert(gameState.findTopGameScene(), "the game has no scene yet")
end

---The scene whose menu the scene is, such as the main menu for a page of Settings, or the scene itself when it is no
---other's menu.
---@param scene table
---@return table
function gameState.getOwningScene(scene)
  return scene.getOwner and scene:getOwner() or scene
end

---The match the game's scene on top is showing, as the client holds it, whatever is open over it.
---@return table? match
function gameState.findCurrentMatch()
  local scene = gameState.findTopGameScene()

  return scene and scene.match
end

---The match findCurrentMatch finds, for a script that runs while a match is on screen.
---@return table match
function gameState.getCurrentMatch()
  return assert(gameState.findCurrentMatch(), "no match is on screen")
end

---The battle room the player is in, for a script that runs while one is open. Declared as a plain table since which kind
---of room it is, such as a Challenge Mode run's, is up to the mode the script opened.
---@return table battleRoom
function gameState.getBattleRoom()
  return assert(GAME.battleRoom, "no battle room is open")
end

---The engine stack of the local human player of the match on screen, which is what a planner reads
---a board off. The engine stack, not the client one: the panels, the cursor and the row limit are
---all fields of the engine that PlayerStack wraps.
---@return table? stack
function gameState.getLocalEngineStack()
  local match = gameState.findCurrentMatch()
  local stacks = match and match.stacks or {}
  for i, player in ipairs(match and match.players or {}) do
    if player.isLocal and player.human and stacks[i] then
      return stacks[i].engine
    end
  end

  return nil
end

return gameState
