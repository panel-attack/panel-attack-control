--- Photograph every translation the game shows, in one language, for the translation editor
--- Walks every menu and tab of the main menu and of the screens its rows open, opening each picker's list and each mission set,
--- then the first-run screens, Online, Endless and Time Attack in each classic difficulty with an Endless game, the missions'
--- puzzle games of each kind of goal, a challenge won to its recap and one left in progress, two local two player matches, the
--- settings that show more rows, the replays the capture saved and the shortcuts' notifications. A screen is photographed whenever it
--- shows a translation not yet photographed on that scene. The shots and
--- index.json, which lists each shot's translations and where they are and the step of the walk it was taken at, go in the profile's
--- translations/<language> folder, replacing an earlier capture, where `panelAttackControl translationBuild` packs them. An area that
--- fails is logged and the walk
--- goes on with the next from the main menu.
--- Another language also photographs each step English photographed, so capture English first.
--- Needs a window: run with --window=1280x720. Puts the config, the challenge runs, the clipboard and the language back.
--- @arg language  the language code to photograph in, EN if left out
--- @arg server  the server Online logs in to, localhost if left out: start the checkout's server first
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local onlineLobby = require("tools.panelAttackControlRuntime.scripts.lib.onlineLobby")
local puzzleGames = require("tools.panelAttackControlRuntime.scripts.lib.puzzleGames")
local DebugShot = require("tools.panelAttackControlRuntime.DebugShot")
local TranslationUses = require("tools.panelAttackControlRuntime.TranslationUses")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")
local InputSource = require("client.src.input.InputSource")
local ModManagementScene = require("client.src.scenes.ModManagementScene")
local LanguageSelectSetupScene = require("client.src.scenes.LanguageSelectSetupScene")
local DiscordCommunitySetupScene = require("client.src.scenes.DiscordCommunitySetupScene")
local RendererFallbackSetupScene = require("client.src.scenes.RendererFallbackSetupScene")
local LobbyScene = require("client.src.scenes.LobbyScene")
local MainMenuScene = require("client.src.scenes.MainMenuScene")
local NetClient = require("client.src.network.NetClient")
local ChallengeModeSave = require("client.src.ChallengeModeSave")
local LevelPresets = require("common.data.LevelPresets")
local GameModes = require("common.data.GameModes")
local BootScene = require("client.src.scenes.BootScene")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local ReplayBrowserScene = require("client.src.scenes.ReplayBrowserScene")
local PortraitGameScene = require("client.src.scenes.PortraitGameScene")
local PanelLoader = require("client.src.mods.PanelLoader")
local DebugSettings = require("client.src.debug.DebugSettings")
local Scores = require("client.src.Scores")
local system = require("client.src.system")
local consts = require("common.engine.consts")
local NetworkProtocol = require("common.network.NetworkProtocol")
local json = require("common.lib.dkjson")
local socket = require("socket")
local stagedFiles = require("tools.panelAttackControlRuntime.scripts.translations.stagedFiles")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
local serverMessages = require("tools.panelAttackControlRuntime.scripts.translations.serverMessages")

-- the rows that open a scene without changing a setting, connecting, opening a link or leaving the game, by their title's key
local SCENE_ROWS = {
  menu_challenge = true, menu_missions = true, menu_endless = true, menu_time_attack = true, menu_vs_yourself = true,
  menu_training = true, menu_versus = true, menu_replays = true, menu_controls = true, mm_music_test = true, menu_name = true,
  menu_edit_online_id = true, menu_system_info = true,
}
-- how deep the walk goes into menus inside menus, past any the game has
local DEEPEST_LEVEL = 8
-- frames for a selection, a menu or a scene to settle before its shot
local ROW_FRAMES, LEVEL_FRAMES, SCENE_FRAMES = 4, 12, 45
-- frames the server takes to answer a request for the leaderboard, generously
local LEADERBOARD_FRAMES = 120
-- seconds the lobby shows the server's welcome before what to do in the lobby, and a little more
local WELCOME_FRAMES = 60 * 6
-- the most frames a login or a request to the server takes to end, past the 5 seconds a request waits for an answer
local LOGIN_FRAMES = 60 * 15
-- the classic style's difficulties: easy, normal, hard and EX
local DIFFICULTY_COUNT = 4
-- the set and puzzle whose recorded solution goalPuzzles plays, and its swaps at the level the solution was recorded at
local SOLVED_SET, SOLVED_PUZZLE, SOLUTION_LEVEL = "puzzle_set_name_novice_combos", 5, 10
local LOSING_SWAPS = {{2, 3}, {2, 4}}
local SOLUTION_SWAPS = {{3, 1}, {3, 2}, {2, 3}, {1, 4}, {3, 3}}

---@class TranslationCapture
---@field bot ScriptBot the script's bot, whose fail raises an error the area it is in catches
---@field directory string
---@field language string the language code photographed
---@field shotCount integer
---@field step integer how many times the capture has looked for a translation to photograph, the same in every language
---@field englishSteps table<integer, boolean> the steps the English capture photographed, which every other language photographs too
---@field photographed table<string, table<string, boolean>> the keys photographed on each scene, by the scene's name
---@field walkedLevels table<string, boolean> the menus walked, by their scene's name and title, so a menu every set repeats is walked once
---@field mainMenu Scene?

-- the rows of the main menu that open a menu of its own rather than a scene, by their title's key, where each menu is a scene of
-- its own; an older checkout marks such a row with the level it opens
local MAIN_MENU_ROWS_OPENING_MENUS = {
  menu_single_player = true, menu_multiplayer = true, menu_settings = true, op_general = true, op_graphics = true, op_audio = true,
  op_language = true, menu_profile = true, menu_mods = true, op_about = true,
  op_help = true, menu_developer = true,
}
-- the scenes whose rows that open a scene all open a menu of the scene's own: Challenge's difficulties and the warning before a
-- new game, and a lobby player's challenges
local SCENES_OPENING_ONLY_MENUS = {ChallengeModeMenuScene = true, LobbyScene = true}

-- Returns the tabs of the menu the scene shows, nil for a menu without tabs
---@param scene table
---@return table[]?
local function getShownTabs(scene)
  if scene.menuScreen then
    return scene.menuScreen:getCurrentLevel().tabs
  end
  local menuRows = scene.menuRows
  if menuRows then
    local tabs = menuRows.tabs
    return tabs and tabs.buttonGroup.buttons
  end
  return scene.page.options.tabs
end

-- Picks the tab of the menu the scene shows through its row of tabs, as a press does, so the row shows the tab picked
---@param scene table
---@param index integer
local function pickTab(scene, index)
  local menuRows = scene.menuRows
  if menuRows then
    menuRows.tabs.buttonGroup:choose(index)
  else
    menus.getRowsHolder(scene).tabsRow.buttonGroup:choose(index)
  end
end

-- Writes the main menu's version lines again, as they read the updater and the LÖVE version only when written: through the main
-- menu, or where the version is an overlay on each of its menus, through Home's
---@param mainMenu table
local function refreshVersionInfo(mainMenu)
  if mainMenu.refreshVersionInfo then
    mainMenu:refreshVersionInfo()
    return
  end
  for _, child in ipairs(mainMenu.uiRoot.children) do
    if child.TYPE == "VersionInfo" then
      child:showLines()
    end
  end
end

-- Photographs the screen when it shows a key not yet photographed on its scene, on a label or in text a frame draws without one, or
-- when the English capture photographed this step, so a key the language's text can't be found in still has a shot of where English
-- shows it
---@param capture TranslationCapture
local function shootIfNew(capture)
  capture.step = capture.step + 1
  TranslationUses.watchFrame()
  capture.bot:wait(1)
  local drawnKeys = TranslationUses.endFrameWatch()
  local sceneName = sceneNames.getName(gameState.getTopScene()) or "?"
  local photographed = capture.photographed[sceneName] or {}
  capture.photographed[sceneName] = photographed
  local isNew = false
  for _, use in ipairs(TranslationUses.listVisibleUses()) do
    if not photographed[use.key] then
      isNew = true
      photographed[use.key] = true
    end
  end
  for _, key in ipairs(drawnKeys) do
    if not photographed[key] then
      isNew = true
      photographed[key] = true
    end
  end
  if isNew or capture.englishSteps[capture.step] then
    capture.shotCount = capture.shotCount + 1
    TranslationUses.shotStep = capture.step
    capture.bot:takeShot(string.format("%s/%04d-%s", capture.directory, capture.shotCount, sceneName))
  end
