--- Play Time Attack from its menu to game over
--- Checks the timer counts down, pauses and resumes, raises the stack until it tops out, checks the result
--- and the saved replay, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_time", "TimeAttackMenuScene")
  menus.claimDevices(bot, {"z"})
  bot:shot("time-attack-menu")

  local replaysBefore, folderBefore = menus.replayCount(), GAME.lastReplayPath
  menus.startMatch(bot, "TimeAttackMenuScene", "TimeAttackGameScene")
  menus.checkClockRuns(bot)
  bot:wait(240)
  local timeLeft = bot:state().timeLeft
  bot:wait(60)
  if not timeLeft or not bot:state().timeLeft or bot:state().timeLeft >= timeLeft then
    bot:fail("the time attack timer is not counting down: " .. bot:stateSummary())
  end
  menus.pauseAndResume(bot)
  menus.topOut(bot, {"c"})
  local result = menus.dismissResult(bot, loc("pl_gameover"), "TimeAttackMenuScene")
  bot:log("game over with score " .. tostring(result.score) .. " and " .. tostring(result.timeLeft) .. " frames left")
  menus.checkReplaySaved(bot, replaysBefore, folderBefore)

  menus.leaveSetup(bot, "TimeAttackMenuScene")
  bot:quit()
end
