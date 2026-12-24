--- Check that a bug report stays open while the online room under it closes and while a match starts and ends under it
--- Runs as one of two games in the same lobby. The guest first leaves character select while the host is typing a report, which
--- the host then finishes and sends. In a second room the guest readies up while the host, who is ready, is typing one: the match
--- runs under the report, and the host goes on typing until after the guest leaves it.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @required server  the address of a server that stores bug reports; the host sends it one
--- @arg port  the server's port, 49569 by default
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.cpu.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.cpu.league.Controllers")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local onlineLobby = require("tools.panelAttackControlRuntime.scripts.lib.onlineLobby")
local checks = require("tools.panelAttackControlRuntime.scripts.lib.checks")

local PARTNER_FRAMES = 60 * 60
local HOLD_SECONDS = 1.2
-- long enough for the host to open a report and start typing, readying up first in the second room
local WRITING_SECONDS = 12
local MATCH_SECONDS = 6
local FIRST_HALF = "The other player's cursor"
local SECOND_HALF = " stayed on the screen."

-- Returns the names of the scenes on the stack, bottom first
---@return string
local function listScenes()
  local names = {}
  for i, scene in ipairs(GAME.navigationStack.scenes) do
    names[i] = scene.name
  end
  return table.concat(names, " > ")
end

-- Has the review send to the server under test. The game sends reports to the public server's port whatever the lobby's is.
---@param bot ScriptBot
---@param review BugReportReviewScene
local function sendToTestedServer(bot, review)
  local send = review.send
  local serverAddress = assert(bot:getArg("server"), "--server is required")
  local port = math.floor(tonumber(bot:getArg("port")) or 49569)
  review.send = function(scene)
    send(scene)
    local upload = assert(scene.upload, "sending the report started no upload")
    upload.serverAddress, upload.port = serverAddress, port
  end
end

---@param bot ScriptBot
local function enterRoomAsHost(bot)
  bot:waitForState(onlineLobby.hasListedPlayer, PARTNER_FRAMES)
  onlineLobby.chooseVersus(bot)
  checks.expect(bot, bot:waitForState(function()
    return OnlineRoom.isInCharacterSelect(bot)
  end, PARTNER_FRAMES), "the room opened")
end

-- Opens a report by holding Up and Start and types into it, going on typing
---@param bot ScriptBot
---@return table scene
local function startWritingReport(bot)
  bot:sendKeyDown("up")
  bot:hold(menus.PLAYER_KEYS[1].start, HOLD_SECONDS)
  bot:sendKeyUp("up")
  bot:waitForScene("BugReportScene", 120)
  bot:wait(20)
  bot:enterText(FIRST_HALF)
  bot:wait(5)
  return gameState.getTopScene()
end

---@param bot ScriptBot
local function playAsHost(bot, driver)
  enterRoomAsHost(bot)
  -- until a device is picked, holding a button picks one
  menus.claimDevices(bot, {"z"})
  local report = startWritingReport(bot)
  bot:takeShot("1-writing-in-character-select")
  bot:log("writing over " .. listScenes())
  checks.expect(bot, bot:waitForState(function()
    return GAME.battleRoom == nil
  end, PARTNER_FRAMES), "the guest left the room")
  bot:wait(30)
  bot:takeShot("2-opponent-left-still-writing")
  bot:log("after the guest left: " .. listScenes())
  checks.expect(bot, gameState.getTopScene() == report, "the report is still shown")
  checks.expect(bot, report.descriptionField.isEditing, "the host is still typing")
  bot:enterText(SECOND_HALF)
  bot:tap("return", 20)
  checks.expect(bot, report.descriptionField.value == FIRST_HALF .. SECOND_HALF, "the whole text is kept")
  bot:selectEntry("bug_report_review", {exact = true})
  bot:tapSelect(20)
  bot:waitForScene("BugReportReviewScene", 120)
  local review = gameState.getTopScene()
  sendToTestedServer(bot, review)
  bot:tap("right")
  bot:tapSelect(20)
  checks.expect(bot, bot:waitForState(function()
    return review.upload ~= nil and review.upload:isDone()
  end, 60 * 15), "the server answered")
  bot:wait(5)
  bot:takeShot("3-sent")
  checks.expect(bot, review.status.text == "bug_report_sent", "the report was stored, the player reads " .. review.status.text)
  bot:tapBack(30)
  checks.expect(bot, bot:getSceneName() == "LobbyScene", "back after sending shows the lobby")

  enterRoomAsHost(bot)
  OnlineRoom.pressReady(bot, driver)
  report = startWritingReport(bot)
  checks.expect(bot, bot:waitForState(function()
    local match = gameState.getTopGameScene().match
    return match ~= nil and match.engine.clock > 0
  end, PARTNER_FRAMES), "the match started under the report")
  bot:waitSeconds(3)
  bot:takeShot("4-match-under-the-report")
  bot:log("in the match: " .. listScenes())
  checks.expect(bot, gameState.getTopScene() == report, "the report is shown over the match")
  checks.expect(bot, report.descriptionField.isEditing, "the host is still typing during the match")
  checks.expect(bot, not gameState.getTopGameScene().match.isPaused, "the match goes on")
  checks.expect(bot, bot:waitForState(function()
    return GAME.battleRoom == nil
  end, PARTNER_FRAMES), "the guest left the match")
  bot:wait(30)
  bot:enterText(SECOND_HALF)
  bot:takeShot("5-report-after-the-match")
  bot:log("after the match: " .. listScenes())
  checks.expect(bot, report.descriptionField.value == FIRST_HALF .. SECOND_HALF, "the whole text is kept")
  bot:tap("return", 20)
  bot:tapBack(30)
  checks.expect(bot, bot:getSceneName() == "LobbyScene", "back from the report shows the lobby")
end

---@param bot ScriptBot
local function enterRoomAsGuest(bot)
  checks.expect(bot, bot:waitForState(function(state)
    return bot:getSceneName() == "LobbyScene" and (state.incomingChallenges or 0) > 0
  end, PARTNER_FRAMES * 2), "a challenge arrived")
  bot:waitSeconds(1)
  onlineLobby.chooseVersus(bot)
  checks.expect(bot, bot:waitForState(function()
    return OnlineRoom.isInCharacterSelect(bot)
  end, 600), "accepting opened the room")
end

---@param bot ScriptBot
local function playAsGuest(bot, driver)
  enterRoomAsGuest(bot)
  bot:waitSeconds(WRITING_SECONDS)
  OnlineRoom.abandonRoom(bot, "the guest leaves character select")
  enterRoomAsGuest(bot)
  bot:waitSeconds(WRITING_SECONDS)
  OnlineRoom.pressReady(bot, driver)
  checks.expect(bot, bot:waitForState(function()
    return OnlineRoom.isInOnlineMatch(bot)
  end, PARTNER_FRAMES), "the match started")
  bot:waitSeconds(MATCH_SECONDS)
  GAME.netClient:logout()
  bot:waitSeconds(2)
end

return function(bot)
  menus.waitForMainMenu(bot)
  onlineLobby.setPlayerName(bot:getArg("name"))
  OnlineRoom.enterLobby(bot)
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)
  if bot:getArg("role") == "host" then
    playAsHost(bot, driver)
  else
    playAsGuest(bot, driver)
  end
  bot:quit()
end
