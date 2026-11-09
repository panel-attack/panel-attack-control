--- One-off: switch the theme in the options menu and check whether character select's grid follows the new theme's characters.txt
--- Logs the grid before and after the switch, then photographs Vs Self character select under the new theme.
--- @required theme  name of the theme to switch to, as the theme stepper lists it
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local KEYS = menus.PLAYER_KEYS[1]

local function logGrid(bot, when)
  local list = themes[config.theme].path .. "/characters.txt"
  bot:log(string.format("%s: theme %s, characters.txt %s, visibleCharacters %s", when, config.theme,
    love.filesystem.getInfo(list) and "present" or "absent", table.concat(visibleCharacters, ", ")))
end

return function(bot)
  local target = bot:arg("theme")
  menus.toMainMenu(bot)
  logGrid(bot, "at boot")

  menus.openMainMenuEntry(bot, "mm_options", "OptionsMenu")
  menus.chooseEntry(bot, "op_graphics", true)
  if not bot:selectEntry("op_theme", {exact = true}) then
    bot:fail("no op_theme entry, highlighted: " .. tostring(bot:selectedText()))
  end
  for _, key in ipairs({KEYS.right, KEYS.left}) do
    for _ = 1, #themeIds do
      if config.theme == target then
        break
      end
      bot:tap(key, 15)
    end
  end
  if config.theme ~= target then
    bot:fail("the theme stepper never reached " .. target .. ", it shows " .. config.theme)
  end
  menus.chooseEntry(bot, "back", true)
  menus.chooseEntry(bot, "back", true)
  menus.toMainMenu(bot)
  logGrid(bot, "after switching")

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {KEYS.swap})
  bot:wait(30)
  bot:shot("character-select")
  bot:quit()
end
