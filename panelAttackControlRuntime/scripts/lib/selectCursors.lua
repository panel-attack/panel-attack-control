-- Reads the players' cursors on character select's grid: where each is and what it has handed its player's inputs to.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")

local selectCursors = {}

-- The cursor of the player with the number on the character select on top
---@param playerNumber integer
---@return table?
function selectCursors.findCursor(playerNumber)
  for _, cursor in ipairs(gameState.getTopScene().ui.cursors) do
    if cursor.player.playerNumber == playerNumber then
      return cursor
    end
  end
end

-- The cursor findCursor finds, for a player known to be on character select
---@param playerNumber integer
---@return table
function selectCursors.getCursor(playerNumber)
  return assert(selectCursors.findCursor(playerNumber), "player " .. playerNumber .. " has no cursor")
end

-- The description of the grid element under the cursor, such as stageSelection
---@param cursor table
---@return string?
function selectCursors.getDescriptionUnder(cursor)
  local element = cursor:getElementAt(cursor.selectedGridPos.y, cursor.selectedGridPos.x)
  return element and element.description
end

-- The element the cursor has handed its player's inputs to, on the per input source API or the older single `focused`.
-- A cursor that focuses the cell it is on, or its content, has handed them to what that focuses.
---@param cursor table
---@return table?
function selectCursors.getFocusedChild(cursor)
  local inputSource = cursor.player.inputSource
  if cursor.focusedChild and inputSource then
    local focused = cursor.focusedChild[inputSource]
    local content = cursor:getElementAt(cursor.selectedGridPos.y, cursor.selectedGridPos.x).content
    if focused and (focused.TYPE == "GridElement" or focused == content) then
      return focused.focusedChild[inputSource]
    end
    return focused
  end
  return cursor.focused
end

return selectCursors