end

-- Returns whether the row opens one of the mission sets inside the set the puzzle menu shows: where each set is a menu of its own,
-- every row opening a menu but the Options
---@param scene table the PuzzleMenuScene, or a menu of it
---@param row table a row the menu shows, as getRowsHolder lists them
---@return boolean
local function doesRowOpenPuzzleSet(scene, row)
  if not scene.menuScreen then
    return row.opens ~= nil and row.title ~= loc("mm_options")
  end
  local level = scene.menuScreen:getCurrentLevel()
  local puzzleSet = scene.rootPuzzleSet:getPuzzleSetFromIndices(level.puzzleSetIndices or {})
  for _, childSet in ipairs(puzzleSet.puzzleSets) do
    if childSet.localizedSetName == row.title then
      return true
    end
  end
  return false
end

-- Returns whether opening the row only opens a scene, a folder of the replay browser or a mission set, which the walk may do
---@param scene table
---@param row table a row the menu shows, as getRowsHolder lists them
---@return boolean
local function isSafeToOpen(scene, row)
  if not (row.open or row.opens) then
    return false
  elseif SCENE_ROWS[row.title] then
    return true
  elseif sceneNames.getName(scene) == "ReplayBrowserScene" then
    return row.icon == "replays" and row.replay == nil and row.path == nil
  elseif sceneNames.getName(scene) == "PuzzleMenuScene" then
    return doesRowOpenPuzzleSet(scene, row)
  end
  -- About's guides share the tabs' titles and open a link, so only Settings > Mods' rows count
  if menus.getShownMenuTitle(scene) == "menu_mods" then
    for _, tab in ipairs(ModManagementScene.TABS) do
      if row.title == tab.title then
        return true
      end
    end
  end
  return false
end

local walkScene

-- Leaves scenes with player 1's back key, or escape where that does nothing, until the scene is on top again
---@param capture TranslationCapture
---@param scene table
local function returnToScene(capture, scene)
  for attempt = 1, 10 do
    if gameState.getTopScene() == scene then
      return
    end
    capture.bot:tap(attempt % 2 == 1 and menus.PLAYER_KEYS[1].back or "escape", 30)
  end
  capture.bot:fail("could not get back to " .. tostring(sceneNames.getName(scene)) .. " from "
                   .. tostring(sceneNames.getName(gameState.getTopScene())))
end

-- the scenes whose card shows each choice an open picker list highlights, as Training shows each garbage pattern
local SCENES_PREVIEWING_CHOICES = {TrainingMenuScene = true}

-- Highlights a choice of an open picker as a press does, on an older checkout through its popup, which holds the choices itself
---@param picker table a PopupPicker
---@param choice integer
local function highlightChoice(picker, choice)
  local list = picker.popup.list
  if list then
    list:highlight(choice)
    picker:reportHighlight()
  else
    picker.popup:highlight(choice)
  end
end

-- Opens the list of each picker among the menu's rows and photographs it, and on a scene whose card shows the highlighted choice,
-- highlights each choice in turn without picking it
---@param capture TranslationCapture
---@param scene table
local function shootPickerLists(capture, scene)
  local menu = menus.getRowsHolder(scene).menu
  for index, item in ipairs(menu.menuItems) do
    local picker = item.picker
    if picker and picker.open and #picker.choiceTexts > 1 then
      menu:setSelectedIndex(index)
      picker:open(InputSource.anyPlayer)
      capture.bot:wait(ROW_FRAMES)
      shootIfNew(capture)
      if SCENES_PREVIEWING_CHOICES[sceneNames.getName(gameState.getTopScene())] then
        for choice = 1, #picker.choiceTexts do
          highlightChoice(picker, choice)
          capture.bot:wait(ROW_FRAMES)
          shootIfNew(capture)
        end
      end
      picker:close()
      capture.bot:wait(ROW_FRAMES)
    end
  end
end

local walkMenu

-- Returns whether the row opens a menu rather than a scene: the level it is marked with on an older checkout, or a menu scene of
-- the main menu, of a scene whose rows open only menus, or the Options of a mission set
---@param scene table
---@param row table a row the menu shows, as getRowsHolder lists them
---@return boolean
local function doesRowOpenMenu(scene, row)
  if row.level then
    return true
  elseif not row.opens then
    return false
  end
  local sceneName = sceneNames.getName(scene)
  return (sceneName == "MainMenuScene" and MAIN_MENU_ROWS_OPENING_MENUS[row.title] == true) or SCENES_OPENING_ONLY_MENUS[sceneName]
      or (sceneName == "PuzzleMenuScene" and row.title == loc("mm_options"))
end

-- Returns whether the walk goes into the row's menu: one not walked yet on the scene, as each mission set's options are the same
---@param capture TranslationCapture
---@param scene table
---@param row table a row the menu shows, as getRowsHolder lists them
---@return boolean
local function isNewLevel(capture, scene, row)
  local name = tostring(sceneNames.getName(scene)) .. "/" .. tostring(row.level and row.level.title or row.title)
  if capture.walkedLevels[name] then
    return false
  end
  capture.walkedLevels[name] = true
  return true
end

-- Selects and photographs each of the menu's rows, then goes into each one that opens a menu or a scene the walk may open
---@param capture TranslationCapture
---@param scene table
---@param depth integer
local function walkRows(capture, scene, depth)
  local menuScreen = scene.menuScreen
  -- the menu's rows, which are the menu's again after the walk backs out of the menus its rows open
  local rowsHolder = menus.getRowsHolder(scene)
  for index = 1, #rowsHolder.shownRows do
    rowsHolder.menu:setSelectedIndex(index)
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end
  shootPickerLists(capture, scene)
  if depth >= DEEPEST_LEVEL then
    return
  end
  local index = 1
  while index <= #rowsHolder.shownRows do
    local row = rowsHolder.shownRows[index]
    local levelCount = menuScreen and #menuScreen.levels
    if (doesRowOpenMenu(scene, row) and isNewLevel(capture, scene, row)) or isSafeToOpen(scene, row) then
      rowsHolder.menu:setSelectedIndex(index)
      rowsHolder:openRow(row)
      capture.bot:wait(LEVEL_FRAMES)
      -- a menu of a scene of its own is walked as the scene it is, an older checkout's level of a menu screen on its scene
      if gameState.getTopScene() ~= scene then
        walkScene(capture, gameState.getTopScene(), depth + 1)
        returnToScene(capture, scene)
      elseif menuScreen and #menuScreen.levels > levelCount then
        walkMenu(capture, scene, depth + 1)
        menuScreen:back()
        capture.bot:wait(LEVEL_FRAMES)
      end
    end
    index = index + 1
  end
end

-- Walks the menu the scene shows: each of its tabs' rows, or its rows
---@param capture TranslationCapture
---@param scene table
---@param depth integer
function walkMenu(capture, scene, depth)
  local tabs = getShownTabs(scene)
  if tabs then
    for index = 1, #tabs do
      pickTab(scene, index)
      capture.bot:wait(LEVEL_FRAMES)
      walkRows(capture, scene, depth)
    end
  else
    walkRows(capture, scene, depth)
  end
end

-- Claims a keyboard for each of the scene's players if it asks for devices, photographing it asking
---@param capture TranslationCapture
---@param scene table
local function claimDevicesIfAsked(capture, scene)
  if capture.bot:getState().overlayActive then
    shootIfNew(capture)
    local keys = {menus.PLAYER_KEYS[1].swap}
    if sceneNames.getName(scene) == "CharacterSelect2pScene" then
      keys[2] = menus.PLAYER_KEYS[2].swap
    end
    menus.claimDevices(capture.bot, keys)
    capture.bot:wait(SCENE_FRAMES)
  end
end

-- Photographs the scene, walking its menu where it shows rows, claiming a device first where it asks for one
---@param capture TranslationCapture
---@param scene table
---@param depth integer
function walkScene(capture, scene, depth)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  claimDevicesIfAsked(capture, scene)
  shootIfNew(capture)
  local rowsHolder = menus.findRowsHolder(scene)
  if rowsHolder and rowsHolder.menu then
    walkMenu(capture, scene, depth)
  end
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

-- Switches the game back to the capture's language when something showed another, as the language list does on selecting a row
---@param capture TranslationCapture
---@param what string what ran, for the log
local function keepLanguage(capture, what)
  local shownLanguage = Localization.codes[Localization.lang_index]
  if shownLanguage ~= capture.language then
    capture.bot:log(what .. " left the game in " .. tostring(shownLanguage) .. ", switching back to " .. capture.language)
    setLanguage(capture.language)
    capture.bot:wait(SCENE_FRAMES)
  end
