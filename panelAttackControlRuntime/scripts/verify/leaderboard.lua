--- Open the lobby's leaderboard, move through it with the keys and a drag, and leave it
--- Logs in to the server and opens the leaderboard: on the lobby of tabs its tab, picked with the next tab key, on the older lobby
--- the board over the lobby menu, opened with select. Checks the keys and a drag of the mouse each move through it, then leaves:
--- the previous tab key picks the tab before, and back closes the older board for the lobby menu to take the directions again.
--- On the lobby of tabs the leaderboard opens on this player's own line when they are ranked, under the filters over the lines.
--- The server needs more ranked players than the leaderboard shows at once: on the lobby of tabs that many its filters let
--- through, of this player's league and with a ranked game in the last 90 days, at least 12 of them ranked below this player.
--- @required server  the address to log in to, such as localhost
--- @arg port  the server's port
--- @arg name  the name to log in with, BoardReader if not given
local LobbyScene = require("client.src.scenes.LobbyScene")
local NetClient = require("client.src.network.NetClient")
local InputSource = require("client.src.input.InputSource")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local mouse = require("tools.panelAttackControlRuntime.scripts.lib.mouse")
local onlineLobby = require("tools.panelAttackControlRuntime.scripts.lib.onlineLobby")

local KEYS = menus.PLAYER_KEYS[1]

-- Drags the mouse from the point straight up or down by the canvas pixels
---@param bot ScriptBot
---@param x number
---@param y number
---@param pixels number
local function dragVertically(bot, x, y, pixels)
  mouse.useDrivenButton()
  mouse.sendMouseDown(bot, x, y)
  mouse.moveMouse(bot, x, y, x, y + pixels, 6)
  mouse.sendMouseUp(bot, x, y + pixels)
  bot:wait(2)
  mouse.restoreMouse()
end

-- Opens the older lobby's board over its menu, scrolls it with the keys and a drag, and closes it with back
---@param bot ScriptBot
---@param lobby table
local function checkBoardOverLobby(bot, lobby)
  local leaderboard = lobby.leaderboard

  menus.chooseEntry(bot, "lb_show_board")
  if not bot:waitForState(function() return leaderboard.isVisible and leaderboard.data ~= nil end, 300) then
    bot:fail("the leaderboard did not open with its rows: visible " .. tostring(leaderboard.isVisible))
  end
  if not leaderboard:hasFocus(InputSource.anyPlayer) then
    bot:fail("the open leaderboard does not have the focus")
  end
  local rowCount = #leaderboard.data
  bot:log("the leaderboard opened with " .. rowCount .. " rows, showing " .. leaderboard.firstVisibleIndex .. " to "
    .. leaderboard.lastVisibleIndex)
  if rowCount <= leaderboard.visibleEntries then
    bot:fail("the server has too few ranked players to scroll the leaderboard")
  end
  bot:takeShot("leaderboard")

  local menuIndex = lobby.lobbyMenu.selectedIndex
  local first = leaderboard.firstVisibleIndex
  bot:tap("down", 10)
  bot:tap("down", 10)
  if leaderboard.firstVisibleIndex ~= first + 2 then
    bot:fail("two downs moved the first row from " .. first .. " to " .. leaderboard.firstVisibleIndex)
  end
  if lobby.lobbyMenu.selectedIndex ~= menuIndex then
    bot:fail("down moved the lobby menu behind the leaderboard")
  end
  bot:log("two downs scrolled to rows " .. leaderboard.firstVisibleIndex .. " to " .. leaderboard.lastVisibleIndex)
  first = leaderboard.firstVisibleIndex
  bot:tap("right", 10)
  if leaderboard.firstVisibleIndex <= first then
    bot:fail("right did not page down from row " .. first)
  end
  bot:log("right paged to rows " .. leaderboard.firstVisibleIndex .. " to " .. leaderboard.lastVisibleIndex)

  local x, y = mouse.getCenter(leaderboard)
  first = leaderboard.firstVisibleIndex
  dragVertically(bot, x, y, 90)
  if leaderboard.firstVisibleIndex == first then
    bot:fail("a drag of 90 canvas pixels down did not scroll the leaderboard from row " .. first)
  end
  bot:log("a drag of 90 canvas pixels down scrolled from row " .. first .. " to " .. leaderboard.firstVisibleIndex)
  if not leaderboard.isVisible or not leaderboard:hasFocus(InputSource.anyPlayer) then
    bot:fail("the drag closed the leaderboard or took its focus")
  end

  bot:tap(menus.PLAYER_KEYS[1].back, 20)
  if leaderboard.isVisible then
    bot:fail("back did not close the leaderboard")
  end
  menuIndex = lobby.lobbyMenu.selectedIndex
  bot:tap("down", 10)
  if lobby.lobbyMenu.selectedIndex == menuIndex then
    bot:fail("the lobby menu did not take down after the leaderboard closed")
  end
  bot:log("back closed the leaderboard and the lobby menu took the directions again")
