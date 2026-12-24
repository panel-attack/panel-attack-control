--- Report bugs from Settings > Help and by holding Up and Start in a match, to a server run beside the game
--- Checks what the server stores, with and without the screenshot, and what the player reads when it stores nothing or is down.
--- Photographs every step.
--- @arg canvas  size of the canvas on the report's screens, such as 720x1280 or a phone's 390x844; 1280x720 if left out
local FileUtils = require("client.src.FileUtils")
local consts = require("common.engine.consts")
local socket = require("socket")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local leaks = require("tools.panelAttackControlRuntime.scripts.lib.leaks")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local serverModules = require("tools.panelAttackControlRuntime.scripts.lib.serverModules")

local REPORT_DIRECTORY = "bugReportCheck"
local HOLD_SECONDS = 1.2
local UPLOAD_FRAMES = 60 * 15
local DESCRIPTION = "Garbage fell twice after my second chain, and the board jumped down a row while I was still swapping. " ..
                    "It happened again in the next match, right after a combo of six."

-- Removes every report the check stored
local function removeReports()
  for _, name in ipairs(love.filesystem.getDirectoryItems(REPORT_DIRECTORY)) do
    love.filesystem.remove(REPORT_DIRECTORY .. "/" .. name)
  end
  love.filesystem.remove(REPORT_DIRECTORY)
end

