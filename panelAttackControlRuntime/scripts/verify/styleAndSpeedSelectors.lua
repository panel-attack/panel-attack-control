--- Open Endless's style selector and speed slider and check each changes its setting and lets the cursor go
--- Switches the style through the style selector, and again if that left it modern so the speed slider
--- shows, raises the speed with it, and after each checks the setting changed and the cursor moves off the element again.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local KEYS = menus.PLAYER_KEYS[1]

-- after confirming a selector the cursor must answer a direction again, not the selector
local function checkCursorFree(bot, element)
  bot:tap("left", 8)
  if bot:state().cursorElement == element then
    bot:fail("the cursor is still held by " .. element .. ": " .. bot:stateSummary())
  end
  bot:log("the cursor left " .. element .. " for " .. tostring(bot:state().cursorElement))
end

-- enters the style selector, wiggles, ends on the side toward the other style and confirms
local function switchStyle(bot)
  local styleBefore = bot:state().style
  -- the selector's right is modern (2), its left classic (1)
  local away = styleBefore == 1 and "right" or "left"
  local back = away == "right" and "left" or "right"
  menus.moveCursorTo(bot, "styleSelection", "left")
  bot:tap(KEYS.swap, 10)
  bot:tap(away, 8)
  bot:tap(back, 8)
  bot:tap(away, 8)
  bot:shot("style-selector-open-" .. styleBefore)
  bot:tap(KEYS.swap, 10)
  bot:log("style " .. tostring(styleBefore) .. " -> " .. tostring(bot:state().style))
  if bot:state().style == styleBefore then
    bot:fail("the style selector did not change the style: " .. bot:stateSummary())
  end
  checkCursorFree(bot, "styleSelection")
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenu")
  menus.claimDevices(bot, {KEYS.swap})

  switchStyle(bot)
  if bot:state().style ~= 1 then
    switchStyle(bot)
  end

  local speedBefore = bot:state().speed
  menus.moveCursorTo(bot, "speedSelection", "right")
  menus.adjustSelection(bot, "right", 3)
  bot:shot("speed-after")
  bot:log("speed " .. tostring(speedBefore) .. " -> " .. tostring(bot:state().speed))
  if bot:state().speed ~= speedBefore + 3 then
    bot:fail("the speed slider did not raise the speed by 3: " .. bot:stateSummary())
  end
  checkCursorFree(bot, "speedSelection")

  bot:log(bot:stateSummary())
  bot:quit()
end