end

-- Returns the place of the leaderboard tab's selected line among the lines it lists
---@param menu table the tab's menu of lines
---@return integer
local function getSelectedLine(menu)
  return onlineLobby.getLeaderboard().firstLine + menu.selectedIndex - 1
end

-- Picks the lobby of tabs' leaderboard, moves through its lines with the keys and a drag, and picks the tab before it
---@param bot ScriptBot
---@param lobby table
local function checkLeaderboardTab(bot, lobby)
  local menu = menus.getRowsHolder(lobby).menu
  onlineLobby.pickTab(bot, onlineLobby.TABS.leaderboard)
  if not bot:waitForState(function()
    return onlineLobby.findLeaderboard() ~= nil
  end, 300) then
    bot:fail("the leaderboard tab never got the ranked players")
  end
  bot:wait(10)
  local leaderboard = onlineLobby.getLeaderboard()
  local line = getSelectedLine(menu)
  bot:log("the leaderboard tab lists " .. leaderboard.lineCount .. " ranked players, line " .. line .. " selected")
  if leaderboard.ownLine and line ~= leaderboard.ownLine then
    bot:fail("the leaderboard opened on line " .. line .. ", not on the player's own line " .. leaderboard.ownLine)
  end
  local _, maxScroll = menu:getMaxScroll()
  if maxScroll == 0 then
    bot:fail("the leaderboard tab lists too few ranked players to scroll")
  end
  bot:takeShot("leaderboard")

  onlineLobby.moveToRows(bot)
  if getSelectedLine(menu) ~= line then
    bot:fail("reaching the lines moved from line " .. line .. " to line " .. getSelectedLine(menu))
  end
  local scroll = menu.scrollY
  for _ = 1, 12 do
    bot:tap(KEYS.down, 6)
  end
  if getSelectedLine(menu) ~= line + 12 then
    bot:fail("twelve downs moved from line " .. line .. " to line " .. getSelectedLine(menu))
  end
  if menu.scrollY >= scroll then
    bot:fail("twelve downs to line " .. getSelectedLine(menu) .. " did not scroll the lines from " .. scroll)
  end
  bot:log("twelve downs moved to line " .. getSelectedLine(menu) .. ", scrolling the lines from " .. scroll .. " to " .. menu.scrollY)
  bot:takeShot("leaderboard-scrolled")

  local x, y = mouse.getCenter(menu)
  scroll = menu.scrollY
  dragVertically(bot, x, y, 90)
  if menu.scrollY == scroll then
    bot:fail("a drag of 90 canvas pixels down did not scroll the leaderboard from " .. scroll)
  end
  bot:log("a drag of 90 canvas pixels down scrolled the lines from " .. scroll .. " to " .. menu.scrollY)
  if onlineLobby.getPickedTabIndex() ~= onlineLobby.TABS.leaderboard then
    bot:fail("the drag left the leaderboard tab")
  end

  bot:tap(KEYS.raise, 20)
  if onlineLobby.getPickedTabIndex() ~= onlineLobby.TABS.singlePlayer then
    bot:fail("the previous tab key did not pick Single Player from the leaderboard")
  end
  bot:log("the previous tab key picked Single Player")
end

return function(bot)
  menus.waitForMainMenu(bot)
  onlineLobby.setPlayerName(bot:getArg("name") or "BoardReader")
  GAME.navigationStack:push(LobbyScene({serverIp = bot:getArg("server"), serverPort = tonumber(bot:getArg("port"))}))
  bot:waitForScene("LobbyScene", 120)
  local loggedIn = bot:waitForState(function()
    return GAME.netClient.state ~= NetClient.STATES.LOGIN and GAME.netClient.state ~= NetClient.STATES.OFFLINE
  end, 60 * 15)
  if not loggedIn then
    bot:fail("not logged in: " .. tostring(GAME.netClient.loginState))
  end
  bot:waitSeconds(2)
  local lobby = gameState.getTopScene()
  if onlineLobby.hasTabs() then
    checkLeaderboardTab(bot, lobby)
  else
    checkBoardOverLobby(bot, lobby)
  end
  bot:quit()
end
