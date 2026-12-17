--- Check a message transition is skipped by select only after a fifth of it
--- Leaves a menu the main menu opens (the options, or the name entry on a nested main menu, whose options are panes of
--- it) through a 5 second message transition: select at a third of a second must not skip it, select after a second
--- and a half must. A render and behavior check: messages come from network errors.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local MessageTransition = require("client.src.scenes.Transitions.MessageTransition")

return function(bot)
  menus.waitForMainMenu(bot)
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
    bot:fail("select skipped the message before a fifth of it had shown")
  end
  bot:wait(75)
  bot:takeShot("message")
  bot:tapSelect(5)
  bot:wait(10)
  if GAME.navigationStack.transition then
    bot:fail("select did not skip the message")
  end
  bot:waitForScene("MainMenuScene", 60)
  bot:log("select skipped the message after a fifth of it")
  bot:quit()
end
