--- Photograph a running Time Attack match with the frame rate and dropped frames shown
--- Turns the frame rate on for the run only, starts Time Attack and shoots the match once its clock runs.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  config.show_fps = true
  menus.openMainMenuEntry(bot, "mm_1_time", "TimeAttackMenuScene")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "TimeAttackMenuScene", "TimeAttackGameScene")
  menus.checkClockRuns(bot)
  bot:takeShot("match-fps")
  bot:quit()
end
