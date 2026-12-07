--- Photograph every translation the game shows, in one language, for the translation editor
--- Walks every menu and tab of the main menu and of the screens its rows open, opening each picker's list, then the first-run
--- screens and an Endless game, its pause menu and its result. A screen is photographed whenever it shows a translation not yet
--- photographed on that scene. The shots and index.json, which lists each shot's translations and where they are, go in the
--- profile's translations/<language> folder, replacing an earlier capture, where `panelAttackControl translationBuild` packs them.
--- Needs a window: run with --window=1280x720. Puts the language back before quitting.
--- @arg language  the language code to photograph in, EN if left out
--- @arg server  the server Online logs in to, localhost if left out: start the checkout's server first
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local DebugShot = require("tools.panelAttackControlRuntime.DebugShot")
local TranslationUses = require("tools.panelAttackControlRuntime.TranslationUses")
local InputSource = require("client.src.input.InputSource")
local ModManagement = require("client.src.scenes.ModManagement")
local LanguageSelectSetup = require("client.src.scenes.LanguageSelectSetup")
local DiscordCommunitySetup = require("client.src.scenes.DiscordCommunitySetup")
local RendererFallbackSetup = require("client.src.scenes.RendererFallbackSetup")
local Lobby = require("client.src.scenes.Lobby")
local NetClient = require("client.src.network.NetClient")

-- the rows that open a scene without changing a setting, connecting or leaving the game, by their title's key
local SCENE_ROWS = {
  menu_challenge = true, menu_missions = true, menu_endless = true, menu_time_attack = true, menu_vs_yourself = true,
  menu_training = true, menu_versus = true, menu_replays = true, menu_controls = true, mm_music_test = true, menu_name = true,
  menu_edit_online_id = true, menu_system_info = true,
}
-- how deep the walk goes into menus inside menus, past any the game has
local DEEPEST_LEVEL = 8
-- frames for a selection, a menu or a scene to settle before its shot
local ROW_FRAMES, LEVEL_FRAMES, SCENE_FRAMES = 4, 12, 45

---@class TranslationCapture
---@field bot ScriptBot
---@field directory string
---@field shotCount integer
---@field photographed table<string, table<string, boolean>> the keys photographed on each scene, by the scene's name
---@field mainMenu Scene?

