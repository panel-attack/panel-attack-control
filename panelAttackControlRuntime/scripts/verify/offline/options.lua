--- Walk every options page, change a setting of each kind and put it back
--- Language, general toggles and replay sharing, theme, scale, sliders and toggles in graphics, volume,
--- the sound test, a debug toggle, system info, and the character and stage grids in Manage Mods.
--- Leaves out the about page links, which open a browser. On a nested main menu, whose Settings change settings in place, it
--- walks each Settings page and opens system info, the user id and each mod management tab from their Settings rows.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Opens an options page from the base page and checks it is the one showing
---@param bot ScriptBot
---@param entry string
---@param page string
local function openPage(bot, entry, page)
  menus.chooseEntry(bot, entry, true)
  if bot:getState().optionsPage ~= page then
    bot:fail(entry .. " did not open " .. page .. ": " .. bot:summarizeState())
  end
end

-- Leaves a page through its back entry, back to the base page
---@param bot ScriptBot
local function goBackToBase(bot)
  menus.chooseEntry(bot, "back", true)
  if bot:getState().optionsPage ~= "baseMenu" then
    bot:fail("back did not return to the base options page: " .. bot:summarizeState())
  end
end

local changeAndRestore = menus.changeAndRestore

-- A toggle that only z flips, pressed twice so it ends where it started
---@param bot ScriptBot
---@param entry string
local function flipTwice(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no " .. entry .. " entry, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  local before = bot:getSelectedEntryValue()
  bot:tapSelect(15)
  if bot:getSelectedEntryValue() == before then
    bot:fail(entry .. " did not flip from " .. tostring(before))
  end
  bot:tapSelect(15)
  if bot:getSelectedEntryValue() ~= before then
    bot:fail(entry .. " did not flip back to " .. tostring(before))
  end
  bot:log(entry .. " flipped and back")
end

---@param bot ScriptBot
local function checkSoundTest(bot)
  menus.chooseEntry(bot, "mm_music_test", true)
  bot:waitForScene("SoundTestScene", 120)
  changeAndRestore(bot, "character")
  menus.chooseEntry(bot, "op_music_play", true)
  bot:takeShot("sound-test")
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("OptionsMenuScene", 60)
end

-- Opens each grid of Mod Management from its menu of tabs and leaves it, then leaves Mod Management for the scene it was opened
-- from, where it is a menu of tabs with a grid of rows each
---@param bot ScriptBot
---@param returnScene string
local function manageModGrids(bot, returnScene)
  for _, grid in ipairs({"mod_manage_characters", "mod_manage_stages"}) do
    menus.chooseEntry(bot, grid, true)
    if bot:getState().modReceiveMode ~= "Grid" then
      bot:fail(grid .. " did not open its grid: " .. bot:summarizeState())
    end
    bot:tap("down", 10)
    bot:takeShot("mods-" .. grid)
    bot:tapBack(15)
    if bot:getState().modReceiveMode ~= "Menu" then
      bot:fail("x did not leave the " .. grid .. " grid: " .. bot:summarizeState())
    end
  end
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene(returnScene, 60)
end

-- Shows the first two tabs of mod management, moving to each from the tabs above the first row, then leaves mod management
-- for the scene it was opened from
---@param bot ScriptBot
---@param returnScene string
local function manageMods(bot, returnScene)
  local modManagement = gameState.getTopGameScene()
  if not modManagement.rowsMenu then
    manageModGrids(bot, returnScene)
    return
  end
  for i, tab in ipairs({"mod_manage_characters", "mod_manage_stages"}) do
    for _ = 1, 3 do
      if modManagement.isTabsFocused then
        break
      end
      bot:tap("up", 10)
    end
    if i > 1 then
      bot:tap("right", 10)
    end
    bot:tap("down", 10)
    if modManagement.tab.title ~= tab or modManagement.isTabsFocused then
      bot:fail("the keys did not open " .. tab .. " with its rows selected: " .. bot:summarizeState())
    end
    bot:tap("down", 10)
    bot:takeShot("mods-" .. tab)
  end
  bot:tapBack(20)
  bot:waitForScene(returnScene, 60)
end

-- Leaves a scene a Settings row opened with back, for the main menu
---@param bot ScriptBot
local function goBackToMainMenu(bot)
  bot:tapBack(20)
  bot:waitForScene("MainMenuScene", 60)
end

-- Opens a row of a Settings page that opens a scene and waits for it
---@param bot ScriptBot
---@param settingsPage string the Settings row opening the page, such as op_help
---@param row string
---@param scene string
local function openFromSettingsPage(bot, settingsPage, row, scene)
  menus.goBackToHome(bot)
  menus.openRows(bot, {"menu_settings", settingsPage, row})
  bot:waitForScene(scene, 120)
end

-- Walks the nested main menu's Settings: each page's settings changed in place and put back, the sound test, a debug toggle,
-- system info, the user id and each tab of mod management from its own Settings row
---@param bot ScriptBot
local function walkNestedOptions(bot)
  menus.switchLanguageAndBack(bot, "settings-language")

  menus.openSettingsPage(bot, "op_general")
  changeAndRestore(bot, "op_fps", "show_fps")
  changeAndRestore(bot, "menu_ingame_info", "show_ingame_infos")
  changeAndRestore(bot, "op_replay_public", "save_replays_publicly")
  bot:takeShot("options-general")

  menus.openSettingsPage(bot, "op_graphics")
  changeAndRestore(bot, "op_portrait_darkness", "portrait_darkness")
  changeAndRestore(bot, "op_popfx", "popfx")
  changeAndRestore(bot, "op_renderTelegraph", "renderTelegraph")
  changeAndRestore(bot, "op_renderAttacks", "renderAttacks")
  changeAndRestore(bot, "op_shakeIntensity", "shakeIntensity")
  bot:takeShot("options-graphics")

  menus.openSettingsPage(bot, "op_audio")
  changeAndRestore(bot, "op_vol", "master_volume")
  changeAndRestore(bot, "op_menu_music", "enableMenuMusic")
  changeAndRestore(bot, "op_use_music_from", "use_music_from")
  menus.chooseEntry(bot, "mm_music_test", true)
  bot:waitForScene("SoundTestScene", 120)
  changeAndRestore(bot, "character")
  menus.chooseEntry(bot, "op_music_play", true)
  bot:takeShot("sound-test")
  goBackToMainMenu(bot)
  if menus.getShownMenuTitle() ~= "op_audio" then
    bot:fail("the sound test did not return to Audio, the player is in " .. tostring(menus.getShownMenuTitle()))
  end

  menus.openSettingsPage(bot, "menu_developer")
  flipTwice(bot, "Show Stack Debug Info")
  bot:takeShot("options-debug")

  openFromSettingsPage(bot, menus.getHelpRow(), "menu_system_info", "SystemInfoScene")
  bot:tap("down", 10)
  bot:takeShot("system-info")
  goBackToMainMenu(bot)

  menus.openOptionsPage(bot, "Modify User ID")
  bot:takeShot("options-user-id")
  -- the ID field takes typed keys from the moment the screen opens, so back would be typed into it; Escape is the field's
  -- cancel, which leaves for the Settings page it was opened from
  bot:tap("escape", 20)
  bot:waitForSceneToEnd("SetUserIdMenuScene", 60)
  menus.goBackToHome(bot)

  for _, tab in ipairs({"mod_manage_characters", "mod_manage_stages"}) do
    menus.goBackToHome(bot)
    menus.openRows(bot, {"menu_settings"})
    menus.openModManagementFromSettings(bot, tab)
    bot:tap("down", 10)
    bot:takeShot("mods-" .. tab)
    goBackToMainMenu(bot)
  end
  bot:quit()
end

return function(bot)
  menus.waitForMainMenu(bot)
  if menus.isMainMenuNested() then
    walkNestedOptions(bot)
    return
  end
  menus.openMainMenuEntry(bot, "mm_options", "OptionsMenuScene")

  changeAndRestore(bot, "op_language", "language_code")

  openPage(bot, "op_general", "generalMenu")
  changeAndRestore(bot, "op_fps", "show_fps")
  changeAndRestore(bot, "op_ingame_infos", "show_ingame_infos")
  changeAndRestore(bot, "op_replay_public", "save_replays_publicly")
  bot:takeShot("options-general")
  goBackToBase(bot)

  openPage(bot, "op_graphics", "graphicsMenu")
  changeAndRestore(bot, "op_portrait_darkness", "portrait_darkness")
  changeAndRestore(bot, "op_popfx", "popfx")
  changeAndRestore(bot, "op_renderTelegraph", "renderTelegraph")
  changeAndRestore(bot, "op_renderAttacks", "renderAttacks")
  changeAndRestore(bot, "op_shakeIntensity", "shakeIntensity")
  bot:takeShot("options-graphics")
  goBackToBase(bot)

  openPage(bot, "op_audio", "audioMenu")
  changeAndRestore(bot, "op_vol", "master_volume")
  changeAndRestore(bot, "op_menu_music", "enableMenuMusic")
  changeAndRestore(bot, "op_use_music_from", "use_music_from")
  checkSoundTest(bot)
  if bot:getState().optionsPage ~= "audioMenu" then
    bot:fail("the sound test did not return to the audio page: " .. bot:summarizeState())
  end
  goBackToBase(bot)

  openPage(bot, "op_debug", "debugMenu")
  flipTwice(bot, "Show Stack Debug Info")
  bot:takeShot("options-debug")
  goBackToBase(bot)

  openPage(bot, "op_about", "aboutMenu")
  menus.chooseEntry(bot, "op_system_info", true)
  if bot:getState().optionsPage ~= "systemInfo" then
    bot:fail("op_system_info did not open system info: " .. bot:summarizeState())
  end
  bot:tap("down", 10)
  bot:takeShot("system-info")
  bot:tapBack(15)
  if bot:getState().optionsPage ~= "aboutMenu" then
    bot:fail("escape did not leave system info: " .. bot:summarizeState())
  end
  goBackToBase(bot)

  menus.chooseEntry(bot, "mod_manage_title", true)
  bot:waitForScene("ModManagementScene", 120)
  manageMods(bot, "OptionsMenuScene")

  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenuScene", 60)
  bot:quit()
end
