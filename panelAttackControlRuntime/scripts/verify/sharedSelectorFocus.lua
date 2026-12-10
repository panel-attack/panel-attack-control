--- Open the same character select selector with both local players and check each can leave it
--- In local 2p Vs both keyboard players move onto one shared selector (stage by default) and open it,
--- then one confirms or cancels and the other must still be able to leave. Runs all four orders:
--- player 1 or 2 leaving first, by confirming or cancelling. Fails when a cursor stays stuck.
--- @arg selector  The grid element both players open, stageSelection by default
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local KEYS = menus.PLAYER_KEYS

local function findCursor(playerIndex)
  for _, cursor in ipairs(gameState.getTopScene().ui.cursors) do
    if cursor.player.playerNumber == playerIndex then
      return cursor
    end
  end
end

local function getDescriptionUnder(cursor)
  return cursor:getElementAt(cursor.selectedGridPos.y, cursor.selectedGridPos.x).description
end

-- the element the cursor's player has entered: focusedChild per input source, or the older single `focused`
-- A cursor that focuses the cell it is on, or its content, has entered what that focuses.
local function getFocusedChild(cursor)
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

local function focusSummary(cursor)
  local focused = getFocusedChild(cursor)
  if not focused then
    return "nothing"
  end
  local hasFocus
  if type(focused.hasFocus) == "function" then
    hasFocus = focused:hasFocus(cursor.player.inputSource)
  else
    hasFocus = focused.hasFocus
  end
  return tostring(focused.TYPE) .. (hasFocus and " (hasFocus)" or " (hasFocus=false)")
end

local function describe(bot, label)
  local c1, c2 = findCursor(1), findCursor(2)
  bot:log(label .. ": p1 on " .. getDescriptionUnder(c1) .. " focusing " .. focusSummary(c1)
    .. ", p2 on " .. getDescriptionUnder(c2) .. " focusing " .. focusSummary(c2))
end

local function moveOnto(bot, playerIndex, element)
  local cursor = findCursor(playerIndex)
  for _ = 1, 12 do
    if getDescriptionUnder(cursor) == element then
      return
    end
    bot:tap(KEYS[playerIndex].left, 8)
  end
  bot:fail("player " .. playerIndex .. " never reached " .. element .. ", on " .. getDescriptionUnder(cursor))
end

-- both players open the selector, `first` leaves with `leaveKey`, then the other tries to back out and move
local function runCase(bot, selector, first, how)
  local second = 3 - first
  local label = "p" .. first .. " " .. how .. " first"
  moveOnto(bot, 1, selector)
  moveOnto(bot, 2, selector)
  bot:tap(KEYS[1].swap, 10)
  bot:tap(KEYS[2].swap, 10)
  describe(bot, label .. ", both opened")
  if not (getFocusedChild(findCursor(1)) and getFocusedChild(findCursor(2))) then
    bot:fail(label .. ": both players did not get the selector open")
  end
  bot:takeShot(("both-open-p%d-%s"):format(first, how))

  bot:tap(how == "confirms" and KEYS[first].swap or KEYS[first].back, 10)
  describe(bot, label .. ", after p" .. first .. " left")
  if getFocusedChild(findCursor(first)) then
    bot:fail(label .. ": player " .. first .. " is still in the selector after leaving it")
  end

  bot:tap(KEYS[second].back, 10)
  describe(bot, label .. ", after p" .. second .. " backed out")
  if getFocusedChild(findCursor(second)) then
    bot:takeShot(("stuck-p%d-%s"):format(second, how))
    bot:fail(label .. ": player " .. second .. " is stuck in " .. selector .. " after backing out")
  end
  bot:tap(KEYS[second].left, 8)
  if getDescriptionUnder(findCursor(second)) == selector then
    bot:fail(label .. ": player " .. second .. "'s cursor did not move off " .. selector)
  end
  bot:log(label .. ": player " .. second .. " left and moved to " .. getDescriptionUnder(findCursor(second)))
end

return function(bot)
  local selector = bot:getArg("selector") or "stageSelection"
  menus.toMainMenu(bot)
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2pScene", 60)
  menus.claimDevices(bot, {KEYS[1].swap, KEYS[2].swap})

  for _, first in ipairs({1, 2}) do
    for _, how in ipairs({"confirms", "cancels"}) do
      runCase(bot, selector, first, how)
    end
  end
  bot:quit()
end
