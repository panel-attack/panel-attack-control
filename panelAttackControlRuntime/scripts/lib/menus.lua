-- Shares menu navigation, character select and match flows between verification scripts.
local GameModes = require("common.data.GameModes")
local fileUtils = require("client.src.FileUtils")
local Localization = require("client.src.localization")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")

---@class VerifyMenus
local menus = {}

-- how long a script waits for a scene to open, generous for a machine that loads slowly
menus.SCENE_FRAMES = 60 * 60 * 2
-- a raised stack reaches the top and runs out of health well inside this
menus.TOP_OUT_FRAMES = 60 * 120
-- the game over screen ignores presses for its first second
menus.RESULT_LOCK_FRAMES = 70
-- a match that has ended has its result screen up well inside this
local RESULT_FRAMES = 900
-- longer than the half second two local players have to hold a button to leave the result screen
local RESULT_HOLD_SECONDS = 0.7
-- the input device overlay claims a device for a key held a quarter of a second
local CLAIM_SECONDS = 0.4
-- longer than match setup has back held before it leaves
menus.LEAVE_SECONDS = 0.8

-- The keys of the two keyboard configurations a fresh profile gets. Raise for player 2 is o because
-- its second raise key, u, is also player 1's taunt; player 1's second raise key, raise2, picks a menu's next tab.
menus.PLAYER_KEYS = {
  {up = "up", down = "down", left = "left", right = "right", swap = "z", back = "x", raise = "c", raise2 = "v", start = "return",
   tauntUp = "y", tauntDown = "u"},
  {up = "w", down = "s", left = "a", right = "d", swap = "j", back = "k", raise = "o", start = "space",
   tauntUp = "i", tauntDown = "l"},
}

-- the rows of the nested main menu that lead to the scene each entry of the old flat main menu opened. The old options and input
-- configuration screens are pages of Settings now, opened with openSettingsPage, so mm_options and mm_configure have no path.
local NEW_MENU_PATHS = {
  mm_1_endless = {"menu_single_player", "menu_endless"},
  mm_1_puzzle = {"menu_single_player", "menu_missions"},
  mm_1_time = {"menu_single_player", "menu_time_attack"},
  mm_1_vs = {"menu_single_player", "menu_vs_yourself"},
  mm_1_training = {"menu_single_player", "menu_training"},
  mm_1_challenge_mode = {"menu_single_player", "menu_challenge"},
  mm_2_vs_online = {"menu_online"},
  mm_replay_browser = {"menu_replays"},
  mm_set_name = {"menu_settings", "menu_profile", "menu_name"},
}
-- what each page of the old options menu became, by the entry of the options' base page that opened it: a page of Settings, or a
-- row of a page that opens the page's scene
local OPTIONS_PAGES = {
  op_debug = {settingsPage = "menu_developer"},
  op_about = {settingsPage = "op_about"},
  ["Modify User ID"] = {path = {"menu_settings", "menu_profile", "menu_edit_online_id"}, scene = "SetUserIdMenuScene"},
}
-- the rows of the nested main menu that start what each entry of the old local mode menu started
local NEW_LOCAL_MODE_PATHS = {
  vs = {"menu_multiplayer", "menu_versus"},
  rp_browser_info_time_trial = {"menu_multiplayer", "menu_time_attack"},
}

-- Returns the Settings row of the guides and the system info: Help where a bug can be reported from it, About on older checkouts
---@return string
function menus.getHelpRow()
  return Localization.data[config.language_code].op_help and "op_help" or "op_about"
end

-- Returns whether the main menu is nested menus rather than the old flat menu: a page for each menu, on a scene of its own or on a
-- menu screen holding the menus on older checkouts
---@return boolean
function menus.isMainMenuNested()
  local top = gameState.findTopScene()
  return top ~= nil and (top.menuScreen ~= nil or top.page ~= nil)
end

-- Returns the scene a training match plays in: its own scene where the checkout has one, the plain game scene before that
---@return string
function menus.getTrainingGameSceneName()
  if sceneNames.exists("TrainingGameScene") then
    return "TrainingGameScene"
  end
  return "GameBaseScene"
end

-- Opens the rows of the nested main menu one after another
---@param bot ScriptBot
---@param path string[] the rows' title keys
function menus.openRows(bot, path)
  for _, entry in ipairs(path) do
    if not bot:selectEntry(entry, {exact = true}) then
      bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
    end
    bot:tapSelect(30)
  end
end

-- Returns whether a menu screen's list has handed the player's presses to the pane beside it. Branches from before the
-- field's rename to isPaneEntered still call it paneFocused.
---@param list table a MenuScreen's ListWithPreview
---@return boolean
function menus.isPaneEntered(list)
  if list.isPaneEntered ~= nil then
    return list.isPaneEntered
  end
  return list.paneFocused == true
