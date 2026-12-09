--- Play a local two player Time Attack match on two keyboards to its result
--- Both players claim a keyboard, ready up and raise until the match ends; checks the result names a
--- winner or a draw, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.playLocalTwoPlayer(bot, "rp_browser_info_time_trial", "TimeAttackGameScene")
  bot:quit()
end