-- Starts a server on the game's port, updated each frame it has something to do, as its own update waits for that
---@param bot ScriptBot
---@return table server
local function startServer(bot)
  serverModules.provideLibraries()
  local server = require("server.tests.ServerTesting").getTestServer()
  -- the tests' server has an update of its own that leaves out the sockets
  server.update = nil
  server.errorReportDirectory = love.filesystem.getSaveDirectory() .. "/" .. REPORT_DIRECTORY
  server:start()
  bot:watch(function()
    if not server.socket then
      return
    end
    local sockets = {server.socket}
    local hasAnswers = false
    for _, connection in pairs(server.connections) do
      sockets[#sockets + 1] = connection.socket
      hasAnswers = hasAnswers or connection.outgoingMessageQueue:len() > 0
    end
    if hasAnswers or #socket.select(sockets, nil, 0) > 0 then
      server:update()
    end
  end)
  return server
end

-- Returns the reports stored, by when they arrived
---@return table[]
local function readReports()
  local reports = {}
  for _, name in ipairs(love.filesystem.getDirectoryItems(REPORT_DIRECTORY)) do
    reports[#reports + 1] = FileUtils.readJsonFile(REPORT_DIRECTORY .. "/" .. name)
  end
  return reports
end

---@param bot ScriptBot
---@param isTrue any
---@param reason string
local function check(bot, isTrue, reason)
  if not isTrue then
    bot:fail(reason .. ": " .. bot:summarizeState())
  end
end

-- Opens the row of the report's page with the title
---@param bot ScriptBot
---@param title string
local function openRow(bot, title)
  check(bot, bot:selectEntry(title, {exact = true}), "no row " .. title)
  bot:tapSelect(20)
end

-- Waits for the report to open and gives the canvas the size asked for, as a report opened from a portrait game has. The
-- screens a report is opened from need the game's size.
---@param bot ScriptBot
local function waitForReport(bot)
  bot:waitForScene("BugReportScene", 120)
  local canvas = bot:getArg("canvas") or "1280x720"
  local width, height = canvas:match("^(%d+)x(%d+)$")
  if not width then
    bot:fail("--canvas=" .. canvas .. " is not a size such as 720x1280")
  end
  GAME:setCanvasSize(math.floor(width), math.floor(height))
end

-- Checks that the report takes typing without a press, once the keys that opened it are let go
---@param bot ScriptBot
local function checkTypingStarted(bot)
  bot:wait(20)
  check(bot, gameState.getTopScene().descriptionField.isEditing, "the opened report didn't start typing")
end

-- Ends typing nothing into the report with return and opens its review
---@param bot ScriptBot
local function openReviewWithoutDescription(bot)
  checkTypingStarted(bot)
  bot:tap("return", 20)
  openRow(bot, "bug_report_review")
  bot:waitForScene("BugReportReviewScene", 120)
end

-- Opens a report over the scene shown, by holding Up and Start
---@param bot ScriptBot
local function openReportByHolding(bot)
  bot:sendKeyDown("up")
  bot:hold(menus.PLAYER_KEYS[1].start, HOLD_SECONDS)
  bot:sendKeyUp("up")
  waitForReport(bot)
end

-- Gives the canvas the game's size again and goes back from the report
---@param bot ScriptBot
local function leaveReport(bot)
  GAME:setCanvasSize(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT)
  bot:tapBack(30)
end

-- Moves to the button of the review's answers with left or right and presses it
---@param bot ScriptBot
---@param button table
---@param key string "left" or "right"
local function pressAnswer(bot, button, key)
  local scene = gameState.getTopScene()
  if scene.answers:getControl() ~= button then
    bot:tap(key)
  end
  check(bot, scene.answers:getControl() == button, key .. " didn't reach the answer " .. button.title.text)
  bot:tapSelect(20)
end

-- Sends the report and waits until the player reads how it went
---@param bot ScriptBot
---@param expectedText string localization key
---@param shotName string
local function sendReport(bot, expectedText, shotName)
  local scene = gameState.getTopScene()
  pressAnswer(bot, scene.sendButton, "right")
  local isAnswered = bot:waitForState(function()
    return scene.upload ~= nil and scene.upload:isDone()
  end, UPLOAD_FRAMES)
  check(bot, isAnswered, "the report was never answered")
  bot:wait(5)
  bot:takeShot(shotName)
  check(bot, scene.status.text == expectedText, "the player reads " .. tostring(scene.status.text) .. ", not " .. expectedText)
end

-- Writes a description in the report's field and ends typing with return, which must leave the menu where it was
---@param bot ScriptBot
---@param shotName string
local function describe(bot, shotName)
  local scene = gameState.getTopScene()
  local emptyWidth = scene.descriptionField.layoutRect.width
  bot:enterText(DESCRIPTION)
  bot:wait(10)
  bot:takeShot(shotName)
  check(bot, scene.descriptionField.layoutRect.width == emptyWidth, "typing changed the field's width from " .. emptyWidth)
  bot:tap("return", 20)
  check(bot, not scene.descriptionField.isEditing, "return didn't end typing")
  check(bot, scene.descriptionField.value == DESCRIPTION, "the field holds " .. scene.descriptionField.value)
end

-- Reports a bug from the Help menu and checks what the server stored
---@param bot ScriptBot
local function reportFromHelp(bot)
  menus.openSettingsPage(bot, "op_help")
  bot:takeShot("1-help")
  openRow(bot, "op_report_bug")
  waitForReport(bot)
  checkTypingStarted(bot)
  bot:takeShot("2-describe-empty")
  describe(bot, "3-describe-typing")
  openRow(bot, "bug_report_review")
  bot:waitForScene("BugReportReviewScene", 120)
  bot:wait(20)
  bot:takeShot("4-review")
  local scene = gameState.getTopScene()
  local _, unscrolledY = scene.reportLabel:getScreenPos()
  for _ = 1, 10 do
    bot:tap("down", 2)
  end
  bot:takeShot("5-review-scrolled")
  local _, scrolledY = scene.reportLabel:getScreenPos()
  check(bot, scrolledY < unscrolledY, "down didn't scroll the report")
  sendReport(bot, "bug_report_sent", "6-sent")

  local reports = readReports()
  check(bot, #reports == 1, "the server stored " .. #reports .. " reports, not 1")
  check(bot, reports[1].description == DESCRIPTION, "the stored description is " .. tostring(reports[1].description))
  check(bot, reports[1].screenshot, "the stored report has no screenshot")
  bot:log("stored a report of " .. tostring(reports[1].scene) .. " with a screenshot")
  leaveReport(bot)
  check(bot, menus.getShownMenuTitle() == "op_help", "back after sending didn't return to Help")
end

-- Opens a report and its review over Home, goes back from both, and checks that no report opened until now is still held
---@param bot ScriptBot
local function checkReportsAreLetGo(bot)
  menus.goBackToHome(bot)
  openReportByHolding(bot)
  openReviewWithoutDescription(bot)
  leaveReport(bot)
  bot:tapBack(30)
  check(bot, not GAME.overlayStack:isOpen(), "going back twice didn't close the report")
  check(bot, leaks.report(bot, "a bug report") == 0, "the game still holds a scene of a report the player left")
end

-- Plays a match to game over, then reports a bug from the next one while it runs, without the screenshot
---@param bot ScriptBot
local function reportFromMatch(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, loc("pl_gameover"), "CharacterSelectVsSelfScene")
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  bot:wait(120)

  bot:sendKeyDown("up")
  bot:sendKeyDown(menus.PLAYER_KEYS[1].start)
  bot:wait(36)
  bot:takeShot("6b-hold-in-match")
  waitForReport(bot)
  bot:sendKeyUp(menus.PLAYER_KEYS[1].start)
  bot:sendKeyUp("up")
  checkTypingStarted(bot)
  bot:takeShot("7-describe-from-match")
  openReviewWithoutDescription(bot)
  bot:wait(20)
  bot:takeShot("8-review-from-match")
  local scene = gameState.getTopScene()
  check(bot, scene.report.scene == "VsSelfGameScene", "the report is of " .. tostring(scene.report.scene))
  check(bot, scene.report.replay and scene.report.replay.metadata.completed, "the report holds no finished replay")
  check(bot, scene.report.screenshot, "the report holds no screenshot")

  pressAnswer(bot, scene.removeScreenshotButton, "left")
  bot:wait(10)
  bot:takeShot("9-screenshot-removed")
  check(bot, scene.report.screenshot == nil, "the screenshot stayed in the report")
  check(bot, scene.upload == nil, "removing the screenshot sent the report")
end

return function(bot)
  removeReports()
  local serverLocation = consts.SERVER_LOCATION
  consts.SERVER_LOCATION = "127.0.0.1"
  local server = startServer(bot)

  menus.waitForMainMenu(bot)
  reportFromHelp(bot)
  checkReportsAreLetGo(bot)
  reportFromMatch(bot)

  local storageLimit = server.BUG_REPORT_BYTES_PER_PLAYER
  server.BUG_REPORT_BYTES_PER_PLAYER = 0
  sendReport(bot, "bug_report_not_stored", "10-over-the-player-limit")
  server.BUG_REPORT_BYTES_PER_PLAYER = storageLimit
  sendReport(bot, "bug_report_sent", "11-sent-again")
  local reports = readReports()
  check(bot, #reports == 2, "the server stored " .. #reports .. " reports, not 2")
  local fromMatch = reports[1].scene == "VsSelfGameScene" and reports[1] or reports[2]
  check(bot, fromMatch.replay and not fromMatch.screenshot, "the match's report should hold a replay and no screenshot")
  leaveReport(bot)
  check(bot, bot:getSceneName() == "VsSelfGameScene", "back after sending didn't return to the match")

  server:stop()
  openReportByHolding(bot)
  openReviewWithoutDescription(bot)
  sendReport(bot, "bug_report_no_connection", "12-server-down")

  consts.SERVER_LOCATION = serverLocation
  removeReports()
  bot:quit()
end
