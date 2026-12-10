--- Check that the game reaches the main menu, log its selection and take a screenshot
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  bot:log("main menu highlighted entry: " .. tostring(bot:getSelectedEntryLabel()))
  bot:takeShot("main-menu")
  bot:quit()
end
