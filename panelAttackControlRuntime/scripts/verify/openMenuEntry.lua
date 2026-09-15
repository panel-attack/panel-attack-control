--- Open a main-menu entry, check the scene it opens and take a screenshot
--- @required entry  The entry's localization key, such as mm_options, which is what the menu reports as its text
--- @arg scene  The scene the entry must open, such as OptionsMenu; any scene other than the main menu passes without it
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

return function(bot)
  local entry = bot:arg("entry")
  local scene = bot:arg("scene")

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, entry, scene)
  bot:wait(30)
  bot:log("opened " .. tostring(bot:scene()) .. " from '" .. entry .. "', highlighted: " .. tostring(bot:selectedText()))
  bot:shot(bot:scene())
  bot:quit()
end
