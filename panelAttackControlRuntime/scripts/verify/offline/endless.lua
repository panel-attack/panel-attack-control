--- Play Endless from its menu to game over
--- Switches to the modern style if classic is saved, raises the level, pauses and resumes, raises the stack
--- until it tops out, checks the result and the saved replay, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  menus.claimDevices(bot, {"z"})

  menus.chooseModernStyle(bot)
  local levelBefore = bot:getState().level
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, "right", 2)
  if bot:getState().level == levelBefore then
    bot:fail("the level did not change from " .. tostring(levelBefore) .. ": " .. bot:summarizeState())
  end
  bot:takeShot("endless-menu")

  local replaysBefore, pathBefore = menus.countReplays(), GAME.lastReplayPath
  menus.startMatch(bot, "EndlessMenuScene", "EndlessGameScene")
  menus.checkClockRuns(bot)
  menus.pauseAndResume(bot)
  menus.raiseToTopOut(bot, {"c"})
  local result = menus.dismissResult(bot, loc("pl_gameover"), "EndlessMenuScene")
  bot:log("game over with score " .. tostring(result.score))
  menus.checkReplaySaved(bot, replaysBefore, pathBefore)

  menus.leaveSetup(bot, "EndlessMenuScene")
  bot:quit()
end
