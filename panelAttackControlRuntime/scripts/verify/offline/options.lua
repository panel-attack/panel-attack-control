--- Walk every options page, change a setting of each kind and put it back
--- Language, general toggles and replay sharing, theme, scale, sliders and toggles in graphics, volume,
--- the sound test, a debug toggle, system info, and the character and stage grids in Manage Mods.
--- Leaves out the about page links, which open a browser. On a nested main menu, whose Settings change most settings in place,
--- it steps Language in the Settings list and opens the debug, about, user id and mod pages from their Settings rows.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

-- Opens an options page from the base page and checks it is the one showing
---@param bot ScriptBot
---@param entry string
---@param page string
local function openPage(bot, entry, page)
  menus.chooseEntry(bot, entry, true)
  if bot:state().optionsPage ~= page then
    bot:fail(entry .. " did not open " .. page .. ": " .. bot:stateSummary())
  end
end

-- Leaves a page through its back entry, back to the base page
---@param bot ScriptBot
local function backToBase(bot)
  menus.chooseEntry(bot, "back", true)
  if bot:state().optionsPage ~= "baseMenu" then
    bot:fail("back did not return to the base options page: " .. bot:stateSummary())
  end
end

local changeAndRestore = menus.changeAndRestore

-- A toggle that only z flips, pressed twice so it ends where it started
---@param bot ScriptBot
---@param entry string
local function flipTwice(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no " .. entry .. " entry, highlighted: " .. tostring(bot:selectedText()))
  end
  local before = bot:entryValue()
  bot:tap("z", 15)
  if bot:entryValue() == before then
    bot:fail(entry .. " did not flip from " .. tostring(before))
  end
  bot:tap("z", 15)
  if bot:entryValue() ~= before then
    bot:fail(entry .. " did not flip back to " .. tostring(before))
  end
  bot:log(entry .. " flipped and back")
end

---@param bot ScriptBot
local function soundTest(bot)
  menus.chooseEntry(bot, "mm_music_test", true)
  bot:waitForScene("SoundTest", 120)
  changeAndRestore(bot, "character")
  menus.chooseEntry(bot, "op_music_play", true)
  bot:shot("sound-test")
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("OptionsMenu", 60)
end

-- Opens each grid of mod management and leaves it, then leaves mod management for the scene it was opened from
---@param bot ScriptBot
---@param returnScene string
local function manageMods(bot, returnScene)
  for _, grid in ipairs({"mod_manage_characters", "mod_manage_stages"}) do
    menus.chooseEntry(bot, grid, true)
    if bot:state().modReceiveMode ~= "Grid" then
      bot:fail(grid .. " did not open its grid: " .. bot:stateSummary())
    end
    bot:tap("down", 10)
    bot:shot("mods-" .. grid)
    bot:tap("x", 15)
    if bot:state().modReceiveMode ~= "Menu" then
      bot:fail("x did not leave the " .. grid .. " grid: " .. bot:stateSummary())
    end
  end
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene(returnScene, 60)
end

-- Steps the Language row of the nested Settings list right and back, checking the language changed and the menu stayed
---@param bot ScriptBot
local function stepLanguageInPlace(bot)
  menus.toMenuScreenHome(bot)
  menus.openMenuScreenPath(bot, {"menu_settings"})
  if not bot:selectEntry("op_language", {exact = true}) then
    bot:fail("no op_language row, highlighted: " .. tostring(bot:selectedText()))
  end
  local before = config.language_code
  bot:tap(menus.PLAYER_KEYS[1].right, 15)
  if config.language_code == before or bot:scene() ~= "MainMenu" then
    bot:fail("right on Language did not change it in place: " .. bot:stateSummary())
  end
  bot:log("Language " .. tostring(before) .. " -> " .. tostring(config.language_code))
  bot:shot("settings-language")
  bot:tap(menus.PLAYER_KEYS[1].left, 15)
  if config.language_code ~= before then
    bot:fail("left on Language did not go back to " .. tostring(before) .. ", it is " .. tostring(config.language_code))
  end
end

-- Leaves an options page opened straight from a Settings row, which back takes back to the main menu
---@param bot ScriptBot
local function backToMainMenu(bot)
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenu", 60)
end

-- Walks what the nested main menu still opens of the options, each page from its own Settings row
---@param bot ScriptBot
local function walkNestedOptions(bot)
  stepLanguageInPlace(bot)

  menus.openOptionsPage(bot, "op_debug")
  flipTwice(bot, "Show Stack Debug Info")
  bot:shot("options-debug")
  backToMainMenu(bot)

  menus.openOptionsPage(bot, "op_about")
  menus.chooseEntry(bot, "op_system_info", true)
  if bot:state().optionsPage ~= "systemInfo" then
    bot:fail("op_system_info did not open system info: " .. bot:stateSummary())
  end
  bot:tap("down", 10)
  bot:shot("system-info")
  bot:tap("escape", 15)
  if bot:state().optionsPage ~= "aboutMenu" then
    bot:fail("escape did not leave system info: " .. bot:stateSummary())
  end
  backToMainMenu(bot)

  menus.openOptionsPage(bot, "Modify User ID")
  if bot:state().optionsPage ~= "modifyUserIdMenu" then
    bot:fail("User ID did not open the user id page: " .. bot:stateSummary())
  end
  bot:shot("options-user-id")
  backToMainMenu(bot)

  menus.openModManagement(bot)
  manageMods(bot, "MainMenu")
  bot:quit()
end

return function(bot)
  menus.toMainMenu(bot)
  if menus.onMenuScreen() then
    walkNestedOptions(bot)
    return
  end
  menus.openMainMenuEntry(bot, "mm_options", "OptionsMenu")

  changeAndRestore(bot, "op_language", "language_code")

  openPage(bot, "op_general", "generalMenu")
  changeAndRestore(bot, "op_fps", "show_fps")
  changeAndRestore(bot, "op_ingame_infos", "show_ingame_infos")
  changeAndRestore(bot, "op_replay_public", "save_replays_publicly")
  bot:shot("options-general")
  backToBase(bot)

  openPage(bot, "op_graphics", "graphicsMenu")
  changeAndRestore(bot, "op_portrait_darkness", "portrait_darkness")
  changeAndRestore(bot, "op_popfx", "popfx")
  changeAndRestore(bot, "op_renderTelegraph", "renderTelegraph")
  changeAndRestore(bot, "op_renderAttacks", "renderAttacks")
  changeAndRestore(bot, "op_shakeIntensity", "shakeIntensity")
  bot:shot("options-graphics")
  backToBase(bot)

  openPage(bot, "op_audio", "audioMenu")
  changeAndRestore(bot, "op_vol", "master_volume")
  changeAndRestore(bot, "op_menu_music", "enableMenuMusic")
  changeAndRestore(bot, "op_use_music_from", "use_music_from")
  soundTest(bot)
  if bot:state().optionsPage ~= "audioMenu" then
    bot:fail("the sound test did not return to the audio page: " .. bot:stateSummary())
  end
  backToBase(bot)

  openPage(bot, "op_debug", "debugMenu")
  flipTwice(bot, "Show Stack Debug Info")
  bot:shot("options-debug")
  backToBase(bot)

  openPage(bot, "op_about", "aboutMenu")
  menus.chooseEntry(bot, "op_system_info", true)
  if bot:state().optionsPage ~= "systemInfo" then
    bot:fail("op_system_info did not open system info: " .. bot:stateSummary())
  end
  bot:tap("down", 10)
  bot:shot("system-info")
  bot:tap("escape", 15)
  if bot:state().optionsPage ~= "aboutMenu" then
    bot:fail("escape did not leave system info: " .. bot:stateSummary())
  end
  backToBase(bot)

  menus.chooseEntry(bot, "mod_manage_title", true)
  bot:waitForScene("ModManagement", 120)
  manageMods(bot, "OptionsMenu")

  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenu", 60)
  bot:quit()
end
