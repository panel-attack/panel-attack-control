--- Photograph every translation the game shows, in one language, for the translation editor
--- Walks every menu and tab of the main menu and of the screens its rows open, opening each picker's list and each mission set,
--- then the first-run screens, Online, Endless and Time Attack in each classic difficulty with an Endless game, the missions'
--- puzzle games of each kind of goal, a challenge won to its recap and one left in progress, two local two player matches, the
--- settings that show more rows, the replays the capture saved and the shortcuts' notifications. A screen is photographed whenever it shows a translation not yet photographed on that scene. The shots and
--- index.json, which lists each shot's translations and where they are, go in the profile's translations/<language> folder,
--- replacing an earlier capture, where `panelAttackControl translationBuild` packs them. An area that fails is logged and the walk
--- goes on with the next from the main menu.
--- Needs a window: run with --window=1280x720. Puts the config, the challenge runs, the clipboard and the language back.
--- @arg language  the language code to photograph in, EN if left out
--- @arg server  the server Online logs in to, localhost if left out: start the checkout's server first
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local onlineLobby = require("tools.panelAttackControlRuntime.scripts.lib.onlineLobby")
local puzzleGames = require("tools.panelAttackControlRuntime.scripts.lib.puzzleGames")
local DebugShot = require("tools.panelAttackControlRuntime.DebugShot")
local TranslationUses = require("tools.panelAttackControlRuntime.TranslationUses")
local InputSource = require("client.src.input.InputSource")
local ModManagement = require("client.src.scenes.ModManagement")
local LanguageSelectSetup = require("client.src.scenes.LanguageSelectSetup")
local DiscordCommunitySetup = require("client.src.scenes.DiscordCommunitySetup")
local RendererFallbackSetup = require("client.src.scenes.RendererFallbackSetup")
local Lobby = require("client.src.scenes.Lobby")
local NetClient = require("client.src.network.NetClient")
local ChallengeModeSave = require("client.src.ChallengeModeSave")
local LevelPresets = require("common.data.LevelPresets")
local GameModes = require("common.data.GameModes")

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
---@field photographed table<string, table<string, boolean>> the keys photographed on each scene, by the scene's name
---@field walkedLevels table<string, boolean> the menus walked, by their scene's name and title, so a menu every set repeats is walked once
---@field mainMenu Scene?

