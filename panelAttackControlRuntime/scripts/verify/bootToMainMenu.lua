--- Check that the game reaches the main menu, log its selection and take a screenshot
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

return function(bot)
  menus.toMainMenu(bot)
  bot:log("main menu highlighted entry: " .. tostring(bot:selectedText()))
  bot:shot("main-menu")
  bot:quit()
end
