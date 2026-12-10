--- Play Vs Self: abort one match from the pause menu, then play another to game over
--- Lowers the level, leaves the first match through pause and back, readies up again, raises the stack
--- until it tops out, checks the result and the saved replay, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})

  local levelBefore = bot:getState().level
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, "left", 1)
  if bot:getState().level == levelBefore then
    bot:fail("the level did not change from " .. tostring(levelBefore) .. ": " .. bot:summarizeState())
  end

  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  menus.abortMatch(bot, "CharacterSelectVsSelfScene")
  bot:log("aborted the first match from the pause menu")

  local replaysBefore, folderBefore = menus.countReplays(), GAME.lastReplayPath
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, loc("pl_gameover"), "CharacterSelectVsSelfScene")
  menus.checkReplaySaved(bot, replaysBefore, folderBefore)

  menus.leaveSetup(bot, "CharacterSelectVsSelfScene")
  bot:quit()
end
