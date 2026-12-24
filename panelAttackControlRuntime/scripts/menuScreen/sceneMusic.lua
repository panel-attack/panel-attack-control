--- Walk the menus, a puzzle, a training match and a replay, logging the music each scene plays as it becomes the one on top
--- Logs an obs line whenever the scene on top or the playing track changes, naming the scene, the theme label of the track (or a
--- stage track) and every track started or stopped since the last line, so a track restarting shows as a stop and a start. The walk:
--- the title screen into Home, Settings > Audio > Music test and back, menu music off and on, Profile's Name and Online ID, Mods,
--- Controls, System info, Endless's character select into a match and back, Challenge, Time Attack, Vs yourself, a puzzle set
--- into a puzzle lost and retried and back, Training into a match and back, and the replay browser into a replay and back. The
--- profile's volume is raised in memory so the game plays music at all; the run stays silent.
--- @arg themeTracks "all" gives the theme a title_screen and a select_screen track copied from its main one, so every label has a
--- track; the theme's own tracks by default
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local Music = require("client.src.music.Music")
local SoundController = require("client.src.music.SoundController")
local TitleScreenScene = require("client.src.scenes.TitleScreenScene")

-- Classic Set 1 Puzzle 1: the cursor starts on row 7, and swapping on the bottom row at column 3 loses it
local BOTTOM_ROW, WRONG_COLUMN = 1, 3
local SETTLE_FRAMES = 20

-- Returns the theme label of a track, or what else it is
---@param track table?
---@return string
local function getTrackName(track)
  if not track then
    return "no track"
  end
  for label, music in pairs(GAME.theme.musics) do
    if music == track then
      return label
    end
  end
  return "a stage track"
end

-- Returns the scene and, for a menu scene, its page's title
---@param scene table?
---@return string
local function describeScene(scene)
  if not scene then
    return "no scene"
  end
  local title = (scene.menuRows and scene.options and scene.options.title)
    or (scene.page and scene.page.options and scene.page.options.title)
  return scene.name .. (title and (" " .. tostring(title)) or "")
end

-- Returns the active track and whether it plays
---@return string
local function describeTrackState()
  local track = SoundController.activeTrack
  if not track then
    return "no track"
  end
  return getTrackName(track) .. (track:isPlaying() and " playing" or " stopped")
end

