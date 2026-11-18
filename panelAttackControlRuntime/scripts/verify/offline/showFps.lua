--- Photograph a running Time Attack match with the frame rate and dropped frames shown
--- Turns the frame rate on for the run only, starts Time Attack and shoots the match once its clock runs.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

return function(bot)
  menus.toMainMenu(bot)
  config.show_fps = true
  menus.openMainMenuEntry(bot, "mm_1_time", "TimeAttackMenu")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "TimeAttackMenu", "TimeAttackGame")
  menus.checkClockRuns(bot)
  bot:shot("match-fps")
  bot:quit()
end
