--- Flip Endless's style toggle and adjust its speed slider, checking each changes its setting and frees the cursor
--- Flips the style with one select, and again if that left it modern so the speed slider shows, raises the speed
--- with it, and after each checks the setting changed and a direction moves the cursor off the element.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local KEYS = menus.PLAYER_KEYS[1]

-- a direction has to move the cursor, not reach the element
local function checkCursorFree(bot, element)
  bot:tap("left", 8)
  if bot:getState().cursorElement == element then
    bot:fail("the cursor is still held by " .. element .. ": " .. bot:summarizeState())
  end
  bot:log("the cursor left " .. element .. " for " .. tostring(bot:getState().cursorElement))
end

-- one select flips the style
local function switchStyle(bot)
  local styleBefore = bot:getState().style
  menus.moveCursorTo(bot, "styleSelection", "left")
  bot:takeShot("style-toggle-" .. styleBefore)
  bot:tap(KEYS.swap, 10)
  bot:log("style " .. tostring(styleBefore) .. " -> " .. tostring(bot:getState().style))
  if bot:getState().style == styleBefore then
    bot:fail("the style toggle did not change the style: " .. bot:summarizeState())
  end
  checkCursorFree(bot, "styleSelection")
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  menus.claimDevices(bot, {KEYS.swap})

  switchStyle(bot)
  if bot:getState().style ~= 1 then
    switchStyle(bot)
  end

  local speedBefore = bot:getState().speed
  menus.moveCursorTo(bot, "speedSelection", "right")
  menus.adjustSelection(bot, "right", 3)
  bot:takeShot("speed-after")
  bot:log("speed " .. tostring(speedBefore) .. " -> " .. tostring(bot:getState().speed))
  if bot:getState().speed ~= speedBefore + 3 then
    bot:fail("the speed slider did not raise the speed by 3: " .. bot:summarizeState())
  end
  checkCursorFree(bot, "speedSelection")

  bot:log(bot:summarizeState())
  bot:quit()
end
