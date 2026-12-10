--- Check a keyboard key stands in for select or back only while no input configuration binds it
--- The fresh profile binds return to Start and leaves the keypad's enter and escape unbound, so on the main menu return
--- must open nothing, the keypad's enter must open the highlighted entry and escape must go back out of it: Settings from
--- Home on a nested main menu, the options on the old flat one.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- On Home of the nested main menu: return leaves Home on Settings, the keypad's enter opens it and escape comes back
---@param bot ScriptBot
local function checkOnHome(bot)
  if not bot:selectEntry("menu_settings", {exact = true}) then
    bot:fail("no Settings row on Home, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tap(menus.PLAYER_KEYS[1].start, 40)
  if not menus.isOnHome() then
    bot:fail("return is bound to Start and still opened " .. tostring(menus.getShownMenuTitle()))
  end
  bot:tap("kpenter", 20)
  if menus.getShownMenuTitle() ~= "menu_settings" then
    bot:fail("the keypad's enter did not open Settings, the player is on " .. tostring(menus.getShownMenuTitle()))
  end
  bot:takeShot("opened-with-keypad-enter")
  bot:tap("escape", 20)
  if not menus.isOnHome() then
    bot:fail("escape did not leave Settings, the player is on " .. tostring(menus.getShownMenuTitle()))
  end
  bot:log("return opened nothing, keypad enter opened Settings and escape left it")
end

return function(bot)
  menus.waitForMainMenu(bot)
  if menus.isMainMenuNested() then
    checkOnHome(bot)
    bot:quit()
    return
  end
  if not bot:selectEntry("mm_options") then
    bot:fail("no options entry on the main menu, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end

  bot:tap(menus.PLAYER_KEYS[1].start, 40)
  if bot:getSceneName() ~= "MainMenuScene" then
    bot:fail("return is bound to Start and still opened " .. tostring(bot:getSceneName()))
  end
  bot:tap("kpenter", 10)
  bot:waitForScene("OptionsMenuScene", menus.SCENE_FRAMES)
  bot:takeShot("opened-with-keypad-enter")
  bot:tap("escape", 10)
  bot:tap("escape", 10)
  bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
  bot:log("return opened nothing, keypad enter opened the options and escape left them")
  bot:quit()
end