-- Returns the scene on top of the navigation stack
---@return Scene
local function topScene()
  local scenes = GAME.navigationStack.scenes
  return scenes[#scenes]
end

-- Photographs the screen when it shows a key not yet photographed on its scene: on a label, or in text a frame draws without one
---@param capture TranslationCapture
local function shootIfNew(capture)
  TranslationUses.watchFrame()
  capture.bot:wait(1)
  local drawnKeys = TranslationUses.watchedDrawnKeys()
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
  for _, key in ipairs(drawnKeys) do
    if not photographed[key] then
      isNew = true
      photographed[key] = true
    end
  end
  if isNew then
    capture.shotCount = capture.shotCount + 1
    capture.bot:shot(string.format("%s/%04d-%s", capture.directory, capture.shotCount, sceneName))
  end
end

-- Returns whether the row opens one of the mission sets inside the set the puzzle menu shows
---@param scene table the PuzzleMenu
---@param row MenuLevelRow
---@return boolean
local function opensPuzzleSet(scene, row)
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
  elseif scene.name == "PuzzleMenu" then
    return opensPuzzleSet(scene, row)
  end
  -- About's guides share the tabs' titles and open a link, so only Settings > Mods' rows count
  if scene.menuScreen:getCurrentLevel().title == "menu_mods" then
    for _, tab in ipairs(ModManagement.TABS) do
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

-- the scenes whose card shows each choice an open picker list highlights, as Training shows each garbage pattern
local SCENES_PREVIEWING_CHOICES = {TrainingMenu = true}

-- Opens the list of each picker among the menu's rows and photographs it, and on a scene whose card shows the highlighted choice,
-- highlights each choice in turn without picking it
---@param capture TranslationCapture
local function shootPickerLists(capture, menuScreen)
  for index, item in ipairs(menuScreen.menu.menuItems) do
    local picker = item.picker
    if picker and picker.open and #picker.choiceTexts > 1 then
      menuScreen.menu:setSelectedIndex(index)
      picker:open(InputSource.anyPlayer)
      capture.bot:wait(ROW_FRAMES)
      shootIfNew(capture)
      if SCENES_PREVIEWING_CHOICES[topScene().name] then
        for choice = 1, #picker.choiceTexts do
          picker.popup:highlight(choice)
          capture.bot:wait(ROW_FRAMES)
          shootIfNew(capture)
        end
      end
      picker:close()
      capture.bot:wait(ROW_FRAMES)
    end
  end
end

local walkLevel

-- Returns whether the walk goes into the row's menu: one not walked yet on the scene, as each mission set's options are the same
---@param capture TranslationCapture
---@param scene Scene
---@param row MenuLevelRow
---@return boolean
local function isNewLevel(capture, scene, row)
  local name = tostring(scene.name) .. "/" .. tostring(row.level.title)
  if capture.walkedLevels[name] then
    return false
  end
  capture.walkedLevels[name] = true
  return true
end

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
    if (row.level and isNewLevel(capture, scene, row)) or opensSafely(scene, row) then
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

-- Claims a keyboard for each of the scene's players if it asks for devices, photographing it asking
---@param capture TranslationCapture
---@param scene Scene
local function claimDevicesIfAsked(capture, scene)
  if capture.bot:state().overlayActive then
    shootIfNew(capture)
    local keys = {menus.PLAYER_KEYS[1].swap}
    if scene.name == "CharacterSelect2p" then
      keys[2] = menus.PLAYER_KEYS[2].swap
    end
    menus.claimDevices(capture.bot, keys)
    capture.bot:wait(SCENE_FRAMES)
  end
end

-- Photographs the scene, walking its menu screen's menus where it has one, claiming a device first where it asks for one
---@param capture TranslationCapture
---@param scene Scene
---@param depth integer
function walkScene(capture, scene, depth)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  claimDevicesIfAsked(capture, scene)
  shootIfNew(capture)
  if scene.menuScreen then
    walkLevel(capture, scene, depth)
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
  -- the language list shows each language as its row is selected
  keepLanguage(capture, scene.name)
end

-- Walks the first-run scenes
---@param capture TranslationCapture
local function walkFirstRunScenes(capture)
  walkFirstRunScene(capture, LanguageSelectSetup())
  walkFirstRunScene(capture, DiscordCommunitySetup())
  walkFirstRunScene(capture, RendererFallbackSetup({rendererName = "Vulkan"}))
end

-- Selects and photographs each row of the lobby's tab, waiting first for what the tab asks the server for
---@param capture TranslationCapture
---@param menuScreen MenuScreen
---@param index integer the tab's index
---@param frames integer how long the tab takes to settle
local function walkLobbyTab(capture, menuScreen, index, frames)
  menuScreen:pickTab(index)
  capture.bot:wait(frames)
  shootIfNew(capture)
  for row = 1, #menuScreen.shownRows do
    menuScreen.menu:setSelectedIndex(row)
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
  end
end

-- Logs in to the server, photographs the welcome, walks Online's tabs and rows without opening them, the leaderboard once it came
-- and the players' note once the welcome is over, and leaves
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
    bot:wait(LEVEL_FRAMES)
    shootIfNew(capture)
    local menuScreen = topScene().menuScreen
    walkLobbyTab(capture, menuScreen, onlineLobby.TABS.singlePlayer, LEVEL_FRAMES)
    walkLobbyTab(capture, menuScreen, onlineLobby.TABS.leaderboard, LEADERBOARD_FRAMES)
    bot:wait(WELCOME_FRAMES)
    walkLobbyTab(capture, menuScreen, onlineLobby.TABS.players, LEVEL_FRAMES)
  end
  backTo(capture, capture.mainMenu)
  config.name = name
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
  bot:keyDown("lctrl")
  bot:wait(2)
  bot:tap("c", 2)
  bot:keyUp("lctrl")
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
  local player = topScene().battleRoom.players[1]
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
  claimDevicesIfAsked(capture, topScene())
  shootClassicDifficulties(capture, getPreset)
end

-- Plays an Endless game in the classic style to its end, photographing it running, paused, copying its stacks and over, and leaves
---@param capture TranslationCapture
local function shootEndlessGame(capture)
  local bot = capture.bot
  openSetupInClassicStyle(capture, "mm_1_endless", "EndlessMenu", LevelPresets.getClassicEndless)
  local player = topScene().battleRoom.players[1]
  local levelData = player.settings.levelData
  player:setLevelData(LevelPresets.getClassicEndless(player.settings.difficulty))
  menus.startMatch(bot, "EndlessMenu", "EndlessGame")
  bot:wait(240)
  shootIfNew(capture)
  shootStackCopied(capture)
  bot:tap(menus.PLAYER_KEYS[1].start, 30)
  shootIfNew(capture)
  menus.chooseEntry(bot, "pause_resume", true)
  bot:wait(30)
  menus.topOut(bot, {menus.PLAYER_KEYS[1].raise})
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  menus.dismissResult(bot, nil, "EndlessMenu")
  player:setLevelData(levelData)
  menus.leaveSetup(bot, "EndlessMenu")
end

-- Shows Time Attack's classic difficulties and leaves
---@param capture TranslationCapture
local function shootTimeAttackSetup(capture)
  openSetupInClassicStyle(capture, "mm_1_time", "TimeAttackMenu", LevelPresets.getClassic)
  menus.leaveSetup(capture.bot, "TimeAttackMenu")
end

-- Plays a local two player match on two keyboards to its result with the players raising, and photographs the result
---@param capture TranslationCapture
---@param raiseKeys string[] the raise keys held until the match ends
local function playLocalVersusMatch(capture, raiseKeys)
  menus.readyPlayers(capture.bot, 2, "GameBase")
  capture.bot:wait(240)
  shootIfNew(capture)
  menus.topOut(capture.bot, raiseKeys)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  menus.dismissResult(capture.bot, nil, "CharacterSelect2p")
end

-- Plays two local two player matches on two keyboards, photographing the setup, a match and the results that ask both to hold a
-- button: both raising, which the identical stacks end in a draw, then only player 1, which player 2 wins. Leaves after.
---@param capture TranslationCapture
local function shootLocalVersus(capture)
  local bot = capture.bot
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2p", 60)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap, menus.PLAYER_KEYS[2].swap})
  bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  playLocalVersusMatch(capture, {menus.PLAYER_KEYS[1].raise, menus.PLAYER_KEYS[2].raise})
  playLocalVersusMatch(capture, {menus.PLAYER_KEYS[1].raise})
  menus.leaveSetup(bot, "CharacterSelect2p")
end

-- Returns what kind of goal box and help the puzzle shows: its type, whether it limits swaps, its kinds of goal with whether a size
-- repeats, and whether it has a solution
---@param puzzle Puzzle
---@return string
local function puzzleKind(puzzle)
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
    local kind = puzzleKind(puzzle)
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
  local help = topScene().puzzleHelpDisplay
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
  menus.abortMatch(capture.bot, "PuzzleMenu")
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
  puzzleGames.toOfferedPuzzle(bot, keys)
  for _, swap in ipairs(SOLUTION_SWAPS) do
    puzzleGames.swapAndSettle(bot, keys, swap[1], swap[2])
  end
  bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 600)
  shootIfNew(capture)
  puzzleGames.toOfferedPuzzle(bot, keys)
  leavePuzzleGame(capture)
