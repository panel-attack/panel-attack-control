--- Take a screenshot and copy stack info, and check each confirms with a notification that slides in and leaves on its own
--- On the main menu presses f2, photographs the notification and waits for it to leave, then presses f2 five times
--- and photographs three notifications shown with two waiting their turn. In a Vs Self match presses ctrl+c and does the same.
--- Checks a screenshot file was written and the clipboard holds the stacks.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local notifications = require("tools.panelAttackControlRuntime.scripts.lib.notifications")

-- the notification has slid in after 0.45 seconds
local RISEN_FRAMES = 30
-- sliding in, holding and leaving take 3.8 seconds; five notifications take two turns, staggered
local GONE_FRAMES = 60 * 12

-- Text and how far right of its place each shown notification is, top first, then how many wait
---@return string
local function describeNotifications()
  local parts = {}
  for _, notification in ipairs(GAME.notificationCenter.notifications) do
    parts[#parts + 1] = string.format("%q+%.0fpx", notification.label.text, notifications.getSlideOffset(notification))
  end
  return "{" .. table.concat(parts, ", ") .. "} with " .. #GAME.notificationCenter.waiting .. " waiting"
end

---@param bot ScriptBot
---@param expectedText string
---@param shotName string
local function expectOneNotification(bot, expectedText, shotName)
  bot:wait(RISEN_FRAMES)
  bot:log(shotName .. " notifications: " .. describeNotifications())
  local shown = GAME.notificationCenter.notifications
  if #shown ~= 1 or shown[1].label.text ~= expectedText or notifications.getSlideOffset(shown[1]) ~= 0 then
    bot:fail("expected one " .. expectedText .. " notification in its place, found " .. describeNotifications())
  end
  bot:takeShot(shotName)
end

---@param bot ScriptBot
---@param shotName string
local function expectNotificationsGone(bot, shotName)
  local gone = bot:waitForState(function()
    return #GAME.notificationCenter.notifications == 0 and #GAME.notificationCenter.waiting == 0
  end, GONE_FRAMES)
  if not gone then
    bot:fail("the notifications did not leave on their own: " .. describeNotifications())
  end
  bot:log("notifications gone on frame " .. bot:getFrame())
  bot:takeShot(shotName)
end

---@param bot ScriptBot
---@param tap fun()
---@param shotName string
local function expectAStack(bot, tap, shotName)
  for _ = 1, 5 do
    tap()
  end
  bot:wait(RISEN_FRAMES * 3)
  bot:log(shotName .. " notifications: " .. describeNotifications())
  if #GAME.notificationCenter.notifications ~= 3 or #GAME.notificationCenter.waiting ~= 2 then
    bot:fail("five notifications should show three with two waiting, found " .. describeNotifications())
  end
  bot:takeShot(shotName)
end

local function countScreenshots()
  return #love.filesystem.getDirectoryItems("screenshots")
end

return function(bot)
  menus.waitForMainMenu(bot)

  local before = countScreenshots()
  bot:tap("f2", 0)
  expectOneNotification(bot, "notification_screenshot_saved", "screenshot-notification")
  bot:wait(10)
  if countScreenshots() ~= before + 1 then
    bot:fail("f2 should have written one screenshot, the folder went from " .. before .. " to " .. countScreenshots())
  end
  bot:log("screenshot written, " .. countScreenshots() .. " in the folder")
  expectNotificationsGone(bot, "screenshot-notification-gone")

  expectAStack(bot, function() bot:tap("f2", 2) end, "screenshot-notification-stack")
  expectNotificationsGone(bot, "screenshot-notification-stack-gone")

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)

  local function copy()
    bot:sendKeyDown("lctrl")
    bot:wait(2)
    bot:tap("c", 2)
    bot:sendKeyUp("lctrl")
    bot:wait(2)
  end
  love.system.setClipboardText("")
  copy()
  expectOneNotification(bot, "notification_stack_copied", "stack-copied-notification")
  local clipboard = love.system.getClipboardText()
  if not clipboard:find("\"P1\"") then
    bot:fail("the clipboard should hold the stacks, but holds " .. clipboard:sub(1, 80))
  end
  bot:log("clipboard holds " .. #clipboard .. " characters of stack info")
  expectNotificationsGone(bot, "stack-copied-notification-gone")

  expectAStack(bot, copy, "stack-copied-notification-stack")
  expectNotificationsGone(bot, "stack-copied-notification-stack-gone")
  bot:log(bot:summarizeState())
  bot:quit()
end
