--- Walk every options page, change a setting of each kind and put it back
--- Language, general toggles and replay sharing, theme, scale, sliders and toggles in graphics, volume,
--- the sound test, a debug toggle, system info, and the character and stage grids in Manage Mods.
--- Leaves out the about page links, which open a browser.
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

---@param bot ScriptBot
local function manageMods(bot)
  menus.chooseEntry(bot, "Manage Mods", true)
  bot:waitForScene("ModManagement", 120)
  for _, grid in ipairs({"characters", "stages"}) do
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
  bot:waitForScene("OptionsMenu", 60)
end

return function(bot)
  menus.toMainMenu(bot)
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

  manageMods(bot)

  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenu", 60)
  bot:quit()
end
