--- Play Vs Self: abort one match from the pause menu, then play another to game over
--- Lowers the level, leaves the first match through pause and back, readies up again, raises the stack
--- until it tops out, checks the result and the saved replay, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {"z"})

  local levelBefore = bot:state().level
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, "left", 1)
  if bot:state().level == levelBefore then
    bot:fail("the level did not change from " .. tostring(levelBefore) .. ": " .. bot:stateSummary())
  end

  menus.startMatch(bot, "CharacterSelectVsSelf", "VsSelfGame")
  menus.checkClockRuns(bot)
  menus.abortMatch(bot, "CharacterSelectVsSelf")
  bot:log("aborted the first match from the pause menu")

  local replaysBefore, folderBefore = menus.replayCount(), GAME.lastReplayPath
  menus.startMatch(bot, "CharacterSelectVsSelf", "VsSelfGame")
  menus.checkClockRuns(bot)
  menus.topOut(bot, {"c"})
  menus.dismissResult(bot, loc("pl_gameover"), "CharacterSelectVsSelf")
  menus.checkReplaySaved(bot, replaysBefore, folderBefore)

  menus.leaveSetup(bot, "CharacterSelectVsSelf")
  bot:quit()
end
