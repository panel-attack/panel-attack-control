--- Photograph the options' About Themes text at the top, a few lines down and a page down, for comparing two checkouts
--- @arg settle  frames to wait before each photograph, 30 if left out
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

return function(bot)
  local settle = tonumber(bot:arg("settle", "30"))
  menus.openOptionsPage(bot, "op_about")
  menus.chooseEntry(bot, "op_about_themes")
  bot:wait(settle)
  bot:shot("1-Top")
  for _ = 1, 3 do
    bot:tap("down", 10)
  end
  bot:wait(settle)
  bot:shot("2-ThreeLinesDown")
  bot:tap("right", 10)
  bot:wait(settle)
  bot:shot("3-APageFurther")
  bot:quit()
end
