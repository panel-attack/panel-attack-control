--- Toggle fullscreen from the main menu on and back off
--- The nested main menu switches it with Alt+Enter only; the old flat main menu also has a fullscreen entry, which it uses.
--- A game with no window keeps the mode it was last asked for, so this runs windowless too.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Switches fullscreen with Alt+Enter, as a player does on the nested main menu
---@param bot ScriptBot
local function pressAltEnter(bot)
  bot:sendKeyDown("lalt")
  bot:wait(2)
  bot:press("return", 2)
  bot:sendKeyUp("lalt")
end

-- Switches fullscreen and fails unless the window ends up in the wanted mode
---@param bot ScriptBot
---@param wanted boolean
local function toggleTo(bot, wanted)
  if menus.isMainMenuNested() then
    pressAltEnter(bot)
  else
    menus.chooseEntry(bot, "mm_fullscreen", true)
  end
  local reached = bot:waitForState(function(state)
    return state.fullscreen == wanted
  end, 120)
  if not reached then
    bot:fail("fullscreen should be " .. tostring(wanted) .. ": " .. bot:summarizeState())
  end
  bot:wait(30)
end

return function(bot)
  menus.waitForMainMenu(bot)
  if bot:getState().fullscreen then
    bot:fail("the game starts in fullscreen, which the tool's window size should prevent")
  end
  toggleTo(bot, true)
  bot:takeShot("fullscreen")
  toggleTo(bot, false)
  bot:quit()
end
