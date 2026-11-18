--- Open the user id screen for the main server from the options, leave it with escape, then with return
--- Shoots the screen with its prompt, field and warning. Return with the field left empty keeps the saved id.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

-- Opens the user id screen for the main server from the user id page of the options
---@param bot ScriptBot
local function openUserIdScreen(bot)
  menus.chooseEntry(bot, "panelattack.com", true)
  bot:waitForScene("SetUserIdMenu", 120)
  bot:wait(30)
end

-- Presses the key on the user id screen and checks it returns to the options
---@param bot ScriptBot
---@param key string
local function leaveWith(bot, key)
  bot:tap(key, 20)
  bot:waitForScene("OptionsMenu", 120)
  bot:log(key .. " returned to the options")
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openOptionsPage(bot, "Modify User ID")
  openUserIdScreen(bot)
  bot:shot("set-user-id")
  leaveWith(bot, "escape")
  bot:wait(30)
  openUserIdScreen(bot)
  leaveWith(bot, "return")
  bot:quit()
end