-- Logs each track started or stopped, and on every frame the scene on top or the track changed, what plays
---@param bot ScriptBot
local function recordMusic(bot)
  local events = {}
  local play, stop = Music.play, Music.stop
  Music.play = function(music)
    if not music:isPlaying() then
      events[#events + 1] = (music:isPaused() and "resumed " or "started ") .. getTrackName(music)
    end
    return play(music)
  end
  Music.stop = function(music)
    if music:isPlaying() then
      events[#events + 1] = "stopped " .. getTrackName(music)
    end
    return stop(music)
  end
  local lastLine
  bot:watch(function()
    local line = describeScene(gameState.findTopScene()) .. ": " .. describeTrackState()
    if line ~= lastLine or #events > 0 then
      bot:log("obs " .. line .. (#events > 0 and (" (" .. table.concat(events, ", ") .. ")") or ""))
      lastLine = line
      events = {}
    end
  end)
end

-- Gives the theme a track for every label, each a copy of its main track, so the scenes naming select_screen or title_screen
-- play them
local function giveThemeEveryTrack()
  local path = GAME.theme.path .. "/music"
  for _, label in ipairs({"title_screen", "select_screen"}) do
    if not GAME.theme.musics[label] then
      GAME.theme.musics[label] = Music.load(path, "main")
    end
  end
end

---@param bot ScriptBot
---@param name string
local function step(bot, name)
  bot:log("step " .. name)
end

-- Opens a row on the page shown, if it has one, returning whether it did
---@param bot ScriptBot
---@param title string
---@return boolean
local function openRowIfShown(bot, title)
  if not bot:selectEntry(title, {exact = true}) then
    bot:log("no row " .. title .. " here")
    return false
  end
  bot:tapSelect(SETTLE_FRAMES)
  return true
end

---@param bot ScriptBot
local function walkSettings(bot)
  step(bot, "Settings > Audio > Music test and back")
  menus.openRows(bot, {"menu_settings", "op_audio", "mm_music_test"})
  bot:waitForScene("SoundTestScene", 60)
  bot:tapBack(SETTLE_FRAMES)
  step(bot, "menu music off and on on Audio")
  menus.changeAndRestore(bot, "op_menu_music", "enableMenuMusic")
  bot:wait(SETTLE_FRAMES)
  bot:tapBack(SETTLE_FRAMES)

  step(bot, "Profile > Name and back, Online ID and back")
  menus.openRows(bot, {"menu_profile"})
  -- the name and ID fields take typed keys, back among them, so Escape, their cancel, leaves them
  if openRowIfShown(bot, "menu_name") then
    bot:tap("escape", SETTLE_FRAMES)
    bot:waitForSceneToEnd("SetNameMenuScene", 60)
  end
  if openRowIfShown(bot, "menu_edit_online_id") then
    bot:tap("escape", SETTLE_FRAMES)
    bot:waitForSceneToEnd("SetUserIdMenuScene", 60)
  end
  bot:tapBack(SETTLE_FRAMES)

  step(bot, "Mods and back")
  if menus.openModManagementFromSettings(bot) == "menu_mods" then
    bot:tapBack(SETTLE_FRAMES)
  end
  bot:tapBack(SETTLE_FRAMES)

  step(bot, "Controls and back")
  menus.openRows(bot, {"menu_controls"})
  menus.leaveInputConfiguration(bot)

  step(bot, "Help > System info and back")
  menus.openRows(bot, {menus.getHelpRow(), "menu_system_info"})
  bot:tapBack(SETTLE_FRAMES)
  bot:tapBack(SETTLE_FRAMES)
  menus.goBackToHome(bot)
end

---@param bot ScriptBot
local function walkSinglePlayer(bot)
  step(bot, "Endless's character select into a match and back")
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "EndlessMenuScene", "EndlessGameScene")
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, nil, "EndlessMenuScene")
  menus.leaveSetup(bot, "EndlessMenuScene")

  step(bot, "Challenge and back")
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  bot:tapBack(SETTLE_FRAMES)

  step(bot, "Time Attack's character select and back")
  menus.openMainMenuEntry(bot, "mm_1_time", "TimeAttackMenuScene")
  menus.leaveSetup(bot, "TimeAttackMenuScene")

  step(bot, "Vs yourself's character select and back")
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.leaveSetup(bot, "CharacterSelectVsSelfScene")
end

-- Moves the puzzle cursor until it covers the column on the bottom row
---@param bot ScriptBot
---@param keys table
---@param column integer
local function movePuzzleCursorToBottomRow(bot, keys, column)
  for _ = 1, 12 do
    local state = bot:getState()
    if state.cursorRow == BOTTOM_ROW and state.cursorColumn == column then
      return
    end
    if state.cursorRow ~= BOTTOM_ROW then
      bot:tap(keys.down, 6)
    else
      bot:tap(state.cursorColumn > column and keys.left or keys.right, 6)
    end
  end
  bot:fail("the puzzle cursor never reached column " .. column .. ": " .. bot:summarizeState())
end

---@param bot ScriptBot
local function walkPuzzle(bot)
  step(bot, "Puzzles > Classic into a puzzle, lost, retried, left and back")
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = menus.PLAYER_KEYS[menus.getClaimedKeyboardIndex(bot)]
  menus.chooseEntry(bot, "Classic", true)
  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:wait(60)
  movePuzzleCursorToBottomRow(bot, keys, WRONG_COLUMN)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 600) then
    bot:fail("the swap did not end the puzzle: " .. bot:summarizeState())
  end
  bot:wait(menus.RESULT_LOCK_FRAMES)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function(state)
    return state.scene == "PuzzleGameScene" and state.resultText == nil
  end, menus.SCENE_FRAMES) then
    bot:fail("the lost puzzle was not offered again: " .. bot:summarizeState())
  end
  bot:wait(120)
  menus.abortMatch(bot, "PuzzleMenuScene")
  bot:wait(SETTLE_FRAMES)
  menus.leaveMenu(bot)
  menus.leaveMenu(bot)
  bot:waitForScene("MainMenuScene", 60)
  menus.goBackToHome(bot)
end

---@param bot ScriptBot
local function walkTraining(bot)
  step(bot, "Training into a match and back")
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenuScene")
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelfScene", 60)
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelfScene", menus.getTrainingGameSceneName())
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, nil, "CharacterSelectVsSelfScene")
  menus.leaveSetup(bot, "CharacterSelectVsSelfScene", "TrainingMenuScene")
  bot:wait(SETTLE_FRAMES)
  menus.leaveMenu(bot)
  bot:waitForScene("MainMenuScene", 60)
  menus.goBackToHome(bot)
end

---@param bot ScriptBot
local function walkReplays(bot)
  step(bot, "Replays into the newest replay and back")
  menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowserScene")
  if menus.hasGoToLatest() then
    bot:tapSelect(SETTLE_FRAMES)
  end
  menus.openSelectedReplay(bot)
  bot:wait(120)
  bot:tapBack(15)
  bot:tapBack(15)
  bot:waitForScene("ReplayBrowserScene", 120)
  bot:wait(SETTLE_FRAMES)
  menus.leaveReplayBrowser(bot)
  menus.goBackToHome(bot)
end

---@param bot ScriptBot
return function(bot)
  menus.waitForMainMenu(bot)
  if bot:getArg("themeTracks") == "all" then
    giveThemeEveryTrack()
  end
  SoundController:setMasterVolume(100)
  recordMusic(bot)

  step(bot, "the title screen into Home")
  GAME.navigationStack:push(TitleScreenScene())
  bot:waitForScene("TitleScreenScene")
  bot:wait(60)
  bot:tap("space", 10)
  bot:waitForScene("MainMenuScene", 120)
  bot:wait(SETTLE_FRAMES)

  walkSettings(bot)
  walkSinglePlayer(bot)
  walkPuzzle(bot)
  walkTraining(bot)
  walkReplays(bot)
  step(bot, "done")
  bot:wait(2)
  bot:quit()
end
