--- Play Vs Self: abort one match from the pause menu, then play another to game over
--- Lowers the level, leaves the first match through pause and back, readies up again, raises the stack
--- until it tops out, checks the result and the saved replay, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "MatchSetupScene")
  menus.claimDevices(bot, {"z"})

  local levelBefore = bot:getState().level
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, "left", 1)
  if bot:getState().level == levelBefore then
    bot:fail("the level did not change from " .. tostring(levelBefore) .. ": " .. bot:summarizeState())
  end

  menus.startMatch(bot, "MatchSetupScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  menus.abortMatch(bot, "MatchSetupScene")
  bot:log("aborted the first match from the pause menu")

  local replaysBefore, pathBefore = menus.countReplays(), GAME.lastReplayPath
  menus.startMatch(bot, "MatchSetupScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, loc("pl_gameover"), "MatchSetupScene")
  menus.checkReplaySaved(bot, replaysBefore, pathBefore)

  menus.leaveSetup(bot, "MatchSetupScene")
  bot:quit()
end