-- Returns the scene on top of the navigation stack
---@return Scene
local function topScene()
  local scenes = GAME.navigationStack.scenes
  return scenes[#scenes]
end

-- Photographs the screen when it shows a key not yet photographed on its scene
---@param capture TranslationCapture
local function shootIfNew(capture)
  local sceneName = topScene().name or "?"
  local photographed = capture.photographed[sceneName] or {}
  capture.photographed[sceneName] = photographed
  local isNew = false
  for _, use in ipairs(TranslationUses.visibleUses()) do
    if not photographed[use.key] then
      isNew = true
      photographed[use.key] = true
    end
  end
  if isNew then
    capture.shotCount = capture.shotCount + 1
    capture.bot:shot(string.format("%s/%04d-%s", capture.directory, capture.shotCount, sceneName))
  end
end

-- Returns whether opening the row only opens a scene or a folder of the replay browser, which the walk may do
---@param scene Scene
---@param row MenuLevelRow
---@return boolean
local function opensSafely(scene, row)
  if not row.open then
    return false
  elseif SCENE_ROWS[row.title] then
    return true
  elseif scene.name == "ReplayBrowser" then
    return row.icon == "replays" and row.replay == nil and row.path == nil
  end
  for _, tab in ipairs(ModManagement.TABS) do
    if row.title == tab.title then
      return true
    end
  end
  return false
end

local walkScene

-- Leaves scenes with player 1's back key, or escape where that does nothing, until the scene is on top again
---@param capture TranslationCapture
---@param scene Scene
local function backTo(capture, scene)
  for attempt = 1, 10 do
    if topScene() == scene then
      return
    end
    capture.bot:tap(attempt % 2 == 1 and menus.PLAYER_KEYS[1].back or "escape", 30)
  end
  capture.bot:fail("could not get back to " .. tostring(scene.name) .. " from " .. tostring(topScene().name))
end

-- Opens the list of each picker among the menu's rows and photographs it
---@param capture TranslationCapture
local function shootPickerLists(capture, menuScreen)
  for index, item in ipairs(menuScreen.menu.menuItems) do
    local picker = item.picker
    if picker and picker.open and #picker.choiceTexts > 1 then
      menuScreen.menu:setSelectedIndex(index)
      picker:open(InputSource.anyPlayer)
      capture.bot:wait(ROW_FRAMES)
      shootIfNew(capture)
      picker:close()
      capture.bot:wait(ROW_FRAMES)
    end
  end
end

local walkLevel

-- Selects and photographs each of the menu's rows, then goes into each one that opens a menu or a scene the walk may open
---@param capture TranslationCapture
---@param scene Scene
---@param depth integer
local function walkRows(capture, scene, depth)
  local menuScreen = scene.menuScreen
  for index = 1, #menuScreen.shownRows do
    menuScreen.menu:setSelectedIndex(index)
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end
  shootPickerLists(capture, menuScreen)
  if depth >= DEEPEST_LEVEL then
    return
  end
  local index = 1
  while index <= #menuScreen.shownRows do
    local row = menuScreen.shownRows[index]
    local levelCount = #menuScreen.levels
    if row.level or opensSafely(scene, row) then
      menuScreen.menu:setSelectedIndex(index)
      menuScreen:openRow(row)
      capture.bot:wait(LEVEL_FRAMES)
      if topScene() ~= scene then
        walkScene(capture, topScene(), depth + 1)
        backTo(capture, scene)
      elseif #menuScreen.levels > levelCount then
        walkLevel(capture, scene, depth + 1)
        menuScreen:back()
        capture.bot:wait(LEVEL_FRAMES)
      end
    end
    index = index + 1
  end
end

-- Walks the menu the scene's menu screen shows: each of its tabs' rows, or its rows
---@param capture TranslationCapture
---@param scene Scene
---@param depth integer
function walkLevel(capture, scene, depth)
  local menuScreen = scene.menuScreen
  local level = menuScreen:getCurrentLevel()
  if level.tabs then
    for index = 1, #level.tabs do
      menuScreen:pickTab(index)
      capture.bot:wait(LEVEL_FRAMES)
      walkRows(capture, scene, depth)
    end
  else
    walkRows(capture, scene, depth)
  end
end

-- Photographs the scene, walking its menu screen's menus where it has one, claiming a device first where it asks for one
---@param capture TranslationCapture
---@param scene Scene
---@param depth integer
function walkScene(capture, scene, depth)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  if capture.bot:state().overlayActive then
    local keys = {menus.PLAYER_KEYS[1].swap}
    if scene.name == "CharacterSelect2p" then
      keys[2] = menus.PLAYER_KEYS[2].swap
    end
    menus.claimDevices(capture.bot, keys)
    capture.bot:wait(SCENE_FRAMES)
    shootIfNew(capture)
  end
  if scene.menuScreen then
    walkLevel(capture, scene, depth)
  end
end

-- Shows the first-run scene over the main menu, walks its rows without opening them and takes it away
---@param capture TranslationCapture
---@param scene Scene
local function walkFirstRunScene(capture, scene)
  GAME.navigationStack:push(scene)
  capture.bot:waitForScene(scene.name, menus.SCENE_FRAMES)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  local menuScreen = scene.menuScreen
  for index = 1, #menuScreen.shownRows do
    menuScreen.menu:setSelectedIndex(index)
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end
  GAME.navigationStack:pop()
  capture.bot:waitForScene("MainMenu", menus.SCENE_FRAMES)
end

-- Logs in to the server, walks Online's tabs and rows without opening them, and leaves
---@param capture TranslationCapture
---@param server string
local function walkOnline(capture, server)
  local bot = capture.bot
  local name = config.name
  -- the server refuses a login without a name
  config.name = "Translator"
  GAME.navigationStack:push(Lobby({serverIp = server}))
  bot:waitForScene("Lobby", menus.SCENE_FRAMES)
  bot:wait(3)
  shootIfNew(capture)
  local loggedIn = bot:waitForState(function()
    return GAME.netClient.state ~= NetClient.STATES.LOGIN and GAME.netClient.state ~= NetClient.STATES.OFFLINE
  end, 60 * 15)
  if not loggedIn then
    bot:log("Online: never logged in to " .. server .. ", only the login screen is photographed")
  else
    bot:wait(SCENE_FRAMES)
    local lobby = topScene()
    local menuScreen = lobby.menuScreen
    local level = menuScreen:getCurrentLevel()
    for index = 1, level.tabs and #level.tabs or 1 do
      if level.tabs then
        menuScreen:pickTab(index)
        bot:wait(LEVEL_FRAMES)
      end
      for row = 1, #menuScreen.shownRows do
        menuScreen.menu:setSelectedIndex(row)
        bot:wait(ROW_FRAMES)
        shootIfNew(capture)
      end
    end
  end
  backTo(capture, capture.mainMenu)
  config.name = name
end

-- Plays an Endless game to its end, photographing it running, paused and over
---@param capture TranslationCapture
local function shootEndlessGame(capture)
  local bot = capture.bot
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenu")
  if bot:state().overlayActive then
    menus.claimDevices(bot, {"z"})
  end
  menus.startMatch(bot, "EndlessMenu", "EndlessGame")
  bot:wait(240)
  shootIfNew(capture)
  bot:tap(menus.PLAYER_KEYS[1].start, 30)
  shootIfNew(capture)
  menus.chooseEntry(bot, "pause_resume", true)
  bot:wait(30)
  menus.topOut(bot, {"c"})
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  menus.dismissResult(bot, nil, "EndlessMenu")
  menus.leaveSetup(bot, "EndlessMenu")
end

-- Returns the profile's folder for the language's capture, emptied of an earlier capture
---@param language string
---@return string
local function emptyCaptureFolder(language)
  local profile = assert(DebugShot.shotsDirectory:match("^(.*)/jobs/"), "the shots folder is not in a profile's jobs")
  local directory = profile .. "/translations/" .. language
  os.execute("rm -rf '" .. directory .. "' && mkdir -p '" .. directory .. "'")
  return directory
end

-- Switches the game to the language and writes the open scenes' texts again in it, as Settings > Language does
---@param language string
local function setLanguage(language)
  config.language_code = language
  GAME:setLanguage(language)
  for _, scene in ipairs(GAME.navigationStack.scenes) do
    scene:refreshLocalization()
  end
end

return function(bot)
  local language = bot:arg("language", "EN")
  if not Localization.data[language] then
    bot:fail("no language " .. language .. ", the game has " .. table.concat(Localization:get_list_codes(), ", "))
  end
  menus.toMainMenu(bot)
  local startLanguage = config.language_code
  setLanguage(language)
  bot:wait(SCENE_FRAMES)

  ---@type TranslationCapture
  local capture = {bot = bot, directory = emptyCaptureFolder(language), shotCount = 0, photographed = {}}
  TranslationUses.start(capture.directory)
  local ok, failure = pcall(function()
    local mainMenu = topScene()
    capture.mainMenu = mainMenu
    menus.toMenuScreenHome(bot)
    walkScene(capture, mainMenu, 0)
    menus.toMenuScreenHome(bot)
    walkFirstRunScene(capture, LanguageSelectSetup())
    walkFirstRunScene(capture, DiscordCommunitySetup())
    walkFirstRunScene(capture, RendererFallbackSetup({rendererName = "Vulkan"}))
    walkOnline(capture, bot:arg("server", "localhost"))
    shootEndlessGame(capture)
  end)
  TranslationUses.writeIndex(capture.directory, language)
  TranslationUses.stop()
  setLanguage(startLanguage or "EN")
  if not ok then
    error(failure, 0)
  end
  bot:log(string.format("%d shots of %s in %s", capture.shotCount, language, capture.directory))
  bot:quit()
end
