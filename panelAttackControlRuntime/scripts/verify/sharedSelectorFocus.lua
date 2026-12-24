--- Open the same character select selector with both local players and check each can leave it
--- In local 2p Vs both keyboard players move onto one shared selector (stage by default) and open it,
--- then one confirms or cancels and the other must still be able to leave. Runs all four orders:
--- player 1 or 2 leaving first, by confirming or canceling. Fails when a cursor stays stuck.
--- @arg selector  The grid element both players open, stageSelection by default
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local selectCursors = require("tools.panelAttackControlRuntime.scripts.lib.selectCursors")
local uiTree = require("tools.panelAttackControlRuntime.scripts.lib.uiTree")

local KEYS = menus.PLAYER_KEYS

-- What the cursor has handed its player's inputs to, and whether that has the focus
local function describeFocus(cursor)
  local focused = selectCursors.getFocusedChild(cursor)
  if not focused then
    return "nothing"
  end
  local hasFocus = uiTree.isFocused(focused, cursor.player.inputSource)
  return tostring(focused.TYPE) .. (hasFocus and " (hasFocus)" or " (hasFocus=false)")
end

local function describe(bot, label)
  local c1, c2 = selectCursors.getCursor(1), selectCursors.getCursor(2)
  bot:log(label .. ": p1 on " .. tostring(selectCursors.getDescriptionUnder(c1)) .. " focusing " .. describeFocus(c1)
    .. ", p2 on " .. tostring(selectCursors.getDescriptionUnder(c2)) .. " focusing " .. describeFocus(c2))
end

local function moveOnto(bot, playerIndex, element)
  local cursor = selectCursors.getCursor(playerIndex)
  for _ = 1, 12 do
    if selectCursors.getDescriptionUnder(cursor) == element then
      return
    end
    bot:tap(KEYS[playerIndex].left, 8)
  end
  bot:fail("player " .. playerIndex .. " never reached " .. element .. ", on " .. selectCursors.getDescriptionUnder(cursor))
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
  if not (selectCursors.getFocusedChild(selectCursors.getCursor(1)) and selectCursors.getFocusedChild(selectCursors.getCursor(2))) then
    bot:fail(label .. ": both players did not get the selector open")
  end
  bot:takeShot(("both-open-p%d-%s"):format(first, how))

  bot:tap(how == "confirms" and KEYS[first].swap or KEYS[first].back, 10)
  describe(bot, label .. ", after p" .. first .. " left")
  if selectCursors.getFocusedChild(selectCursors.getCursor(first)) then
    bot:fail(label .. ": player " .. first .. " is still in the selector after leaving it")
  end

  bot:tap(KEYS[second].back, 10)
  describe(bot, label .. ", after p" .. second .. " backed out")
  if selectCursors.getFocusedChild(selectCursors.getCursor(second)) then
    bot:takeShot(("stuck-p%d-%s"):format(second, how))
    bot:fail(label .. ": player " .. second .. " is stuck in " .. selector .. " after backing out")
  end
  bot:tap(KEYS[second].left, 8)
  if selectCursors.getDescriptionUnder(selectCursors.getCursor(second)) == selector then
    bot:fail(label .. ": player " .. second .. "'s cursor did not move off " .. selector)
  end
  bot:log(label .. ": player " .. second .. " left and moved to " .. selectCursors.getDescriptionUnder(selectCursors.getCursor(second)))
end

return function(bot)
  local selector = bot:getArg("selector") or "stageSelection"
  menus.waitForMainMenu(bot)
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
