--- Open leaves of the main menu's menus and come back, checking each opens its scene and back returns to the menu
--- Single Player > Endless must open EndlessMenuScene, Settings > About > System Info the system information, Settings >
--- Profile > Name the name entry. Leaving each must land on the menu and row it was opened from. Needs a checkout whose
--- main menu is nested menus.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

---@param bot ScriptBot
---@param entry string
local function openRow(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tapSelect(20)
end

---@param bot ScriptBot
---@param path string[] rows to open from Home, the last one a leaf
---@param sceneName string the scene the leaf opens
---@param leave fun(bot: ScriptBot) leaves that scene back to the main menu
local function checkLeaf(bot, path, sceneName, leave)
  for _, entry in ipairs(path) do
    openRow(bot, entry)
  end
  bot:waitForScene(sceneName, menus.SCENE_FRAMES)
  bot:wait(30)
  bot:takeShot(path[#path])
  bot:log(path[#path] .. " opened " .. sceneName .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  leave(bot)
  bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
  bot:wait(30)
  if bot:getSelectedEntryLabel() ~= path[#path] then
    bot:fail("coming back from " .. sceneName .. " landed on " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:takeShot("back-from-" .. path[#path])
  for _ = 2, #path do
    bot:tapBack(20)
  end
end

return function(bot)
  menus.waitForMainMenu(bot)
  checkLeaf(bot, {"menu_single_player", "menu_endless"}, "EndlessMenuScene", function()
    menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap})
    menus.leaveSetup(bot, "EndlessMenuScene")
  end)
  checkLeaf(bot, {"menu_settings", menus.getHelpRow(), "menu_system_info"}, "SystemInfoScene", function()
    bot:tapBack(20)
  end)
  checkLeaf(bot, {"menu_settings", "menu_profile", "menu_name"}, "SetNameMenuScene", function()
    -- the name field takes typed keys, back among them, so Escape, its cancel, leaves it
    bot:tap("escape", 20)
  end)
  bot:quit()
end