end

-- Returns whether a menu screen's list row is marked as the one whose pane the player went into. Branches from before the
-- field's rename to isOpened still call it opened.
---@param item table a MenuScreen list row's menu item
---@return boolean
function menus.isRowOpened(item)
  if item.isOpened ~= nil then
    return item.isOpened
  end
  return item.opened == true
end

-- Returns the page a scene shows, holding its menu's rows, top bar, tabs and card: the scene's own, or on an older checkout whose
-- scenes hold their menus on a menu screen, the screen's page, or the screen itself where it shows every menu on itself
---@param scene table
---@return table? # nil for a scene that shows no page
function menus.findShownPage(scene)
  local menuScreen = scene.menuScreen
  if menuScreen then
    return menuScreen.page or menuScreen
  end
  return scene.page
end

-- Returns what holds the rows a scene shows, its menu, shownRows and card: the scene's menu rows, or on an older checkout its page
---@param scene table
---@return table? # nil for a scene that shows no rows
function menus.findRowsHolder(scene)
  return scene.menuRows or menus.findShownPage(scene)
end

-- Returns what findRowsHolder finds, for a scene known to be a menu
---@param scene table
---@return table
function menus.getRowsHolder(scene)
  return assert(menus.findRowsHolder(scene), "the scene shows no rows")
end

-- Returns the card of a player's challenges while it is over the online lobby
---@param scene table
---@return table?
function menus.findOpenChallenges(scene)
  local challengeOverlay = scene.playersTab and scene.playersTab.challengeOverlay
  if challengeOverlay and not challengeOverlay.isClosed then
    return challengeOverlay
  end
end

-- Returns the menu of rows a scene takes input in: its own rows, or its page's where the page holds them, the modes on the card
-- of a player's challenges while it is over the online lobby, or on a checkout whose menu screen has a list with a preview pane,
-- the list's rows or the pane's once the player entered the pane
---@param scene table
---@return table? # nil for a scene that shows no rows
function menus.findShownRows(scene)
  local challengeOverlay = menus.findOpenChallenges(scene)
  if challengeOverlay then
    return challengeOverlay.menu
  end
  local list = scene.menuScreen and scene.menuScreen.listWithPreview
  if list then
    return menus.isPaneEntered(list) and list.paneMenu or list.menu
  end
  local rows = menus.findRowsHolder(scene)
  return rows and rows.menu
end

-- Returns the menu findShownRows finds, for a scene known to be a menu
---@param scene table
---@return table
function menus.getShownRows(scene)
  return assert(menus.findShownRows(scene), "the scene shows no rows")
end

-- Goes back to the lowest scene of the class on the navigation stack, which older checkouts find by its name
---@param sceneClass any a Scene class
function menus.popToScene(sceneClass)
  local stack = GAME.navigationStack
  if stack.popToLowest then
    stack:popToLowest(sceneClass)
  else
    stack:popToName(sceneClass.name)
  end
end

-- Returns whether the player is on Home, the first menu of the nested main menu
---@return boolean
function menus.isOnHome()
  local top = gameState.getTopScene()
  local menuScreen = top.menuScreen
  if menuScreen then
    local list = menuScreen.listWithPreview
    return #menuScreen.levels == 1 and not (list and menus.isPaneEntered(list))
  end
  return sceneNames.getName(top) == "MainMenuScene" and top:getOwner() == top
end

-- Backs the nested main menu out to Home, as leaving a scene lands on the menu it was opened from
---@param bot ScriptBot
function menus.goBackToHome(bot)
  for _ = 1, 10 do
    if menus.isOnHome() then
      return
    end
    bot:tapBack(15)
  end
  bot:fail("the menu never got back to Home")
end

-- Confirms the script starts where every script does: the runtime boots the game, presses through
-- the title screen and builds a fresh main menu before it starts one
---@param bot ScriptBot
function menus.waitForMainMenu(bot)
  bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
end

-- Highlights the main menu entry whose localization key contains the given text and opens it,
-- failing the run when the entry is not there or the expected scene never appears
---@param bot ScriptBot
---@param entryText string the localization key of the entry, "mm_1_vs" for 1P vs yourself. The key is what
--- the menu reports as its text, and it is the same in every language.
---@param sceneName string? the scene the entry opens; without it, leaving the main menu is enough
function menus.openMainMenuEntry(bot, entryText, sceneName)
  local path = menus.isMainMenuNested() and NEW_MENU_PATHS[entryText]
  if path then
    menus.goBackToHome(bot)
    menus.openRows(bot, path)
  else
    if not bot:selectEntry(entryText) then
      bot:fail("no main menu entry containing '" .. entryText .. "', highlighted: " .. tostring(bot:getSelectedEntryLabel()))
    end
    bot:tapSelect(30)
  end
  bot:waitForSceneToEnd("MainMenuScene", menus.SCENE_FRAMES)
  -- the entry has opened its scene by now, so a wrong name fails in a second rather than after the long wait
  if sceneName then
    bot:waitForScene(sceneName, 60)
  end
