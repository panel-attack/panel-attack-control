--- One-off: photograph Mod Management's Options entry, its top level, its Characters tab and the tab's back button
--- Writes options, topLevel, charactersTab, backFocused, backToRows and backToTopLevel into the results folder's shots.
--- Reaches the back button by pressing down past the last row, steps back up, then down again and confirms it.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local KEYS = menus.PLAYER_KEYS[1]

local function scene()
  return GAME.navigationStack:getActiveScene()
end

-- Presses down until the back button has the focus
local function moveDownToBackButton(bot)
  for _ = 1, 60 do
    if scene().receiveMode == "Back" then
      return
    end
    bot:tap(KEYS.down, 10)
  end
  bot:fail("down never reached the back button")
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_options", "OptionsMenu")
  bot:selectEntry("mod_manage_title")
  bot:wait(20)
  bot:shot("options")
  menus.chooseEntry(bot, "mod_manage_title", true)
  bot:waitForScene("ModManagement", 120)
  bot:wait(30)
  bot:shot("topLevel")
  menus.chooseEntry(bot, "mod_manage_characters", true)
  bot:wait(30)
  bot:shot("charactersTab")

  moveDownToBackButton(bot)
  bot:wait(20)
  bot:shot("backFocused")
  bot:tap(KEYS.up, 15)
  if scene().receiveMode ~= "Grid" then
    bot:fail("up from the back button did not return to the rows")
  end
  bot:wait(20)
  bot:shot("backToRows")

  moveDownToBackButton(bot)
  bot:tap(KEYS.swap, 15)
  bot:wait(20)
  if scene().tab ~= nil or not scene().menu.isVisible then
    bot:fail("confirming the back button did not return to the menu")
  end
  bot:shot("backToTopLevel")
  bot:log("back button reached by keyboard, left with up, and confirmed back to the menu")
  bot:quit()
end