end

-- Shows the first-run scene over the main menu, walks its rows without opening them and takes it away
---@param capture TranslationCapture
---@param scene table
local function walkFirstRunScene(capture, scene)
  GAME.navigationStack:push(scene)
  capture.bot:waitForScene(assert(sceneNames.getName(scene), "a first-run scene has no name"), menus.SCENE_FRAMES)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  local rowsHolder = menus.getRowsHolder(scene)
  for index = 1, #rowsHolder.shownRows do
    rowsHolder.menu:setSelectedIndex(index)
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end
  GAME.navigationStack:pop()
  capture.bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
  -- the language list shows each language as its row is selected
  keepLanguage(capture, scene.name)
end

-- Walks the first-run scenes
---@param capture TranslationCapture
local function walkFirstRunScenes(capture)
  walkFirstRunScene(capture, LanguageSelectSetupScene())
  walkFirstRunScene(capture, DiscordCommunitySetupScene())
  walkFirstRunScene(capture, RendererFallbackSetupScene({rendererName = "OpenGL"}))
end

-- Selects and photographs each row of the menu that takes input: the lobby's open tab, or the open player's challenges
---@param capture TranslationCapture
local function shootLobbyRows(capture)
  local menu = menus.getShownRows(gameState.getTopScene())
  for row = 1, #menu.menuItems do
    menu:setSelectedIndex(row)
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end
end

-- Selects and photographs each row of the lobby's tab, waiting first for what the tab asks the server for
---@param capture TranslationCapture
---@param lobby Scene
---@param index integer the tab's index
---@param frames integer how long the tab takes to settle
local function walkLobbyTab(capture, lobby, index, frames)
  pickTab(lobby, index)
  -- before what the tab asked the server for came, as the leaderboard says it is loading
  shootIfNew(capture)
  capture.bot:wait(frames)
  shootIfNew(capture)
  shootLobbyRows(capture)
end

-- the most frames a transition takes, as the message a failed login leaves with shows for 5 seconds
local TRANSITION_GONE_FRAMES = 60 * 8

-- Waits until no transition between scenes runs, so a message it shows is not in the shots that follow
---@param bot table
local function waitForTransitionGone(bot)
  if not bot:waitForState(function()
    return GAME.navigationStack.transition == nil
  end, TRANSITION_GONE_FRAMES) then
    bot:fail("a transition was still running after " .. TRANSITION_GONE_FRAMES .. " frames")
  end
end

-- Hands the lobby made up players beside the capture's, one challenging it and one it challenged, rooms in character select,
-- playing and paused, pings of which one makes rollback likely, and a leaderboard with its own line, as a busy server would,
-- and photographs the players, the challenging player's modes and the leaderboard
---@param capture TranslationCapture
local function shootCrowdedLobby(capture)
  local bot = capture.bot
  local lobby = gameState.getTopScene()
  local ownId, ownName = GAME.localPlayer.publicId, config.name
  pickTab(lobby, onlineLobby.TABS.players)
  serverMessages.receive(serverMessages.buildCrowdedLobby(ownId, ownName))
  serverMessages.receive(serverMessages.buildIncomingChallenge(ownId, ownName))
  bot:wait(ROW_FRAMES)
  -- a challenge of the capture's own is kept by the client as challengePlayerById keeps it, without asking the server for a
  -- player it doesn't have
  local lobbyData = GAME.netClient.lobbyDataV2
  lobbyData.outgoingChallenges[serverMessages.PLAYERS[2].publicPlayerID] = {[GameModes.IDs.TWO_PLAYER_VS] = true}
  GAME.netClient:emitSignal("lobbyStateV2Update", lobbyData)
  bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  shootLobbyRows(capture)
  onlineLobby.showChallenges(serverMessages.PLAYERS[1].publicPlayerID)
  bot:wait(LEVEL_FRAMES)
  shootLobbyRows(capture)
  onlineLobby.closeChallenges()
  bot:wait(LEVEL_FRAMES)
  -- the leaderboard the tab asks the server for comes first, so it doesn't replace the made up one
  onlineLobby.forgetLeaderboard()
  pickTab(lobby, onlineLobby.TABS.leaderboard)
  if not bot:waitForState(function()
    return onlineLobby.findLeaderboard() ~= nil
  end, LEADERBOARD_FRAMES) then
    bot:fail("the server never sent the leaderboard")
  end
  GAME.netClient:emitSignal("leaderboardUpdate", serverMessages.buildLeaderboard(ownId, ownName))
  bot:wait(LEVEL_FRAMES)
  shootLobbyRows(capture)
end

-- Watches the first made up room, in character select, as the server grants it, photographs it with its players' pings and
-- once the server makes it ranked, and goes back to the lobby without telling the server, which never put the capture in it
---@param capture TranslationCapture
local function shootWatchedRoom(capture)
  local bot = capture.bot
  local lobby = gameState.getTopScene()
  serverMessages.receive(serverMessages.buildWatchGrant())
  bot:waitForScene("CharacterSelect2pScene", menus.SCENE_FRAMES)
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  serverMessages.receive(serverMessages.buildFirstRoomRanked())
  bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  local room = GAME.netClient.room
  GAME.netClient.room = nil
  GAME.netClient:setState(NetClient.STATES.ONLINE)
  menus.popToScene(LobbyScene)
  bot:waitForScene("LobbyScene", menus.SCENE_FRAMES)
  if room then
    room:shutdown()
  end
  returnToScene(capture, lobby)
end

-- the length of the made up names' numbers, so a name stays within the 16 characters a name may have
local NAME_NUMBER_DIGITS = 6

-- Opens Online for the server's port with the name, waits for the login to end, photographs how it ended, the welcome over the
-- players or the reason the lobby closed with, and leaves
---@param capture TranslationCapture
---@param server string
---@param port integer?
---@param name string
local function shootLoginOutcome(capture, server, port, name)
  local bot = capture.bot
  config.name = name
  local finished = false
  local waiter = {}
  GAME.netClient:connectSignal("loginFinished", waiter, function()
    finished = true
  end)
  GAME.navigationStack:push(LobbyScene({serverIp = server, serverPort = port}))
  local ended = bot:waitForState(function()
    return finished
  end, LOGIN_FRAMES)
  GAME.netClient:disconnectSignal("loginFinished", waiter)
  if not ended then
    bot:fail("the login to " .. server .. ":" .. tostring(port) .. " never ended")
  end
  -- a login that failed closes the lobby with a message saying why; one that went through shows its welcome once the lobby
  -- runs, after the transition it opened with
  local loggedIn = GAME.netClient.state ~= NetClient.STATES.OFFLINE
  if loggedIn then
    waitForTransitionGone(bot)
  end
  bot:wait(ROW_FRAMES)
  shootIfNew(capture)
  if loggedIn then
    returnToScene(capture, capture.mainMenu)
  end
  waitForTransitionGone(bot)
end

-- Returns a port of this machine that nothing listens on
---@return integer
local function findClosedPort()
  local listener = assert(socket.bind("127.0.0.1", 0))
  local _, port = listener:getsockname()
  listener:close()
  return tonumber(port) --[[@as integer]]
end

-- Runs the function with the server's user id put aside, so its logins make a new player with a made up name, and puts the user
-- id back after, so the profile keeps logging in as its own player
---@param server string
---@param run fun(number: string) given the number the made up names end in
local function runAsMadeUpPlayer(server, run)
  local userIdPath = "servers/" .. server .. "/user_id.txt"
  local userId = love.filesystem.read(userIdPath)
  love.filesystem.remove(userIdPath)
  local number = string.format("%0" .. NAME_NUMBER_DIGITS .. "d", os.time() % 10 ^ NAME_NUMBER_DIGITS)
  local ok, failure = pcall(run, number)
  if userId then
    love.filesystem.write(userIdPath, userId)
  else
    love.filesystem.remove(userIdPath)
  end
  if not ok then
    error(failure, 0)
  end
end