end

-- Opens what a page of the old options menu became: the Developer or Help page under Settings, or the user id scene from
-- Settings > Profile. The old flat main menu still opens the options menu on the page.
---@param bot ScriptBot
---@param entry string the base page's entry for the page: op_debug, op_about or Modify User ID
function menus.openOptionsPage(bot, entry)
  local page = menus.isMainMenuNested() and OPTIONS_PAGES[entry]
  if page and entry == "op_about" then
    menus.openSettingsPage(bot, menus.getHelpRow())
  elseif page and page.settingsPage then
    menus.openSettingsPage(bot, page.settingsPage)
  elseif page then
    menus.goBackToHome(bot)
    menus.openRows(bot, page.path)
    bot:waitForSceneToEnd("MainMenuScene", menus.SCENE_FRAMES)
    bot:waitForScene(page.scene, 60)
  else
    menus.openMainMenuEntry(bot, "mm_options", "OptionsMenuScene")
    menus.chooseEntry(bot, entry, true)
  end
end

-- Returns the level of an older checkout's menu screen the player is in: the entered pane's, or the current level's. A menu screen
-- of one column has no panes, so its current level is the one the player is in.
---@param menuScreen table a MenuScreen
---@return table
function menus.getActiveLevel(menuScreen)
  return menuScreen.getActiveLevel and menuScreen:getActiveLevel() or menuScreen:getCurrentLevel()
end

-- The title key of the menu the player is in on the scene, such as op_audio: the menu scene's, or on an older checkout the shown
-- page's or the active level's of the menu screen holding the menus
---@param scene table? the scene on top if not given
---@return string?
function menus.getShownMenuTitle(scene)
  scene = scene or gameState.getTopScene()
  if scene.menuScreen then
    return menus.getActiveLevel(scene.menuScreen).title
  end
  if scene.menuRows then
    -- the replay browser's folders are named only on the top bar
    return scene.options and scene.options.title or scene.page.topBar.heading.text
  end
  return scene.page and scene.page.options.title
end

-- Opens a row of Settings on the nested main menu from Home and checks the player is on its page of rows after, as General,
-- Graphics, Audio, Language, Profile, Mods, Help and Developer all are
---@param bot ScriptBot
---@param title string the Settings row's title key, such as op_general or menu_controls
function menus.openSettingsPage(bot, title)
  menus.goBackToHome(bot)
  menus.openRows(bot, {"menu_settings", title})
  -- a row such as Controls opens a scene of its own rather than a menu of the main menu
  if bot:getSceneName() ~= "MainMenuScene" then
    return
  end
  if menus.getShownMenuTitle() ~= title then
    bot:fail("opening " .. title .. " in Settings didn't show its page, the player is on " .. tostring(menus.getShownMenuTitle()))
  end
end

-- Returns a language's name in itself, which is how its row in Settings > Language reads
---@param code string
---@return string
local function getLanguageName(code)
  return Localization.data[code]["LANG"]
end

