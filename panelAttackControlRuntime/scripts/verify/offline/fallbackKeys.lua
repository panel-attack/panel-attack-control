--- Check a keyboard key stands in for select or back only while no input configuration binds it
--- The fresh profile binds return to Start and leaves the keypad's enter and escape unbound, so on the main menu return
--- must open nothing, the keypad's enter must open the highlighted entry and escape must go back out of it.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.toMainMenu(bot)
  if not bot:selectEntry("mm_options") then
    bot:fail("no options entry on the main menu, highlighted: " .. tostring(bot:selectedText()))
  end

  bot:tap(menus.PLAYER_KEYS[1].start, 40)
  if bot:scene() ~= "MainMenuScene" then
    bot:fail("return is bound to Start and still opened " .. tostring(bot:scene()))
  end
  bot:tap("kpenter", 10)
  bot:waitForScene("OptionsMenuScene", menus.SCENE_FRAMES)
  bot:shot("opened-with-keypad-enter")
  bot:tap("escape", 10)
  bot:tap("escape", 10)
  bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
  bot:log("return opened nothing, keypad enter opened the options and escape left them")
  bot:quit()
end
