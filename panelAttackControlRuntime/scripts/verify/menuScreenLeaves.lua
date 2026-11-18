--- Open leaves of the main menu's levels and come back, checking each opens its scene and back returns to the level
--- Single Player > Endless must open EndlessMenu, Settings > About the options on their about page, Settings >
--- Controls the input configuration. Leaving each must land on the level and row it was opened from. Needs a
--- checkout whose main menu is a menu screen of levels.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

---@param bot ScriptBot
---@param entry string
local function openRow(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:selectedText()))
  end
  bot:tap("return", 20)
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
  bot:shot(path[#path])
  bot:log(path[#path] .. " opened " .. sceneName .. ", highlighted: " .. tostring(bot:selectedText()))
  leave(bot)
  bot:waitForScene("MainMenu", menus.SCENE_FRAMES)
  bot:wait(30)
  if bot:selectedText() ~= path[#path] then
    bot:fail("coming back from " .. sceneName .. " landed on " .. tostring(bot:selectedText()))
  end
  bot:shot("back-from-" .. path[#path])
  for _ = 2, #path do
    bot:tap("escape", 20)
  end
end

return function(bot)
  menus.toMainMenu(bot)
  checkLeaf(bot, {"menu_single_player", "menu_endless"}, "EndlessMenu", function()
    menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap})
    menus.leaveSetup(bot, "EndlessMenu")
  end)
  checkLeaf(bot, {"menu_settings", "op_about"}, "OptionsMenu", function()
    local options = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
    if options.activeMenuName ~= "aboutMenu" then
      bot:fail("the options opened on " .. tostring(options.activeMenuName))
    end
    menus.chooseEntry(bot, "back", true)
  end)
  checkLeaf(bot, {"menu_settings", "menu_controls"}, "InputConfigMenu", function()
    menus.chooseEntry(bot, "back", true)
  end)
  bot:quit()
end
