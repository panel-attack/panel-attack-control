--- Play Endless from its menu to game over
--- Raises the level, pauses and resumes, raises the stack until it tops out, checks the result and the
--- saved replay, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  menus.claimDevices(bot, {"z"})

  local levelBefore = bot:state().level
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, "right", 2)
  if bot:state().level == levelBefore then
    bot:fail("the level did not change from " .. tostring(levelBefore) .. ": " .. bot:stateSummary())
  end
  bot:shot("endless-menu")

  local replaysBefore, folderBefore = menus.replayCount(), GAME.lastReplayPath
  menus.startMatch(bot, "EndlessMenuScene", "EndlessGameScene")
  menus.checkClockRuns(bot)
  menus.pauseAndResume(bot)
  menus.topOut(bot, {"c"})
  local result = menus.dismissResult(bot, loc("pl_gameover"), "EndlessMenuScene")
  bot:log("game over with score " .. tostring(result.score))
  menus.checkReplaySaved(bot, replaysBefore, folderBefore)

  menus.leaveSetup(bot, "EndlessMenuScene")
  bot:quit()
end
