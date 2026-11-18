--- Toggle fullscreen from the main menu on and back off
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

-- Activates the fullscreen entry and fails unless the window ends up in the wanted mode
---@param bot ScriptBot
---@param wanted boolean
local function toggleTo(bot, wanted)
  -- the nested main menu keeps fullscreen among its settings
  menus.chooseEntry(bot, menus.onMenuScreen() and "menu_fullscreen" or "mm_fullscreen", true)
  local reached = bot:waitForState(function(state)
    return state.fullscreen == wanted
  end, 120)
  if not reached then
    bot:fail("fullscreen should be " .. tostring(wanted) .. ": " .. bot:stateSummary())
  end
  bot:wait(30)
end

return function(bot)
  menus.toMainMenu(bot)
  if bot:state().fullscreen then
    bot:fail("the game starts in fullscreen, which the tool's window size should prevent")
  end
  if menus.onMenuScreen() then
    menus.openMenuScreenPath(bot, {"menu_settings"})
  end
  toggleTo(bot, true)
  bot:shot("fullscreen")
  toggleTo(bot, false)
  bot:quit()
end