-- Photographs each way logging in to Online ends but the welcome back the walk shows: no server at the port, a server that never
-- answers, a version the server refuses, a name it refuses, a new player and a player changing their name. The new player is
-- made with a user id of its own, put back by the capture's own afterwards.
---@param capture TranslationCapture
---@param server string
local function shootLoginOutcomes(capture, server)
  local name = config.name
  shootLoginOutcome(capture, "127.0.0.1", findClosedPort(), "Translator")
  local silentServer = assert(socket.bind("127.0.0.1", 0))
  local _, silentPort = silentServer:getsockname()
  local ok, failure = pcall(shootLoginOutcome, capture, "127.0.0.1", tonumber(silentPort), "Translator")
  silentServer:close()
  if not ok then
    error(failure, 0)
  end
  local networkVersion = NetworkProtocol.NETWORK_VERSION
  NetworkProtocol.NETWORK_VERSION = "000"
  ok, failure = pcall(shootLoginOutcome, capture, server, nil, "Translator")
  NetworkProtocol.NETWORK_VERSION = networkVersion
  if not ok then
    error(failure, 0)
  end
  shootLoginOutcome(capture, server, nil, "anonymous")
  ok, failure = pcall(runAsMadeUpPlayer, server, function(number)
    shootLoginOutcome(capture, server, nil, "Newcomer" .. number)
    shootLoginOutcome(capture, server, nil, "Renamed" .. number)
  end)
  config.name = name
  if not ok then
    error(failure, 0)
  end
end

-- Logs in to the server as the player, photographs the welcome, walks Online's tabs and rows without opening them, the
-- leaderboard once it came and the players' note once the welcome is over, then the lobby of a busy server and a room watched,
-- and leaves
---@param capture TranslationCapture
---@param server string
---@param playerName string
local function walkLobby(capture, server, playerName)
  local bot = capture.bot
  config.name = playerName
  GAME.navigationStack:push(LobbyScene({serverIp = server}))
  bot:waitForScene("LobbyScene", menus.SCENE_FRAMES)
  bot:wait(3)
  shootIfNew(capture)
  local loggedIn = bot:waitForState(function()
    return GAME.netClient.state ~= NetClient.STATES.LOGIN and GAME.netClient.state ~= NetClient.STATES.OFFLINE
  end, 60 * 15)
  if not loggedIn then
    bot:log("Online: never logged in to " .. server .. ", only the login screen is photographed")
  elseif not onlineLobby.hasTabs() then
    bot:wait(LEVEL_FRAMES)
    shootIfNew(capture)
    bot:log("Online: the older lobby has no tabs to walk, only the lobby as it opens is photographed")
  else
    bot:wait(LEVEL_FRAMES)
    shootIfNew(capture)
    local lobby = gameState.getTopScene()
    walkLobbyTab(capture, lobby, onlineLobby.TABS.singlePlayer, LEVEL_FRAMES)
    walkLobbyTab(capture, lobby, onlineLobby.TABS.leaderboard, LEADERBOARD_FRAMES)
    bot:wait(WELCOME_FRAMES)
    walkLobbyTab(capture, lobby, onlineLobby.TABS.players, LEVEL_FRAMES)
    local restorePings = serverMessages.keepMadeUpPings(GAME.localPlayer.publicId)
    local ok, failure = pcall(function()
      shootCrowdedLobby(capture)
      shootWatchedRoom(capture)
    end)
    restorePings()
    if not ok then
      error(failure, 0)
    end
  end
  returnToScene(capture, capture.mainMenu)
end

-- Walks Online as a player of the capture's own, made on the server first, so it is welcomed back whichever profile captures:
-- the server refuses a name another profile's player has
---@param capture TranslationCapture
---@param server string
local function walkOnline(capture, server)
  local name = config.name
  local ok, failure = pcall(runAsMadeUpPlayer, server, function(number)
    shootLoginOutcome(capture, server, nil, "Translator" .. number)
    walkLobby(capture, server, "Translator" .. number)
  end)
  config.name = name
  if not ok then
    error(failure, 0)
  end
end

-- the most frames a notification takes to slide in, show and slide out
local NOTIFICATION_GONE_FRAMES = 600

-- Waits until no notification is shown or waiting, so it is not in the shots that follow
---@param bot table
local function waitForNotificationsGone(bot)
  local center = GAME.notificationCenter
  for _ = 1, NOTIFICATION_GONE_FRAMES do
    if #center.notifications == 0 and #center.waiting == 0 then
      return
    end
    bot:wait(1)
  end
  bot:fail("a notification was still shown after " .. NOTIFICATION_GONE_FRAMES .. " frames")
end

-- Copies the stacks of the game on screen as Ctrl+C does and photographs the notification it shows, putting the clipboard back
---@param capture TranslationCapture
local function shootStackCopied(capture)
  local bot = capture.bot
  local clipboard = love.system.getClipboardText()
  -- held as verify/notifications holds it, which the shortcut takes
  bot:sendKeyDown("lctrl")
  bot:wait(2)
  bot:tap("c", 2)
  bot:sendKeyUp("lctrl")
  bot:wait(2)
  love.system.setClipboardText(clipboard or "")
  bot:wait(30)
  shootIfNew(capture)
  waitForNotificationsGone(bot)
end

-- Takes a screenshot as F2 does and photographs the notification it shows, deleting the screenshot it saved after
---@param capture TranslationCapture
local function shootScreenshotSaved(capture)
  local before = {}
  for _, file in ipairs(love.filesystem.getDirectoryItems("screenshots")) do
    before[file] = true
  end
  capture.bot:tap("f2", 30)
  shootIfNew(capture)
  waitForNotificationsGone(capture.bot)
  for _, file in ipairs(love.filesystem.getDirectoryItems("screenshots")) do
    if not before[file] then
      love.filesystem.remove("screenshots/" .. file)
    end
  end
end

-- Shows each difficulty of the classic style on the setup scene's player and photographs it, putting the player's style back
---@param capture TranslationCapture
---@param getPreset fun(difficulty: integer): table the mode's classic level data for a difficulty
local function shootClassicDifficulties(capture, getPreset)
  local player = gameState.getTopScene().battleRoom.players[1]
  local levelData, difficulty = player.settings.levelData, player.settings.difficulty
  for classicDifficulty = 1, DIFFICULTY_COUNT do
    player:setDifficulty(classicDifficulty)
    player:setLevelData(getPreset(classicDifficulty))
    capture.bot:wait(LEVEL_FRAMES)
    shootIfNew(capture)
  end
  player:setDifficulty(difficulty)
  player:setLevelData(levelData)
  capture.bot:wait(LEVEL_FRAMES)
end

-- Opens the mode's setup from the main menu, claiming a keyboard if it asks, and shows each difficulty of its classic style
---@param capture TranslationCapture
---@param entry string the mode's old main menu entry
---@param sceneName string
---@param getPreset fun(difficulty: integer): table
local function openSetupInClassicStyle(capture, entry, sceneName, getPreset)
  menus.openMainMenuEntry(capture.bot, entry, sceneName)
  capture.bot:wait(SCENE_FRAMES)
  claimDevicesIfAsked(capture, gameState.getTopScene())
  shootClassicDifficulties(capture, getPreset)
end

-- Returns where the window's mouse is over the middle of the stack's bottom left panel, as the debug info's panel details need
---@param stack PlayerStack
---@return number x
---@return number y
local function getFirstPanelMousePosition(stack)
  local panelSize = 16 * stack.gfxScale
  local canvasX = stack.panelOriginX * stack.gfxScale + panelSize / 2
  local canvasY = (stack.panelOriginY + 10 * 16 + stack.engine.displacement) * stack.gfxScale + panelSize / 2
  local width, height = GAME.globalCanvas:getDimensions()
  return (canvasX - width / 2) * GAME.canvasXScale + GAME.canvasX, (canvasY - height / 2) * GAME.canvasYScale + GAME.canvasY
end

-- Turns on the stack debug info Settings > Debug offers, with the mouse over a panel for its details, photographs the game and
-- turns it off
---@param capture TranslationCapture
local function shootStackDebugInfo(capture)
  local stack = gameState.getBattleRoom().match.stacks[1]
  local getPosition = love.mouse.getPosition
  love.mouse.getPosition = function()
    return getFirstPanelMousePosition(stack)
  end
  DebugSettings.set("showStackDebugInfo", true)
  local ok, failure = pcall(function()
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end)
  DebugSettings.set("showStackDebugInfo", false)
  love.mouse.getPosition = getPosition
  if not ok then
    error(failure, 0)
  end
end