-- Picks the language's row in the Language pane the player is in, checking the language changed with the menu staying open
---@param bot ScriptBot
---@param code string
local function pickLanguage(bot, code)
  local name = getLanguageName(code)
  if not bot:selectEntry(name, {exact = true}) then
    bot:fail("no " .. name .. " row in Language, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tapSelect(30)
  if config.language_code ~= code or bot:getSceneName() ~= "MainMenuScene" then
    bot:fail("choosing " .. name .. " did not change the language in place: " .. bot:summarizeState())
  end
end

-- Enters Settings > Language, picks the first other language, photographs it if named, and picks the starting one back
---@param bot ScriptBot
---@param shotName string?
function menus.switchLanguageAndBack(bot, shotName)
  menus.openSettingsPage(bot, "op_language")
  local start = config.language_code
  local other
  for _, code in ipairs(Localization:get_list_codes()) do
    if other == nil and code ~= start then
      other = code
    end
  end
  pickLanguage(bot, assert(other, "only one language to pick from"))
  bot:log("Language " .. tostring(start) .. " -> " .. tostring(other))
  if shotName then
    bot:takeShot(shotName)
  end
  pickLanguage(bot, assert(start, "the game has a language once its menus are up"))
end

-- Plays the replay the browser has selected, which on opening is the newest in the last replay's folder: on the nested
-- browser the row plays it straight away, on the old one its info screen comes first, below the folder's parent entry
---@param bot ScriptBot
function menus.openSelectedReplay(bot)
  if not menus.isMainMenuNested() then
    bot:tap("down", 10)
    bot:tapSelect(20)
    bot:takeShot("replay-info")
  end
  bot:tapSelect(20)
  bot:waitForScene("ReplayGameScene", menus.SCENE_FRAMES)
end

-- Returns whether the replay browser has a Go to Latest row, as one whose rows aren't the files of a folder does
---@return boolean
function menus.hasGoToLatest()
  return Localization.data[config.language_code].rp_go_to_latest ~= nil
end

-- Finds the first replay under the profile's replays folder whose file name contains the text
---@param text string
---@return string? directory
---@return string? filename
local function findReplay(text)
  for _, record in ipairs(fileUtils.getFilteredFilesRecursive("replays")) do
    if string.find(record.filename, text, 1, true) then
      return record.directory, record.filename
    end
  end
end

-- Walks the file list of a checkout from before the game took dropped replays to the replay, and watches it
---@param bot ScriptBot
---@param directory string
---@param filename string
local function watchListedReplay(bot, directory, filename)
  -- the browser opens on the folder of the last replay saved, with its cursor on the parent entry openSelectedReplay steps down from
  GAME.lastReplayPath = directory
  menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowserScene")
  for _, item in ipairs(fileUtils.getFilteredDirectoryItems(directory)) do
    if item == filename then
      break
    end
    bot:tap("down", 8)
  end
  menus.openSelectedReplay(bot)
end

-- Watches the first replay whose file name contains the text. Dropping its file on the main menu opens the replay browser with it
-- selected, however the checkout's browser lists its replays.
---@param bot ScriptBot
---@param text string
function menus.watchReplay(bot, text)
  local directory, filename = findReplay(text)
  if not directory or not filename then
    bot:fail("no replay with '" .. text .. "' in its name")
    return
  end
  local path = directory .. "/" .. filename
  bot:log("replay " .. path)
  if not GAME.onFileDropped then
    watchListedReplay(bot, directory, filename)
    return
  end
  if not GAME:onFileDropped(love.filesystem.newFile(path)) then
    bot:fail("the game did not take the dropped replay " .. path)
  end
  bot:waitForScene("ReplayBrowserScene", menus.SCENE_FRAMES)
  bot:wait(30)
  bot:takeShot("replay-selected")
  bot:tapSelect(20)
  bot:waitForScene("ReplayGameScene", menus.SCENE_FRAMES)
end

-- Goes up a folder in the replay browser with Backspace, failing if it stayed in the same one
---@param bot ScriptBot
function menus.goUpReplayFolder(bot)
  if not menus.isMainMenuNested() then
    -- the old browser comes back on the replay's info screen, one escape away from its file list
    bot:tap("escape", 15)
    bot:tap("backspace", 15)
    return
  end
  local before = menus.getShownMenuTitle()
  bot:tap("backspace", 15)
  if menus.getShownMenuTitle() == before then
    bot:fail("backspace did not go up from the folder " .. tostring(before))
  end
  bot:log("backspace went up from " .. tostring(before) .. " to " .. tostring(menus.getShownMenuTitle()))
end

-- Leaves the replay browser for the main menu, with back from each folder it is in
---@param bot ScriptBot
function menus.leaveReplayBrowser(bot)
  for _ = 1, 8 do
    if bot:getSceneName() == "MainMenuScene" then
      return
    end
    bot:tapBack(15)
  end
  bot:waitForScene("MainMenuScene", 60)
end

-- Opens the input configuration: the Controls pane of Settings on the nested main menu, its own scene on the old one
---@param bot ScriptBot
function menus.openInputConfiguration(bot)
  if menus.isMainMenuNested() then
    menus.openSettingsPage(bot, "menu_controls")
  else
    menus.openMainMenuEntry(bot, "mm_configure", "InputConfigMenuScene")
  end
end

-- Leaves the input configuration for the main menu, which saves its bindings
---@param bot ScriptBot
function menus.leaveInputConfiguration(bot)
  if bot:getSceneName() == "MainMenuScene" then
    bot:tapBack(20)
    if menus.getShownMenuTitle() == "menu_controls" then
      bot:fail("escape did not leave Controls: " .. bot:summarizeState())
    end
  else
    -- back leaves at once from the screen whose Back is in a row of buttons, and goes to the back entry first on the older one
    for _ = 1, 2 do
      bot:tapBack(20)
      if bot:getSceneName() == "MainMenuScene" then
        return
      end
    end
    bot:fail("back did not leave the input configuration: " .. bot:summarizeState())
  end
end

-- Opens mod management on its characters tab: from Settings > Mods on the nested main menu, through the options' base page on the
-- old one
---@param bot ScriptBot
---@param tab string? the title key of the tab to open instead, on the nested main menu only
---@return string? # the title of the page back from mod management returns to on the nested main menu, nil on the old flat one
function menus.openModManagement(bot, tab)
  if menus.isMainMenuNested() then
    menus.goBackToHome(bot)
    menus.openRows(bot, {"menu_settings"})
    return menus.openModManagementFromSettings(bot, tab)
  end
  menus.openMainMenuEntry(bot, "mm_options", "OptionsMenuScene")
  menus.chooseEntry(bot, "mod_manage_title", true)
  bot:waitForScene("ModManagementScene", 120)
end

-- Opens mod management on the tab from the nested main menu's Settings: Mods opens it, or on a checkout from before it did, opens a
-- page with a row per tab
---@param bot ScriptBot
---@param tab string? the tab's title key, Characters when nil
---@return string # the title of the page back from mod management returns to, Mods where Mods opened a page and Settings otherwise
function menus.openModManagementFromSettings(bot, tab)
  menus.openRows(bot, {"menu_mods"})
  for _ = 1, menus.SCENE_FRAMES do
    if bot:getSceneName() == "ModManagementScene" or menus.getShownMenuTitle() == "menu_mods" then
      break
    end
    bot:wait(1)
  end
  if bot:getSceneName() ~= "ModManagementScene" then
    menus.openRows(bot, {tab or "mod_manage_characters"})
    bot:waitForScene("ModManagementScene", 120)
    return "menu_mods"
  end
  local modManagement = gameState.getTopScene()
  for i, candidate in ipairs(modManagement.TABS) do
    if candidate.title == (tab or "mod_manage_characters") then
      modManagement.tabGroup:selectAndReport(i)
    end
  end
  return "menu_settings"
end

-- Goes back one menu: back on a menu page, which has no back entry, the back entry on an older menu
---@param bot ScriptBot
function menus.leaveMenu(bot)
  if menus.findShownPage(gameState.getTopScene()) then
    bot:tapBack(20)
  else
    menus.chooseEntry(bot, "back", true)
  end
end

-- Highlights the entry of the menu that has focus and activates it with select, the keyboard's Swap1, which unlike
-- return is not a player's start button in a game
---@param bot ScriptBot
---@param entryText string
---@param exact boolean? the whole label must match
function menus.chooseEntry(bot, entryText, exact)
  if not bot:selectEntry(entryText, {exact = exact}) then
    bot:fail("no entry '" .. entryText .. "' in " .. tostring(bot:getSceneName()) .. ", highlighted: "
             .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tapSelect(20)
end

-- Moves a menu entry's control with a direction key, checks it and the config value behind it changed,
-- and moves it back. Tries the other direction when the control already sits at its end, and select when neither moves it, as a
-- switch flips only with select.
---@param bot ScriptBot
---@param entry string the entry's label or localization key
---@param configKey string? the config value the control writes
---@param keys table? the keys whose right, left and swap move the control, the arrows and z by default
function menus.changeAndRestore(bot, entry, configKey, keys)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no " .. entry .. " entry in " .. tostring(bot:getSceneName()) .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  local before, configBefore = bot:getSelectedEntryValue(), configKey and bot:getConfig(configKey)
  local keySet = keys or menus.PLAYER_KEYS[1]
  local key, undo = keySet.right, keySet.left
  bot:tap(key, 15)
  if bot:getSelectedEntryValue() == before then
    key, undo = undo, key
    bot:tap(key, 15)
  end
  if bot:getSelectedEntryValue() == before then
    key, undo = keySet.swap, keySet.swap
    bot:tap(key, 15)
  end
  local after = bot:getSelectedEntryValue()
  if after == before then
    bot:fail(entry .. " did not change from " .. tostring(before))
  end
  if configKey and bot:getConfig(configKey) == configBefore then
    bot:fail(entry .. " changed to " .. tostring(after) .. " but config." .. configKey .. " stayed " .. tostring(configBefore))
  end
  bot:log(entry .. " " .. tostring(before) .. " -> " .. tostring(after))
  bot:tap(undo, 15)
  if bot:getSelectedEntryValue() ~= before or (configKey and bot:getConfig(configKey) ~= configBefore) then
    bot:fail(entry .. " did not go back to " .. tostring(before) .. ", it is " .. tostring(bot:getSelectedEntryValue()))
  end
end

-- Repeatedly presses player 1's swap to claim a keyboard and activate the selected ready button.
-- Returns whether the script left the scene within 20 attempts.
---@param bot ScriptBot
---@param sceneName string the scene being left
---@return boolean left whether the scene was actually left
function menus.readyUp(bot, sceneName)
  local attempts = 0
  while bot:getSceneName() == sceneName and attempts < 20 do
    attempts = attempts + 1
    bot:press(bot:getSelectKey(), 40)
    bot:wait(60)
  end

  return bot:getSceneName() ~= sceneName
end

-- Claims one keyboard configuration per player by holding a key of each, in player order, and waits
-- for the overlay to close. A one player room that already has a device never opens the overlay.
---@param bot ScriptBot
---@param keys string[] a key of each player's configuration, such as {"z", "j"}
function menus.claimDevices(bot, keys)
  local opened = bot:waitForState(function(state)
    return state.overlayActive == true
  end, 60)
  if not opened then
    return
  end
  for _, key in ipairs(keys) do
    bot:hold(key, CLAIM_SECONDS)
    bot:wait(10)
  end
  local closed = bot:waitForState(function(state)
    return state.overlayActive ~= true
  end, 120)
  if not closed then
    bot:fail("the input device overlay stayed open after claiming " .. table.concat(keys, ", ") .. ": " .. bot:summarizeState())
  end
end

-- Which keyboard configuration the first player holds, as an index into PLAYER_KEYS. A game that already
-- ran a one player mode hands the player the keyboard it used then, without asking.
---@param bot ScriptBot
---@return integer
function menus.getClaimedKeyboardIndex(bot)
  local room = GAME.battleRoom
  local player = room and room.players[1]
  for index, configuration in ipairs(GAME.input.inputConfigurations) do
    if player and player.inputConfiguration == configuration and index <= #menus.PLAYER_KEYS then
      return index
    end
  end
  bot:fail("the puzzle player holds no keyboard configuration: " .. bot:summarizeState())

  return 1
end

-- The keys of the keyboard configuration the first player holds
---@param bot ScriptBot
---@return table keys one of PLAYER_KEYS
function menus.getClaimedKeys(bot)
  return menus.PLAYER_KEYS[menus.getClaimedKeyboardIndex(bot)]
end

-- Returns whether match setup shows a column of settings for each player rather than an older checkout's grid
---@return boolean
local function isSetupInColumns()
  return gameState.findSetupColumn(gameState.getTopGameScene()) ~= nil
end

-- Selects a setting on match setup: moves the grid's cursor with one key until it sits on the element, or player 1's selection up
-- their column of settings, which goes around
---@param bot ScriptBot
---@param element string the element's grid name, such as "levelSelection"
---@param key string the direction key to press on the grid
function menus.moveCursorTo(bot, element, key)
  if isSetupInColumns() then
    key = menus.PLAYER_KEYS[1].up
  end
  for _ = 1, 12 do
    if bot:getState().cursorElement == element then
      return
    end
    bot:tap(key, 8)
  end
  if bot:getState().cursorElement ~= element then
    bot:fail("the cursor never reached " .. element .. ": " .. bot:summarizeState())
  end
end

-- Changes the selected setting of match setup with a direction, which the grid takes only between a select and a confirm
---@param bot ScriptBot
---@param key string the direction to change it in
---@param times integer
---@param keys table? the player's keys, player 1's by default
function menus.adjustSelection(bot, key, times, keys)
  keys = keys or menus.PLAYER_KEYS[1]
  local isEntered = not isSetupInColumns()
  if isEntered then
    bot:tap(keys.swap, 10)
  end
  for _ = 1, times do
    bot:tap(key, 8)
  end
  if isEntered then
    bot:tap(keys.swap, 10)
  end
end

-- Switches a classic setup to modern with the style toggle, so the level selection shows
---@param bot ScriptBot
function menus.chooseModernStyle(bot)
  if bot:getState().style ~= GameModes.Styles.CLASSIC then
    return
  end
  menus.moveCursorTo(bot, "styleSelection", "left")
  if isSetupInColumns() then
    bot:tap(menus.PLAYER_KEYS[1].right, 10)
  else
    bot:tap(menus.PLAYER_KEYS[1].swap, 10)
  end
  if bot:getState().style ~= GameModes.Styles.MODERN then
    bot:fail("the style toggle did not switch to modern: " .. bot:summarizeState())
  end
end

-- Readies the player up from wherever the cursor is and waits for the match scene
---@param bot ScriptBot
---@param setupScene string
---@param gameScene string
function menus.startMatch(bot, setupScene, gameScene)
  menus.moveCursorTo(bot, "readyButton", "right")
  if not menus.readyUp(bot, setupScene) then
    bot:fail("could not ready up on " .. setupScene .. ": " .. bot:summarizeState())
  end
  bot:waitForScene(gameScene, menus.SCENE_FRAMES)
end

-- Checks the match's simulation clock advances once the countdown is under way
---@param bot ScriptBot
function menus.checkClockRuns(bot)
  local moved = bot:waitForChange(function(state)
    return state.matchClock
  end, 300)
  if not moved then
    bot:fail("the match clock is not advancing: " .. bot:summarizeState())
  end
end

-- Pauses with player 1's start key, checks the clock holds still, then resumes from the pause menu
---@param bot ScriptBot
function menus.pauseAndResume(bot)
  bot:tap(menus.PLAYER_KEYS[1].start, 20)
  local paused = bot:waitForState(function(state)
    return state.matchPaused == true
  end, 60)
  if not paused then
    bot:fail("start did not pause the match: " .. bot:summarizeState())
  end
  local clock = bot:getState().matchClock
  bot:wait(30)
  if bot:getState().matchClock ~= clock then
    bot:fail("the match clock moved while paused: " .. bot:summarizeState())
  end
  bot:takeShot("paused")
  menus.chooseEntry(bot, "pause_resume", true)
  local resumed = bot:waitForState(function(state)
    return state.matchPaused ~= true
  end, 60)
  if not resumed then
    bot:fail("pause_resume did not resume the match: " .. bot:summarizeState())
  end
  menus.checkClockRuns(bot)
end

-- Pauses and leaves the match through the pause menu's last entry, which aborts it
---@param bot ScriptBot
---@param setupScene string the scene the match returns to
function menus.abortMatch(bot, setupScene)
  bot:tap(menus.PLAYER_KEYS[1].start, 20)
  if not bot:waitForState(function(state)
    return state.matchPaused == true
  end, 60) then
    bot:fail("start did not pause the match: " .. bot:summarizeState())
  end
  -- a mode that counts leaving as a loss warns first, with a "leave" of its own; older game versions call it "back" elsewhere
  if bot:selectEntry("leave", {exact = true}) then
    bot:tapSelect(20)
    if bot:getState().matchPaused and bot:selectEntry("leave", {exact = true}) then
      bot:tapSelect(20)
    end
  else
    menus.chooseEntry(bot, "back", true)
  end
  bot:waitForScene(setupScene, menus.SCENE_FRAMES)
end

-- Holds each player's raise key until the match ends, which a stack pushed to the top always does
---@param bot ScriptBot
---@param raiseKeys string[]
function menus.raiseToTopOut(bot, raiseKeys)
  for _, key in ipairs(raiseKeys) do
    bot:sendKeyDown(key)
  end
  local ended = bot:waitForState(function(state)
    return state.matchEnded == true
  end, menus.TOP_OUT_FRAMES)
  for _, key in ipairs(raiseKeys) do
    bot:sendKeyUp(key)
  end
  if not ended then
    bot:fail("the match did not end while raising: " .. bot:summarizeState())
  end
end

-- Waits for the result screen, checks its text and photographs it. Split from dismissResult because
-- not every script leaves the result the same way: a puzzle is left with the player's own key and
-- stays in its game scene, and that is the only half of this the two do differently.
---@param bot ScriptBot
---@param expectedText string? the localized result, such as loc("pl_gameover")
---@param shotName string what the photograph is called
---@return table state the state as the result screen showed it
function menus.expectResult(bot, expectedText, shotName)
  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, RESULT_FRAMES) then
    bot:fail("no result screen after the match: " .. bot:summarizeState())
  end
  local result = bot:getState()
  if expectedText and result.resultText ~= expectedText then
    bot:fail("the result reads '" .. tostring(result.resultText) .. "', expected '" .. expectedText .. "'")
  end
  bot:takeShot(shotName)

  return result
end

-- Waits for the result screen, checks its text, and leaves it with a key no setup scene reacts to
---@param bot ScriptBot
---@param expectedText string? the localized result, such as loc("pl_gameover")
---@param setupScene string the scene the result screen returns to
---@return table state the state as the result screen showed it
function menus.dismissResult(bot, expectedText, setupScene)
  local result = menus.expectResult(bot, expectedText, "result")
  bot:wait(menus.RESULT_LOCK_FRAMES)
  -- backspace is a menu key, so it counts as a press, and no character select cursor reads it; it is held
  -- because with two local players the result screen only lets go of a button held for half a second
  bot:hold("backspace", RESULT_HOLD_SECONDS)
  bot:wait(10)
  bot:waitForScene(setupScene, menus.SCENE_FRAMES)

  return result
end

-- How many replays the folder of the last saved replay holds, 0 before any was saved. GAME.lastReplayPath is the replay's file
-- on a checkout whose browser opens on the replay itself, its folder on older ones.
---@return integer
function menus.countReplays()
  local path = GAME.lastReplayPath
  if not path then
    return 0
  end
  local folder = path
  if path:match("%.json$") then
    folder = path:match("(.*)/")
  end
  return #love.filesystem.getDirectoryItems(folder)
end

-- Fails unless a match saved a replay since the count was taken
---@param bot ScriptBot
---@param before integer what countReplays returned before the match
---@param pathBefore string? GAME.lastReplayPath before the match
function menus.checkReplaySaved(bot, before, pathBefore)
  local path = GAME.lastReplayPath
  if not path or (path == pathBefore and menus.countReplays() <= before) then
    bot:fail("the match saved no replay: last replay path " .. tostring(path))
  end
  bot:log("replay saved at " .. path)
end

-- Readies every player with one press of their own swap key on the ready button their cursor starts on,
-- then waits for the match. One press each, because a second press would take the ready back.
---@param bot ScriptBot
---@param players integer
---@param gameScene string
function menus.readyPlayers(bot, players, gameScene)
  for i = 1, players do
    bot:tap(menus.PLAYER_KEYS[i].swap, 15)
  end
  bot:waitForScene(gameScene, menus.SCENE_FRAMES)
end

-- Leaves match setup with the player's back key: held on the columns, while on the grid it first unreadies, then jumps to leave and
-- then takes it
---@param bot ScriptBot
---@param setupScene string
---@param destination string? the scene leaving returns to, the main menu by default
---@param backKey string? the key the cursor's player backs out with, keyboard 1's by default
function menus.leaveSetup(bot, setupScene, destination, backKey)
  backKey = backKey or menus.PLAYER_KEYS[1].back
  if isSetupInColumns() then
    bot:hold(backKey, menus.LEAVE_SECONDS)
  else
    for _ = 1, 3 do
      if bot:getState().cursorElement == "leaveButton" then
        break
      end
      bot:tap(backKey, 15)
    end
    if bot:getState().cursorElement ~= "leaveButton" then
      bot:fail("the back key never reached leave: " .. bot:summarizeState())
    end
    bot:tap(backKey, 30)
  end
  bot:waitForSceneToEnd(setupScene, menus.SCENE_FRAMES)
  bot:waitForScene(destination or "MainMenuScene", 60)
  -- presses while the scenes change are lost
  bot:wait(30)
end

-- Opens a mode of the old local mode menu, through the rows of the nested main menu that start it when there is one
---@param bot ScriptBot
---@param modeEntry string the local mode menu entry
function menus.openLocalMode(bot, modeEntry)
  if menus.isMainMenuNested() then
    menus.goBackToHome(bot)
    menus.openRows(bot, NEW_LOCAL_MODE_PATHS[modeEntry])
  else
    menus.openMainMenuEntry(bot, "mm_2_vs_local", "LocalGameModeSelectionScene")
    menus.chooseEntry(bot, modeEntry, true)
  end
end

-- Plays a local two player match on two keyboards from the local mode menu to its result and back out:
-- both claim a device, both ready, both raise until the match ends, and the result names a winner or a draw
---@param bot ScriptBot
---@param modeEntry string the local mode menu entry
---@param gameScene string
function menus.playLocalTwoPlayer(bot, modeEntry, gameScene)
  menus.waitForMainMenu(bot)
  local nested = menus.isMainMenuNested()
  menus.openLocalMode(bot, modeEntry)
  bot:waitForScene("MatchSetupScene", 60)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap, menus.PLAYER_KEYS[2].swap})
  bot:takeShot("character-select-2p")

  menus.readyPlayers(bot, 2, gameScene)
  menus.checkClockRuns(bot)
  menus.raiseToTopOut(bot, {menus.PLAYER_KEYS[1].raise, menus.PLAYER_KEYS[2].raise})
  local result = menus.dismissResult(bot, nil, "MatchSetupScene")
  local winners = result.winners or 0
  if winners == 1 and not string.find(result.resultText, loc("ss_p_wins", ""), 1, true) then
    bot:fail("one winner but the result reads '" .. tostring(result.resultText) .. "'")
  elseif winners ~= 1 and result.resultText ~= loc("ss_draw") then
    bot:fail(winners .. " winners but the result reads '" .. tostring(result.resultText) .. "'")
  end
  bot:log("result: " .. tostring(result.resultText) .. ", wins " .. tostring(result.p1Wins) .. "-" .. tostring(result.p2Wins))

  if nested then
    menus.leaveSetup(bot, "MatchSetupScene")
  else
    menus.leaveSetup(bot, "MatchSetupScene", "LocalGameModeSelectionScene")
    menus.chooseEntry(bot, "back", true)
    bot:waitForScene("MainMenuScene", 60)
  end
end

return menus
