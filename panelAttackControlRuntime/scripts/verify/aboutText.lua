--- Photograph the guide to custom themes at the top, a few lines down and a page down, for comparing two checkouts
--- @arg settle  frames to wait before each photograph, 30 if left out
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  local settle = tonumber(bot:getArg("settle", "30"))
  menus.openOptionsPage(bot, "op_about")
  menus.chooseEntry(bot, Localization.data[config.language_code].menu_guide_themes and "menu_guide_themes" or "op_about_themes")
  bot:wait(settle)
  bot:takeShot("1-Top")
  for _ = 1, 3 do
    bot:tap("down", 10)
  end
  bot:wait(settle)
  bot:takeShot("2-ThreeLinesDown")
  bot:tap("right", 10)
  bot:wait(settle)
  bot:takeShot("3-APageFurther")
  bot:quit()
end
