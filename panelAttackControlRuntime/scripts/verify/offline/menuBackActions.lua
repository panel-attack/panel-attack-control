--- Check the design helper leaves with Escape and a message transition is skipped by Return only after a fifth of it
--- Opens the design helper over the main menu, shoots it and presses Escape, then leaves a menu the main menu opens (the
--- options, or the name entry on a nested main menu, whose options are panes of it) through a 5 second
--- message transition: Return at a third of a second must not skip it, Return after a second and a half must. A render
--- and behavior check: the design helper is only on the main menu with a debug setting, and messages come from network errors.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local DesignHelperScene = require("client.src.scenes.DesignHelperScene")
local MessageTransition = require("client.src.scenes.Transitions.MessageTransition")

return function(bot)
  menus.waitForMainMenu(bot)
  GAME.navigationStack:push(DesignHelperScene())
  bot:waitForScene("DesignHelperScene", 120)
  bot:wait(30)
  bot:takeShot("design-helper")
  bot:tap("escape", 10)
  bot:wait(30)
  local stillOpen = getmetatable(GAME.navigationStack:getActiveScene()) == DesignHelperScene
  if stillOpen then
    bot:log("escape did not leave the design helper")
    GAME.navigationStack:pop()
  end
  bot:waitForScene("MainMenuScene", 60)

  if menus.isMainMenuNested() then
    menus.openMainMenuEntry(bot, "mm_set_name", "SetNameMenuScene")
  else
    menus.openMainMenuEntry(bot, "mm_options", "OptionsMenuScene")
  end
  GAME.navigationStack:pop(MessageTransition(love.timer.getTime(), 5, "a message to skip", false))
  bot:wait(10)
  bot:tapSelect(5)
  bot:wait(5)
  if not GAME.navigationStack.transition then
    bot:fail("Return skipped the message before a fifth of it had shown")
  end
  bot:wait(75)
  bot:takeShot("message")
  bot:tapSelect(5)
  bot:wait(10)
  if GAME.navigationStack.transition then
    bot:fail("Return did not skip the message")
  end
  bot:waitForScene("MainMenuScene", 60)
  bot:log("return skipped the message after a fifth of it")
  if stillOpen then
    bot:fail("escape did not leave the design helper")
  end
  bot:log("escape left the design helper")
  bot:quit()
end