end

-- Starts a puzzle with a solution as a touch player, who gets a hint button, photographs it and leaves
---@param capture TranslationCapture
---@param puzzle {indices: integer[], index: integer}
local function shootTouchHintButton(capture, puzzle)
  local player = topScene().battleRoom.players[1]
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
  local menu = topScene()
  menu:openPuzzleEditor(menu.rootPuzzleSet:getPuzzleSetFromIndices(puzzle.indices), puzzle.index, puzzle.indices)
  capture.bot:waitForScene("PuzzleEditorScene", menus.SCENE_FRAMES)
  capture.bot:wait(SCENE_FRAMES)
  shootIfNew(capture)
  topScene():exitEditor()
  capture.bot:waitForScene("PuzzleMenu", menus.SCENE_FRAMES)
end

-- Plays the first puzzle of each kind of goal box and help, photographing its goals and its help, then a puzzle lost and won, the
-- hint button a touch player gets and the puzzle editor, and leaves the missions
---@param capture TranslationCapture
local function shootPuzzleGames(capture)
  local bot = capture.bot
  config.puzzle_level = SOLUTION_LEVEL
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenu")
  bot:wait(SCENE_FRAMES)
  claimDevicesIfAsked(capture, topScene())
  local keys = menus.PLAYER_KEYS[menus.claimedKeyboard(bot)]
  local puzzles = {}
  addPuzzleOfEachKind(topScene().rootPuzzleSet, {}, {}, puzzles)
  bot:log(#puzzles .. " kinds of puzzle")
  -- the first moves puzzle and the first other puzzle with a solution, whose touch players' hint buttons differ
  local touchHintPuzzles = {}
  local rootPuzzleSet = topScene().rootPuzzleSet
  for _, puzzle in ipairs(puzzles) do
    local played = rootPuzzleSet:getPuzzleSetFromIndices(puzzle.indices).puzzles[puzzle.index]
    bot:log("puzzle kind " .. puzzleKind(played))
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
  backTo(capture, capture.mainMenu)
end

-- Starts a new run of the second challenge, wins its first stage and leaves, then walks the challenge menu showing the run in
-- progress, its records, Continue and the warning before a new game throws it away. The caller puts the runs back.
---@param capture TranslationCapture
local function shootChallengeRunInProgress(capture)
  local bot = capture.bot
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  challengeRuns.pickDifficulty(bot, 2)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallenge", 60)
  claimDevicesIfAsked(capture, topScene())
  challengeRuns.winStage(GAME.battleRoom)
  menus.leaveSetup(bot, "CharacterSelectChallenge")
  capture.mainMenu = topScene()
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  -- the difficulties' menus were walked before the run started
  capture.walkedLevels = {}
  walkScene(capture, topScene(), 1)
end

-- Starts a new run of the easiest challenge, photographs its setup and first stage, its pause menu's warning before leaving, wins
-- every stage to the recap and photographs it, then the challenge menu with the challenge cleared. The caller puts the runs back.
---@param capture TranslationCapture
local function shootChallenge(capture)
  local bot = capture.bot
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  challengeRuns.pickDifficulty(bot, 1)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallenge", 60)
  claimDevicesIfAsked(capture, topScene())
  shootIfNew(capture)
  challengeRuns.winToLastStage(GAME.battleRoom)
  menus.readyPlayers(bot, 1, "Game1pChallenge")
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
  bot:waitForScene("MainMenu", 120)
  bot:wait(30)
  capture.mainMenu = topScene()
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  challengeRuns.pickDifficulty(bot, 1)
  bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  challengeRuns.openPickedDifficulty(bot)
  bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  backTo(capture, capture.mainMenu)
  shootChallengeRunInProgress(capture)
end

-- Returns the index of the row with the title among the menu screen's rows, failing when there is none
---@param capture TranslationCapture
---@param menuScreen MenuScreen
---@param title string
---@return integer
local function rowIndex(capture, menuScreen, title)
  for index, row in ipairs(menuScreen.shownRows) do
    if row.title == title then
      return index
    end
  end
  capture.bot:fail("no row " .. title .. " in " .. tostring(menuScreen:getCurrentLevel().title))
  return 1
end

-- Picks the other renderer in Settings > Graphics, photographs the warning it asks first and answers Back, which keeps the renderer
---@param capture TranslationCapture
local function shootRendererWarning(capture)
  local menuScreen = topScene().menuScreen
  local index = rowIndex(capture, menuScreen, "op_renderer")
  menuScreen.menu:setSelectedIndex(index)
  local picker = menuScreen.menu.menuItems[index].picker
  local renderer = config.renderer
  local other = picker.values[1] == renderer and picker.values[2] or picker.values[1]
  picker.onChange(picker, other)
  capture.bot:wait(LEVEL_FRAMES)
  shootIfNew(capture)
  capture.bot:tap("escape", 20)
  if config.renderer ~= renderer then
    capture.bot:fail("the renderer's warning changed the renderer to " .. tostring(config.renderer))
  end
end

-- Picks the fixed scale in Settings > Graphics, photographs the slider row it shows and picks the scale type back
---@param capture TranslationCapture
local function shootFixedScale(capture)
  local menuScreen = topScene().menuScreen
  local index = rowIndex(capture, menuScreen, "op_scale")
  local picker = menuScreen.menu.menuItems[index].picker
  local scaleType = config.gameScaleType
  if scaleType ~= "fixed" then
    picker.onChange(picker, "fixed")
    capture.bot:wait(LEVEL_FRAMES)
    menuScreen.menu:setSelectedIndex(rowIndex(capture, menuScreen, "op_scale_fixed_value"))
    capture.bot:wait(ROW_FRAMES)
    shootIfNew(capture)
    picker = menuScreen.menu.menuItems[rowIndex(capture, menuScreen, "op_scale")].picker
    picker.onChange(picker, scaleType)
    capture.bot:wait(LEVEL_FRAMES)
  end
end

-- Photographs the input configuration on an empty configuration, with the note a newly configured controller gets, and with the
-- key rows scrolled to their end, changing no binding
---@param capture TranslationCapture
local function shootInputConfiguration(capture)
  menus.openInputConfiguration(capture.bot)
  capture.bot:waitForScene("InputConfigMenu", 60)
  local scene = topScene()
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
  local scene = topScene()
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
  backTo(capture, capture.mainMenu)
end

-- Photographs the settings that show more than the walk sees: the renderer's warning, the fixed scale's slider, the input
-- configuration's other parts and the mods' statuses
---@param capture TranslationCapture
local function shootSettings(capture)
  menus.openSettingsPane(capture.bot, "op_graphics")
  shootRendererWarning(capture)
  shootFixedScale(capture)
  menus.toMenuScreenHome(capture.bot)
  shootInputConfiguration(capture)
  shootModStatuses(capture)
end

-- Walks the replay browser again, now holding the replays the capture's games saved
---@param capture TranslationCapture
local function walkReplays(capture)
  menus.openMainMenuEntry(capture.bot, "mm_replay_browser", "ReplayBrowser")
  walkScene(capture, topScene(), 1)
end

-- Gets back to the main menu's Home after an area, with the keys a player leaves with, else by leaving the scenes above it
---@param capture TranslationCapture
local function returnToMainMenu(capture)
  local bot = capture.bot
  for attempt = 1, 12 do
    if topScene().name == "MainMenu" then
      break
    end
    local scene = topScene()
    if scene.match and not scene.match.ended and not scene.match.isPaused then
      bot:tap(menus.PLAYER_KEYS[1].start, 20)
    end
    bot:tap(({menus.PLAYER_KEYS[1].back, "escape", "backspace"})[attempt % 3 + 1], 30)
  end
  if topScene().name ~= "MainMenu" then
    GAME.navigationStack:popToName("MainMenu")
    bot:waitForScene("MainMenu", menus.SCENE_FRAMES)
    -- the battle room's assets are let go only once no scene of it draws, after the transition
    bot:wait(30)
    if GAME.battleRoom then
      GAME.battleRoom:shutdown()
    end
  end
  capture.mainMenu = topScene()
  menus.toMenuScreenHome(bot)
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
  os.execute("rm -rf '" .. directory .. "' && mkdir -p '" .. directory .. "'")
  return directory
end

---@class CapturedState
---@field config table a copy of the config
---@field challengeRuns string? the challenge runs' save file
---@field wroteConfig boolean whether the game wrote its config file during the capture
---@field writeConfig fun() the game's write_conf_file

-- Keeps what the capture may change and counts the config's writes
---@return CapturedState
local function keepState()
  local state = {config = deepcpy(config), challengeRuns = love.filesystem.read(ChallengeModeSave.path("challengeMode")),
                 wroteConfig = false, writeConfig = write_conf_file}
  write_conf_file = function()
    state.wroteConfig = true
    state.writeConfig()
  end
  return state
end

-- Puts back what keepState kept: the config, written again if the game wrote it, and the challenge runs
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
  GAME.challengeModeSave = ChallengeModeSave.load("challengeMode")
end

return function(bot)
  local language = bot:arg("language", "EN")
  if not Localization.data[language] then
    bot:fail("no language " .. language .. ", the game has " .. table.concat(Localization:get_list_codes(), ", "))
  end
  menus.toMainMenu(bot)
  local state = keepState()
  local startLanguage = config.language_code
  setLanguage(language)
  bot:wait(SCENE_FRAMES)

  -- an area's failure raises an error its pcall catches rather than ending the script before the index is written
  local areaBot = setmetatable({fail = function(_, reason)
    error(reason, 0)
  end}, {__index = bot})
  ---@type TranslationCapture
  local capture = {bot = areaBot, directory = emptyCaptureFolder(language), language = language, shotCount = 0, photographed = {},
                   walkedLevels = {}}
  TranslationUses.start(capture.directory)
  -- the language list names each language by its LANG, which it reads without loc
  TranslationUses.rememberTranslation("LANG", Localization.data[language]["LANG"])
  local server = bot:arg("server", "localhost")
  local ok, failure = pcall(function()
    capture.mainMenu = topScene()
    menus.toMenuScreenHome(bot)
    captureArea(capture, "menus", function()
      walkScene(capture, capture.mainMenu, 0)
    end)
    captureArea(capture, "first run", walkFirstRunScenes)
    captureArea(capture, "online", function()
      walkOnline(capture, server)
    end)
    captureArea(capture, "endless", shootEndlessGame)
    captureArea(capture, "time attack", shootTimeAttackSetup)
    captureArea(capture, "local versus", shootLocalVersus)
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