-- Plays an Endless game in the classic style to its end, photographing it running, paused, copying its stacks and over, and leaves
---@param capture TranslationCapture
local function shootEndlessGame(capture)
  local bot = capture.bot
  openSetupInClassicStyle(capture, "mm_1_endless", "EndlessMenuScene", LevelPresets.getClassicEndless)
  local player = gameState.getTopScene().battleRoom.players[1]
  local levelData = player.settings.levelData
  player:setLevelData(LevelPresets.getClassicEndless(player.settings.difficulty))
  menus.startMatch(bot, "EndlessMenuScene", "EndlessGameScene")
  bot:wait(240)
  shootIfNew(capture)
  shootStackDebugInfo(capture)
  shootStackCopied(capture)
  bot:tap(menus.PLAYER_KEYS[1].start, 30)
  shootIfNew(capture)
  menus.chooseEntry(bot, "pause_resume", true)
  bot:wait(30)
  menus.raiseToTopOut(bot, {menus.PLAYER_KEYS[1].raise})
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  menus.dismissResult(bot, nil, "EndlessMenuScene")
  player:setLevelData(levelData)
  menus.leaveSetup(bot, "EndlessMenuScene")
end

-- Starts an Endless game as a touch player in the portrait game a phone plays it in, with a raise button, photographs it and
-- leaves it, putting the player's input method and the canvas back. The battle room is handed the portrait game for this match
-- in place of asking the system whether it is a phone, which would also turn the window.
---@param capture TranslationCapture
local function shootPortraitGame(capture)
  local bot = capture.bot
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  bot:wait(SCENE_FRAMES)
  claimDevicesIfAsked(capture, gameState.getTopScene())
  local battleRoom = gameState.getTopScene().battleRoom
  local player = battleRoom.players[1]
  local inputMethod = player.settings.inputMethod
  battleRoom.createScene = function(room, sceneParams)
    player:setInputMethod("touch")
    return PortraitGameScene(sceneParams)
  end
  local ok, failure = pcall(function()
    menus.startMatch(bot, "EndlessMenuScene", "PortraitGameScene")
    bot:wait(240)
    shootIfNew(capture)
    menus.abortMatch(bot, "EndlessMenuScene")
  end)
  battleRoom.createScene = nil
  player:setInputMethod(inputMethod)
  if GAME.globalCanvas:getWidth() ~= consts.CANVAS_WIDTH then
    GAME:setCanvasSize(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT)
  end
  if not ok then
    error(failure, 0)
  end
  menus.leaveSetup(bot, "EndlessMenuScene")
end

-- Shows Time Attack's classic difficulties and leaves
---@param capture TranslationCapture
local function shootTimeAttackSetup(capture)
  openSetupInClassicStyle(capture, "mm_1_time", "TimeAttackMenuScene", LevelPresets.getClassic)
  menus.leaveSetup(capture.bot, "TimeAttackMenuScene")
end

-- the names the server would list as watching a game
local SPECTATOR_NAMES = {"Rattles", "Esme"}

-- Lists players watching the game as the server's spectator update does, photographs it and takes them away
---@param capture TranslationCapture
local function shootSpectators(capture)
  local battleRoom = gameState.getBattleRoom()
  battleRoom:setSpectatorList(SPECTATOR_NAMES)
  local ok, failure = pcall(function()
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end)
  battleRoom:setSpectatorList({})
  if not ok then
    error(failure, 0)
  end
end

-- Plays a local two player match on two keyboards to its result with the players raising, and photographs the result
---@param capture TranslationCapture
---@param raiseKeys string[] the raise keys held until the match ends
---@param showsSpectators boolean? whether the match is photographed with players watching it too
local function playLocalVersusMatch(capture, raiseKeys, showsSpectators)
  menus.readyPlayers(capture.bot, 2, "GameBaseScene")
  capture.bot:wait(240)
  shootIfNew(capture)
  if showsSpectators then
    shootSpectators(capture)
  end
  menus.raiseToTopOut(capture.bot, raiseKeys)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  menus.dismissResult(capture.bot, nil, "CharacterSelect2pScene")
end

-- Starts a local two player match and has the net client take it for an online one the server aborts for the other player's
-- unstable connection, photographs the message it goes back to character select with, and puts the net client back offline
---@param capture TranslationCapture
local function shootUnstableAbort(capture)
  local bot = capture.bot
  menus.readyPlayers(bot, 2, "GameBaseScene")
  bot:wait(240)
  local netClient = GAME.netClient
  netClient.room = GAME.battleRoom
  netClient:setState(NetClient.STATES.INGAME)
  local ok, failure = pcall(serverMessages.handleIn, NetClient.STATES.INGAME, "gameAbort", serverMessages.buildUnstableAbort())
  netClient.room = nil
  netClient:setState(NetClient.STATES.OFFLINE)
  if not ok then
    error(failure, 0)
  end
  bot:wait(ROW_FRAMES)
  shootIfNew(capture)
  waitForTransitionGone(bot)
  bot:waitForScene("CharacterSelect2pScene", menus.SCENE_FRAMES)
end

-- Plays two local two player matches on two keyboards, photographing the setup, a match and the results that ask both to hold a
-- button: both raising, which the identical stacks end in a draw, then only player 1, which player 2 wins. Then a third the
-- server aborts. Leaves after.
---@param capture TranslationCapture
local function shootLocalVersus(capture)
  local bot = capture.bot
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2pScene", 60)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap, menus.PLAYER_KEYS[2].swap})
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  playLocalVersusMatch(capture, {menus.PLAYER_KEYS[1].raise, menus.PLAYER_KEYS[2].raise}, true)
  playLocalVersusMatch(capture, {menus.PLAYER_KEYS[1].raise})
  shootUnstableAbort(capture)
  menus.leaveSetup(bot, "CharacterSelect2pScene")
end

