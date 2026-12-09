--- Play a local two player Vs match on two keyboards to its result
--- Both players claim a keyboard, ready up and raise until the match ends; checks the result names a
--- winner or a draw, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.playLocalTwoPlayer(bot, "vs", "GameBaseScene")
  bot:quit()
end
