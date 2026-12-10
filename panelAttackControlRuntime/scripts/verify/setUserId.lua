--- Open the user id screen for the main server from the options, leave it with escape, then with return
--- Shoots the screen with its prompt, field and warning. Return with the field left empty keeps the saved id.
--- On the nested main menu the screen opens from the main server's row of Settings > Profile, and leaving it returns to the
--- main menu; on the old one from the user id page of the options, which leaving it returns to.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Opens the user id screen for the main server, the first server Profile and the options' user id page list
---@param bot ScriptBot
---@param nested boolean whether the main menu is the nested menu screen
local function openUserIdScreen(bot, nested)
  if nested then
    menus.openOptionsPage(bot, "Modify User ID")
  else
    menus.chooseEntry(bot, "panelattack.com", true)
    bot:waitForScene("SetUserIdMenuScene", 120)
  end
  bot:wait(30)
end

-- Presses the key on the user id screen and checks it returns to the scene it was opened from
---@param bot ScriptBot
---@param key string
---@param returnScene string
local function leaveWith(bot, key, returnScene)
  bot:tap(key, 20)
  bot:waitForScene(returnScene, 120)
  bot:log(key .. " returned to " .. returnScene)
end

return function(bot)
  menus.waitForMainMenu(bot)
  local nested = menus.isMainMenuNested()
  local returnScene = nested and "MainMenuScene" or "OptionsMenuScene"
  if not nested then
    menus.openOptionsPage(bot, "Modify User ID")
  end
  openUserIdScreen(bot, nested)
  bot:takeShot("set-user-id")
  leaveWith(bot, "escape", returnScene)
  bot:wait(30)
  openUserIdScreen(bot, nested)
  leaveWith(bot, "return", returnScene)
  bot:quit()
end