-- Returns what kind of goal box and help the puzzle shows: its type, whether it limits swaps, its kinds of goal with whether a size
-- repeats, and whether it has a solution
---@param puzzle Puzzle
---@return string
local function describePuzzleKind(puzzle)
  local kinds, sizes = {}, {}
  for _, goal in ipairs(puzzle.goals or {}) do
    local size = goal.kind .. tostring(goal.size)
    kinds[#kinds + 1] = goal.kind .. (sizes[size] and "+" or "")
    sizes[size] = true
  end
  table.sort(kinds)
  return table.concat({tostring(puzzle.puzzleType), tostring((puzzle.moves or 0) > 0), table.concat(kinds, ","),
                       tostring(puzzle.solution ~= nil)}, ":")
end

-- Returns the first puzzle of each kind under the set, as the path to its set and its index
---@param puzzleSet PuzzleSet
---@param indices integer[] the path to the set
---@param found table<string, boolean> the kinds found already
---@param puzzles {indices: integer[], index: integer}[] the puzzles found already, added to
local function addPuzzleOfEachKind(puzzleSet, indices, found, puzzles)
  for index, puzzle in ipairs(puzzleSet.puzzles) do
    local kind = describePuzzleKind(puzzle)
    if not found[kind] then
      found[kind] = true
      puzzles[#puzzles + 1] = {indices = indices, index = index}
    end
  end
  for index, childSet in ipairs(puzzleSet.puzzleSets) do
    local childIndices = {unpack(indices)}
    childIndices[#childIndices + 1] = index
    addPuzzleOfEachKind(childSet, childIndices, found, puzzles)
  end
end

-- Photographs the puzzle game's help asking whether to show a hint, then showing it, as the hint key does
---@param capture TranslationCapture
local function shootPuzzleHelp(capture)
  local help = gameState.getTopScene().puzzleHelpDisplay
  if help then
    help:transitionToState("show_help")
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
    help:transitionToState("hint_shown")
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end
end

-- Pauses the puzzle game, photographs its pause menu, resumes and leaves it for the puzzle menu
---@param capture TranslationCapture
local function leavePuzzleGame(capture)
  capture.bot:tap(menus.PLAYER_KEYS[1].start, 30)
  shootIfNew(capture)
  menus.chooseEntry(capture.bot, "pause_resume", true)
  capture.bot:wait(30)
  menus.abortMatch(capture.bot, "PuzzleMenuScene")
  capture.bot:wait(LEVEL_FRAMES)
end

-- Plays the puzzle with a recorded solution: loses it, then wins it, photographing both results, and leaves
---@param capture TranslationCapture
---@param keys table the player's keys
local function shootPuzzleResults(capture, keys)
  local bot = capture.bot
  puzzleGames.startPuzzle(bot, SOLVED_SET, SOLVED_PUZZLE)
  for _, swap in ipairs(LOSING_SWAPS) do
    puzzleGames.swapAndSettle(bot, keys, swap[1], swap[2])
  end
  bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 600)
  shootIfNew(capture)
  puzzleGames.goToOfferedPuzzle(bot, keys)
  for _, swap in ipairs(SOLUTION_SWAPS) do
    puzzleGames.swapAndSettle(bot, keys, swap[1], swap[2])
  end
  bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 600)
  shootIfNew(capture)
  puzzleGames.goToOfferedPuzzle(bot, keys)
  leavePuzzleGame(capture)
end

-- Starts a puzzle with a solution as a touch player, who gets a hint button, photographs it and leaves
---@param capture TranslationCapture
---@param puzzle {indices: integer[], index: integer}
local function shootTouchHintButton(capture, puzzle)
  local player = gameState.getTopScene().battleRoom.players[1]
  local inputMethod = player.settings.inputMethod
  player:setInputMethod("touch")
  local ok, failure = pcall(function()
    puzzleGames.startPuzzleAt(capture.bot, puzzle.indices, puzzle.index)
    shootIfNew(capture)
  end)
  player:setInputMethod(inputMethod)
  if not ok then
    error(failure, 0)
  end
  leavePuzzleGame(capture)
end

-- Opens a puzzle in the puzzle editor, photographs it and leaves it without a change, as escape does then, which saves nothing
---@param capture TranslationCapture
---@param puzzle {indices: integer[], index: integer}
local function shootPuzzleEditor(capture, puzzle)
  local menu = gameState.getTopScene()
  menu:openPuzzleEditor(menu.rootPuzzleSet:getPuzzleSetFromIndices(puzzle.indices), puzzle.index, puzzle.indices)
  capture.bot:waitForScene("PuzzleEditorScene", menus.SCENE_FRAMES)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  gameState.getTopScene():exitEditor()
  capture.bot:waitForScene("PuzzleMenuScene", menus.SCENE_FRAMES)
end

-- Plays the first puzzle of each kind of goal box and help, photographing its goals and its help, then a puzzle lost and won, the
-- hint button a touch player gets and the puzzle editor, and leaves the missions
---@param capture TranslationCapture
local function playPuzzleGames(capture)
  local bot = capture.bot
  config.puzzle_level = SOLUTION_LEVEL
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  bot:wait(SCENE_FRAMES)
  claimDevicesIfAsked(capture, gameState.getTopScene())
  local keys = menus.PLAYER_KEYS[menus.getClaimedKeyboardIndex(bot)]
  local puzzles = {}
  addPuzzleOfEachKind(gameState.getTopScene().rootPuzzleSet, {}, {}, puzzles)
  bot:log(#puzzles .. " kinds of puzzle")
  -- the first moves puzzle and the first other puzzle with a solution, whose touch players' hint buttons differ
  local touchHintPuzzles = {}
  local rootPuzzleSet = gameState.getTopScene().rootPuzzleSet
  for _, puzzle in ipairs(puzzles) do
    local played = rootPuzzleSet:getPuzzleSetFromIndices(puzzle.indices).puzzles[puzzle.index]
    bot:log("puzzle kind " .. describePuzzleKind(played))
    puzzleGames.startPuzzleAt(bot, puzzle.indices, puzzle.index)
    shootIfNew(capture)
    shootPuzzleHelp(capture)
    local isMoves = played.puzzleType == "moves"
    if played.solution and not touchHintPuzzles[isMoves] then
      touchHintPuzzles[isMoves] = puzzle
    end
    leavePuzzleGame(capture)
  end
  shootPuzzleResults(capture, keys)
  for _, isMoves in ipairs({true, false}) do
    if touchHintPuzzles[isMoves] then
      shootTouchHintButton(capture, touchHintPuzzles[isMoves])
    end
  end
  -- last, as leaving the editor takes the player's keyboard away
  shootPuzzleEditor(capture, puzzles[1])
  returnToScene(capture, capture.mainMenu)
end

-- Plays the missions' puzzles as playPuzzleGames does with the staged puzzles of the goals no mission has among them, which are
-- taken away again after
---@param capture TranslationCapture
local function shootPuzzleGames(capture)
  stagedFiles.writePuzzles()
  local ok, failure = pcall(playPuzzleGames, capture)
  stagedFiles.removePuzzles()
  if not ok then
    error(failure, 0)
  end
end

-- Starts a new run of the second challenge, wins its first stage and leaves, then walks the challenge menu showing the run in
-- progress, its records, Continue and the warning before a new game throws it away. The caller puts the runs back.
---@param capture TranslationCapture
local function shootChallengeRunInProgress(capture)
  local bot = capture.bot
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  challengeRuns.pickDifficulty(bot, 2)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  claimDevicesIfAsked(capture, gameState.getTopScene())
  challengeRuns.winStage(gameState.getBattleRoom())
  menus.leaveSetup(bot, "CharacterSelectChallengeScene")
  capture.mainMenu = gameState.getOwningScene(gameState.getTopScene())
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  -- the difficulties' menus were walked before the run started
  capture.walkedLevels = {}
  walkScene(capture, gameState.getTopScene(), 1)
end

-- Starts a new run of the easiest challenge, photographs its setup and first stage, its pause menu's warning before leaving, wins
-- every stage to the recap and photographs it, then the challenge menu with the challenge cleared. The caller puts the runs back.
---@param capture TranslationCapture
local function shootChallenge(capture)
  local bot = capture.bot
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  challengeRuns.pickDifficulty(bot, 1)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  claimDevicesIfAsked(capture, gameState.getTopScene())
  shootIfNew(capture)
  challengeRuns.winToLastStage(gameState.getBattleRoom())
  menus.readyPlayers(bot, 1, "Game1pChallengeScene")
  bot:wait(240)
  shootIfNew(capture)
  bot:tap(menus.PLAYER_KEYS[1].start, 30)
  menus.chooseEntry(bot, "leave", true)
  bot:wait(ROW_FRAMES)
  shootIfNew(capture)
  menus.chooseEntry(bot, "back", true)
  menus.chooseEntry(bot, "pause_resume", true)
  challengeRuns.defeatOpponent(bot)
  bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 600)
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  bot:wait(menus.RESULT_LOCK_FRAMES)
  bot:tap(menus.PLAYER_KEYS[1].swap, 10)
  bot:waitForScene("ChallengeModeRecapScene", menus.SCENE_FRAMES)
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  bot:wait(140)
  bot:tap(menus.PLAYER_KEYS[1].swap, 10)
  bot:waitForScene("MainMenuScene", 120)
  bot:wait(30)
  capture.mainMenu = gameState.getOwningScene(gameState.getTopScene())
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  challengeRuns.pickDifficulty(bot, 1)
  bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  challengeRuns.openPickedDifficulty(bot)
  bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  returnToScene(capture, capture.mainMenu)
  shootChallengeRunInProgress(capture)
end

-- Returns the index of the row with the title among the rows the scene shows, failing when there is none
---@param capture TranslationCapture
---@param scene table
---@param title string
---@return integer
local function findRowIndex(capture, scene, title)
  for index, row in ipairs(menus.getRowsHolder(scene).shownRows) do
    if row.title == title then
      return index
    end
  end
  capture.bot:fail("no row " .. title .. " in " .. tostring(menus.getShownMenuTitle(scene)))
  return 1
end

-- Opens local Versus with no input device set up, as a player whose keys are all unbound would, and photographs the message it
-- goes back with. The configurations are hidden only while Versus opens.
---@param capture TranslationCapture
local function shootTooFewDevices(capture)
  local bot = capture.bot
  menus.goBackToHome(bot)
  menus.openRows(bot, {"menu_multiplayer"})
  local multiplayer = gameState.getTopScene()
  local rowsHolder = menus.getRowsHolder(multiplayer)
  local index = findRowIndex(capture, multiplayer, "menu_versus")
  rowsHolder.menu:setSelectedIndex(index)
  local configurations = GAME.input.inputConfigurations
  GAME.input.inputConfigurations = {}
  local ok, failure = pcall(rowsHolder.openRow, rowsHolder, rowsHolder.shownRows[index])
  GAME.input.inputConfigurations = configurations
  if not ok then
    error(failure, 0)
  end
  bot:wait(ROW_FRAMES)
  shootIfNew(capture)
  waitForTransitionGone(bot)
end

-- Picks the other renderer in Settings > Graphics, photographs the warning it asks first and answers Back, which keeps the renderer
---@param capture TranslationCapture
local function shootRendererWarning(capture)
  local graphics = gameState.getTopScene()
  local menu = menus.getRowsHolder(graphics).menu
  local index = findRowIndex(capture, graphics, "op_renderer")
  menu:setSelectedIndex(index)
  local picker = menu.menuItems[index].picker
  local renderer = config.renderer
  local other = picker.values[1] == renderer and picker.values[2] or picker.values[1]
  picker.onChange(picker, other)
  capture.bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  capture.bot:tapBack(20)
  if config.renderer ~= renderer then
    capture.bot:fail("the renderer's warning changed the renderer to " .. tostring(config.renderer))
  end
end

-- Picks the fixed scale in Settings > Graphics, photographs the slider row it shows and picks the scale type back
---@param capture TranslationCapture
local function shootFixedScale(capture)
  local graphics = gameState.getTopScene()
  local menu = menus.getRowsHolder(graphics).menu
  local index = findRowIndex(capture, graphics, "op_scale")
  local picker = menu.menuItems[index].picker
  local scaleType = config.gameScaleType
  if scaleType ~= "fixed" then
    picker.onChange(picker, "fixed")
    capture.bot:wait(LEVEL_FRAMES)
    menu:setSelectedIndex(findRowIndex(capture, graphics, "op_scale_fixed_value"))
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
    picker = menu.menuItems[findRowIndex(capture, graphics, "op_scale")].picker
    picker.onChange(picker, scaleType)
    capture.bot:wait(LEVEL_FRAMES)
  end
end

-- Photographs the input configuration on an empty configuration, with the note a newly configured controller gets, and with the
-- key rows scrolled to their end, changing no binding
---@param capture TranslationCapture
local function shootInputConfiguration(capture)
  menus.openInputConfiguration(capture.bot)
  capture.bot:waitForScene("InputConfigMenuScene", 60)
  local scene = gameState.getTopScene()
  local configIndex = scene.configIndex
  for _, choice in ipairs(scene.configurationChoices) do
    local configuration = GAME.input.inputConfigurations[choice.configIndex]
    if configuration and configuration:isEmpty() then
      scene.configIndex = choice.configIndex
      break
    end
  end
  scene.newInputsConfigured = true
  scene:refreshUI()
  capture.bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  scene.configIndex = configIndex
  scene.newInputsConfigured = false
  scene:refreshUI()
  scene.keysMenu:setSelectedIndex(#scene.keysMenu.menuItems)
  capture.bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  menus.leaveInputConfiguration(capture.bot)
end

-- Opens the status list of the first mod row in mod management, photographs it and closes it, changing no status
---@param capture TranslationCapture
local function shootModStatuses(capture)
  menus.openModManagement(capture.bot)
  capture.bot:wait(SCENE_FRAMES)
  local scene = gameState.getTopScene()
  for index, item in ipairs(scene.rowsMenu.menuItems) do
    if item.statusPicker and #item.statusPicker.choiceTexts > 1 then
      scene.rowsMenu:setSelectedIndex(index)
      item.statusPicker:open(InputSource.anyPlayer)
      capture.bot:wait(ROW_FRAMES)
      shootIfNew(capture)
      item.statusPicker:close()
      break
    end
  end
  capture.bot:wait(ROW_FRAMES)
  returnToScene(capture, capture.mainMenu)
end

-- Selects and photographs the row of the node of the key among mod management's rows
---@param capture TranslationCapture
---@param scene table the ModManagementScene
---@param key string
local function shootModRow(capture, scene, key)
  for index, row in ipairs(scene.rows) do
    if row.node.key == key then
      scene.rowsMenu:setSelectedIndex(index)
      capture.bot:wait(ROW_FRAMES)
      shootIfNew(capture)
      return
    end
  end
  capture.bot:fail("mod management lists no " .. key)
end

-- Loads a panel set staged as the player's download in a folder of its own, photographs its folder and its details on mod
-- management's panel sets, then takes it away, loads the panel sets again and puts the mod settings back as they were
---@param capture TranslationCapture
local function shootDownloadedPanelSet(capture)
  local modSettings = love.filesystem.read("modSettings.json")
  stagedFiles.writePanelSet()
  local ok, failure = pcall(function()
    PanelLoader.initPanels()
    menus.openModManagement(capture.bot, "mod_manage_panels")
    local scene = gameState.getTopScene()
    capture.bot:wait(SCENE_FRAMES)
    local folder = stagedFiles.PANEL_FOLDER:match("[^/]*$")
    shootModRow(capture, scene, folder)
    shootModRow(capture, scene, folder .. "/Capture Panels")
  end)
  returnToScene(capture, capture.mainMenu)
  stagedFiles.removeTree(stagedFiles.PANEL_FOLDER)
  PanelLoader.initPanels()
  if modSettings then
    love.filesystem.write("modSettings.json", modSettings)
  else
    love.filesystem.remove("modSettings.json")
  end
  if not ok then
    error(failure, 0)
  end
end

-- Photographs the settings that show more than the walk sees: the renderer's warning, the fixed scale's slider, the input
-- configuration's other parts and the mods' statuses
---@param capture TranslationCapture
local function shootSettings(capture)
  menus.openSettingsPage(capture.bot, "op_graphics")
  shootRendererWarning(capture)
  shootFixedScale(capture)
  menus.goBackToHome(capture.bot)
  shootInputConfiguration(capture)
  shootModStatuses(capture)
  shootDownloadedPanelSet(capture)
end

-- the name the staged replays give the player, which the browser writes as You
local OWN_REPLAY_NAME = "Translator"

-- Walks the replay browser listing the staged replays of every month and weekday and the folder of those it names otherwise,
-- then takes them away
---@param capture TranslationCapture
local function walkStagedReplays(capture)
  local name = config.name
  config.name = OWN_REPLAY_NAME
  local ok, failure = pcall(function()
    stagedFiles.writeDatedReplays(stagedFiles.findVersusReplay(), OWN_REPLAY_NAME)
    GAME.navigationStack:push(ReplayBrowserScene({basePath = stagedFiles.REPLAYS_FOLDER}))
    capture.bot:waitForScene("ReplayBrowserScene", menus.SCENE_FRAMES)
    walkScene(capture, gameState.getTopScene(), 1)
  end)
  returnToScene(capture, capture.mainMenu)
  stagedFiles.removeTree(stagedFiles.TOP_FOLDER)
  config.name = name
  if not ok then
    error(failure, 0)
  end
end

-- Walks the replay browser again, now holding the replays the capture's games saved, then the staged replays. The browser opens
-- at its months, as it does before a game saved a replay, rather than in the folder of the last replay saved, so the walk goes
-- through each month, day and folder.
---@param capture TranslationCapture
local function walkReplays(capture)
  local lastReplayPath = GAME.lastReplayPath
  GAME.lastReplayPath = nil
  local ok, failure = pcall(function()
    menus.openMainMenuEntry(capture.bot, "mm_replay_browser", "ReplayBrowserScene")
    walkScene(capture, gameState.getTopScene(), 1)
  end)
  GAME.lastReplayPath = lastReplayPath
  returnToScene(capture, capture.mainMenu)
  if not ok then
    error(failure, 0)
  end
  walkStagedReplays(capture)
end

-- the texts Game's setup routine shows on the boot scene while the game starts, in their order
local LOADING_KEYS = {"ld_theme", "ld_stages", "ld_panels", "ld_characters", "ld_analytics"}

-- Shows the boot scene the game starts on over the main menu, saying each step of starting as it does, photographs each and
-- takes it away. Its routine only says the steps; the game is loaded already.
---@param capture TranslationCapture
local function shootLoadingScreen(capture)
  local shownKey = LOADING_KEYS[1]
  local scene = BootScene({setupRoutine = function()
    while true do
      coroutine.yield(loc(shownKey))
    end
  end})
  GAME.navigationStack:push(scene)
  local ok, failure = pcall(function()
    capture.bot:waitForScene("BootScene", menus.SCENE_FRAMES)
    for _, key in ipairs(LOADING_KEYS) do
      shownKey = key
      capture.bot:wait(ROW_FRAMES)
      shootIfNew(capture)
    end
  end)
  GAME.navigationStack:pop()
  -- as the boot scene does once the game started
  love.graphics.setFont(GraphicsUtil.getGlobalFont())
  capture.bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
  if not ok then
    error(failure, 0)
  end
end

-- Has the main menu's version lines warn as they do on LÖVE 11.3 with an auto updater too old for the game, photographs them and
-- puts the updater and the version back
---@param capture TranslationCapture
local function shootVersionWarnings(capture)
  local updater, loveVersionString, updaterStates = GAME.updater, system.loveVersionString, GAME_UPDATER_STATES
  local stream = {name = "stable"}
  -- the states the auto updater names, which only a game it started has
  GAME_UPDATER_STATES = updaterStates or {idle = 0, checkingForUpdates = 1, downloading = 2}
  GAME.updater = {version = {major = 1, minor = 0}, state = GAME_UPDATER_STATES.checkingForUpdates, activeReleaseStream = stream,
                  activeVersion = {version = "capture", releaseStream = stream}, update = function() end,
                  getAvailableVersions = function() end}
  system.loveVersionString = function()
    return "11.3.0"
  end
  local ok, failure = pcall(function()
    refreshVersionInfo(capture.mainMenu)
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end)
  GAME.updater, system.loveVersionString, GAME_UPDATER_STATES = updater, loveVersionString, updaterStates
  refreshVersionInfo(capture.mainMenu)
  if not ok then
    error(failure, 0)
  end
end

-- Gets back to the main menu's Home after an area, with the keys a player leaves with, else by leaving the scenes above it
---@param capture TranslationCapture
local function returnToMainMenu(capture)
  local bot = capture.bot
  for attempt = 1, 12 do
    if sceneNames.getName(gameState.getTopScene()) == "MainMenuScene" then
      break
    end
    local match = gameState.findCurrentMatch()
    if match and not match.ended and not match.isPaused then
      bot:tap(menus.PLAYER_KEYS[1].start, 20)
    end
    bot:tap(({menus.PLAYER_KEYS[1].back, "escape", "backspace"})[attempt % 3 + 1], 30)
  end
  if sceneNames.getName(gameState.getTopScene()) ~= "MainMenuScene" then
    menus.popToScene(MainMenuScene)
    bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
    -- the battle room's assets are let go only once no scene of it draws, after the transition
    bot:wait(30)
    local battleRoom = GAME.battleRoom
    if battleRoom then
      battleRoom:shutdown()
    end
  end
  menus.goBackToHome(bot)
  capture.mainMenu = gameState.getTopScene()
end

-- Runs one area of the walk, logging it and getting back to the main menu when it fails, so the next area still runs
---@param capture TranslationCapture
---@param name string
---@param area fun(capture: TranslationCapture)
local function captureArea(capture, name, area)
  local shotsBefore = capture.shotCount
  local ok, failure = pcall(area, capture)
  if not ok then
    capture.bot:log("area " .. name .. " failed, going on: " .. tostring(failure))
  end
  local returned, returnFailure = pcall(function()
    returnToMainMenu(capture)
    keepLanguage(capture, "area " .. name)
  end)
  if not returned then
    capture.bot:log("could not get back to the main menu after " .. name .. ": " .. tostring(returnFailure))
    error(returnFailure, 0)
  end
  capture.bot:log(string.format("area %s: %d shots", name, capture.shotCount - shotsBefore))
end

-- Returns the profile's folder for the language's capture, emptied of an earlier capture
---@param language string
---@return string
local function emptyCaptureFolder(language)
  local profile = assert(DebugShot.shotsDirectory:match("^(.*)/jobs/"), "the shots folder is not in a profile's jobs")
  local directory = profile .. "/translations/" .. language
  os.execute("rm -rf " .. diskFiles.quoteForShell(directory))
  diskFiles.makeDirectory(directory)
  return directory
end

-- Returns the steps the English capture beside the folder photographed, none for English itself or before English is captured
---@param directory string the language's capture folder
---@param language string
---@return table<integer, boolean>
local function readEnglishSteps(directory, language)
  local steps = {}
  local text = language ~= "EN" and diskFiles.readFile((directory:gsub("/[^/]*$", "/EN/index.json")))
  if text then
    local index = json.decode(text)
    for _, shot in ipairs(type(index) == "table" and index.shots or {}) do
      if shot.step then
        steps[shot.step] = true
      end
    end
  end
  return steps
end

-- the scores' save file, as Scores names it
local SCORES_FILE = "scores.json"

---@class CapturedState
---@field config table a copy of the config
---@field challengeRuns string? the challenge runs' save file
---@field scores string? the scores' save file, which a puzzle won or lost writes to
---@field wroteConfig boolean whether the game wrote its config file during the capture
---@field writeConfig fun() the game's write_conf_file

-- Keeps what the capture may change and counts the config's writes
---@return CapturedState
local function keepState()
  local state = {config = deepcpy(config), challengeRuns = love.filesystem.read(ChallengeModeSave.path("challengeMode")),
                 scores = love.filesystem.read(SCORES_FILE), wroteConfig = false, writeConfig = write_conf_file}
  write_conf_file = function()
    state.wroteConfig = true
    state.writeConfig()
  end
  return state
end

-- Puts back what keepState kept: the config, written again if the game wrote it, the challenge runs and the scores
---@param state CapturedState
local function restoreState(state)
  write_conf_file = state.writeConfig
  for key in pairs(config) do
    if state.config[key] == nil then
      config[key] = nil
    end
  end
  for key, value in pairs(state.config) do
    config[key] = value
  end
  if state.wroteConfig then
    write_conf_file()
  end
  local path = ChallengeModeSave.path("challengeMode")
  if state.challengeRuns then
    love.filesystem.write(path, state.challengeRuns)
  else
    love.filesystem.remove(path)
  end
  -- the checkouts this command runs on, the ones with ChallengeModeSave, declare the field; others' Game does not
  ---@diagnostic disable-next-line: inject-field
  GAME.challengeModeSave = ChallengeModeSave.load("challengeMode")
  if state.scores then
    love.filesystem.write(SCORES_FILE, state.scores)
  else
    love.filesystem.remove(SCORES_FILE)
  end
  GAME.scores = Scores.createFromScoreFile()
end

return function(bot)
  local language = bot:getArg("language", "EN")
  if not Localization.data[language] then
    bot:fail("no language " .. language .. ", the game has " .. table.concat(Localization:get_list_codes(), ", "))
  end
  menus.waitForMainMenu(bot)
  local state = keepState()
  local startLanguage = config.language_code
  setLanguage(language)
  bot:wait(SCENE_FRAMES)

  -- an area's failure raises an error its pcall catches rather than ending the script before the index is written
  local areaBot = setmetatable({fail = function(_, reason)
    error(reason, 0)
  end}, {__index = bot})
  local directory = emptyCaptureFolder(language)
  ---@type TranslationCapture
  local capture = {bot = areaBot, directory = directory, language = language, shotCount = 0, photographed = {},
                   walkedLevels = {}, step = 0, englishSteps = readEnglishSteps(directory, language)}
  TranslationUses.start(capture.directory)
  -- the language list names each language by its LANG, which it reads without loc
  TranslationUses.rememberTranslation("LANG", Localization.data[language]["LANG"])
  local server = bot:getArg("server", "localhost")
  local ok, failure = pcall(function()
    menus.goBackToHome(bot)
    capture.mainMenu = gameState.getTopScene()
    captureArea(capture, "menus", function()
      walkScene(capture, capture.mainMenu, 0)
    end)
    captureArea(capture, "first run", walkFirstRunScenes)
    captureArea(capture, "loading", shootLoadingScreen)
    captureArea(capture, "version warnings", shootVersionWarnings)
    captureArea(capture, "login outcomes", function()
      shootLoginOutcomes(capture, server)
    end)
    captureArea(capture, "online", function()
      walkOnline(capture, server)
    end)
    captureArea(capture, "endless", shootEndlessGame)
    captureArea(capture, "portrait game", shootPortraitGame)
    captureArea(capture, "time attack", shootTimeAttackSetup)
    captureArea(capture, "local versus", shootLocalVersus)
    captureArea(capture, "too few devices", shootTooFewDevices)
    captureArea(capture, "missions", shootPuzzleGames)
    captureArea(capture, "challenge", shootChallenge)
    captureArea(capture, "settings", shootSettings)
    captureArea(capture, "replays", walkReplays)
    captureArea(capture, "screenshot", shootScreenshotSaved)
  end)
  TranslationUses.writeIndex(capture.directory, language)
  TranslationUses.stop()
  restoreState(state)
  setLanguage(startLanguage or "EN")
  if not ok then
    error(failure, 0)
  end
  bot:log(string.format("%d shots of %s in %s", capture.shotCount, language, capture.directory))
  bot:quit()
end
