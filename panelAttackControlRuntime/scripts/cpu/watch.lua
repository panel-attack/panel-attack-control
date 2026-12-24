--- Seat a CPU and walk the game into a mode so it can be watched playing, match after match
--- Runs until the game is closed or the timeout ends it. The CPU plays through the same input path a person's keyboard uses.
--- @required cpu  A folder under common/engine/computerPlayers, or two separated by a comma for a seat each
--- @arg mode  timeattack, endless, vs, local (two players on one machine), training, challenge or missions, timeattack by default
--- @arg plays  The seat the CPU takes: all, or a player number
--- @arg level  The level a match is played at, 10 by default
--- @arg set  The puzzle set missions plays, the mission set by default
--- @arg puzzle  The puzzle of the set to start at, 1 by default
--- @arg width  How wide training's blocks are, 6 by default
--- @arg height  How tall training's blocks are, 12 by default
--- @arg difficulty  Which challenge difficulty to play, 1 to 8, 6 by default: the first played at level 10
--- @arg strength  How strongly it plays, a name from Difficulty.NAMES, or two, comma separated, for a seat each; full by default
--- @arg shot  Seconds into the first match to take a screenshot and end the watch there
--- @arg continues  How many continues a challenge run may spend before the watch ends, 10 by default
--- @flag solution  Play the first puzzle's recorded solution through the client instead of the CPU
--- @flag repeat  Play the start puzzle again after each attempt instead of moving on to the next
local CpuProvider = require("client.src.debug.CpuProvider")
local InputCompression = require("common.data.InputCompression")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")
local ScriptRunner = require("tools.panelAttackControlRuntime.ScriptRunner")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local levelPreset = require("tools.panelAttackControlRuntime.scripts.lib.levelPreset")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")

-- The mission set of the game's own puzzle file, which is what the mission suite scores a CPU against
local MISSION_SET = "puzzle_set_name_mission"
-- The puzzles were recorded at level 10 and the game forces level 10 when it replays a solution, so
-- watching them at any other level watches a different game to the one a mission score describes.
local MISSION_LEVEL = 10
-- level 10 is the standard every CPU is measured at, so it is what a watched match plays too
local STANDARD_LEVEL = 10
-- the training menu's Large Garbage pattern, which is what the training command plays
local TRAINING_WIDTH, TRAINING_HEIGHT = 6, 12

-- Presses select until the scene changes, which is how every character select style setup screen is
-- started. Until a device is claimed the input device overlay swallows everything, and once it has
-- closed the same press lands on the grid cursor sitting on the ready button.
---@param bot ScriptBot
---@param sceneName string the scene being left
local function readyUp(bot, sceneName)
  levelPreset.hold(GAME.localPlayer, cpuRun.getNumberArg(bot, "level", STANDARD_LEVEL))
  menus.readyUp(bot, sceneName)
end

-- Starts a puzzle set from the menu rather than walking the cursor onto it. The set entries are
-- labeled with their localized names, so a script that navigated by text would find them in
-- English and nowhere else.
---@param bot ScriptBot
---@param setName string
local function startPuzzleSet(bot, setName)
  local scene = gameState.findTopScene()
  if not scene or not scene.rootPuzzleSet then
    bot:fail("no puzzle menu to start " .. setName .. " from")
  end

  local indices = puzzleSetPath.findSetIndices(scene.rootPuzzleSet, setName)
  if not indices then
    bot:fail("no puzzle set named " .. setName)
  end

  -- Set on the slider as well as in the config so the menu does not decide the level has been
  -- changed and write the config file out behind them.
  local level = cpuRun.getNumberArg(bot, "level", MISSION_LEVEL)
  config.puzzle_level = level
  if scene.levelSlider then
    scene.levelSlider:setValue(level)
  end

  local startIndex = cpuRun.getNumberArg(bot, "puzzle", 1)
  scene.currentPuzzleSetIndices = indices
  scene:startGame(scene.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(scene.rootPuzzleSet, indices, startIndex))
end

-- Training's menu asks for the block before it opens character select, so the first match starts
-- from the menu and every match after it from character select, which is where a finished game
-- returns to.
---@param bot ScriptBot
---@param sceneName string
local function startTraining(bot, sceneName)
  if sceneName == "TrainingMenuScene" then
    local width = cpuRun.getNumberArg(bot, "width", TRAINING_WIDTH)
    local height = cpuRun.getNumberArg(bot, "height", TRAINING_HEIGHT)
    gameState.getTopScene():goToCharacterSelect(nil, width, height)
    bot:waitForScene("CharacterSelectVsSelfScene", menus.SCENE_FRAMES)
  end
  readyUp(bot, "CharacterSelectVsSelfScene")
end

-- Challenge mode's menu asks for the difficulty before it opens character select, and every stage
-- after the first starts from character select. The level is the stage's own, so it is left alone.
---@param bot ScriptBot
---@param sceneName string
local function startChallenge(bot, sceneName)
  if sceneName == "ChallengeModeMenuScene" then
    gameState.getTopScene():goToCharacterSelect(cpuRun.getNumberArg(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY))
    bot:waitForScene("CharacterSelectChallengeScene", menus.SCENE_FRAMES)
  end
  menus.readyUp(bot, "CharacterSelectChallengeScene")
end

-- Ends the watch when a stack is not playing the level it was put on, so a match is never watched
-- with its number right and its colors, speed and health from another level.
---@param bot ScriptBot
local function checkLevel(bot)
  local level = cpuRun.getNumberArg(bot, "level", STANDARD_LEVEL)
  local match = GAME.battleRoom and GAME.battleRoom.match
  for index, stack in ipairs(match and match.stacks or {}) do
    local mismatch = levelPreset.findMismatch(stack.engine.levelData, level)
    if mismatch then
      bot:fail("player " .. index .. ": " .. mismatch)
    end
  end
end

-- Whether a challenge run is over: every stage beaten, or more continues spent than the watch allows.
---@param bot ScriptBot
---@return string? verdict nil while the run goes on
local function findChallengeEnd(bot)
  local room = GAME.battleRoom
  local state = ScriptRunner.getRoomState(room)
  if state.continues == nil then
    return nil
  end
  if state.challengeComplete then
    return string.format("challenge cleared on %d continues", state.continues)
  end
  if state.continues > cpuRun.getNumberArg(bot, "continues", cpuRun.CHALLENGE_CONTINUES) then
    return string.format("out of continues at stage %d of %d", state.challengeStage, #room.stages)
  end

  return nil
end

-- Local two player versus opens on character select, where each player claims a keyboard
---@param bot ScriptBot
local function openLocalVersus(bot)
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2pScene", menus.SCENE_FRAMES)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap, menus.PLAYER_KEYS[2].swap})
end

-- Every local versus match starts from character select with both players at the level
---@param bot ScriptBot
local function startLocalVersus(bot)
  for _, player in ipairs(GAME.battleRoom.players) do
    levelPreset.hold(player, cpuRun.getNumberArg(bot, "level", STANDARD_LEVEL))
  end
  menus.readyPlayers(bot, 2, "GameBaseScene")
end

-- What each mode needs: the main menu entry that opens it or the function that does, the setup screen it lands on, the scene
-- its matches run in, how a match is started from that setup screen, and, where a finished match
-- returns somewhere other than the setup screen, the screen it returns to. holdsLevel marks the
-- modes played at --level, whose stacks are checked against that level's preset.
local MODES = {
  timeattack = {holdsLevel = true, entry = "mm_1_time", setup = "TimeAttackMenuScene", game = "TimeAttackGameScene", start = readyUp},
  endless = {holdsLevel = true, entry = "mm_1_endless", setup = "EndlessMenuScene", game = "EndlessGameScene", start = readyUp},
  vs = {holdsLevel = true, entry = "mm_1_vs", setup = "CharacterSelectVsSelfScene", game = "VsSelfGameScene", start = readyUp},
  training = {holdsLevel = true, entry = "mm_1_training", setup = "TrainingMenuScene", rematch = "CharacterSelectVsSelfScene",
              game = menus.getTrainingGameSceneName(), start = startTraining},
  challenge = {entry = "mm_1_challenge_mode", setup = "ChallengeModeMenuScene", rematch = "CharacterSelectChallengeScene",
               game = "Game1pChallengeScene", start = startChallenge, over = findChallengeEnd},
  ["local"] = {holdsLevel = true, open = openLocalVersus, setup = "CharacterSelect2pScene", game = "GameBaseScene",
               start = startLocalVersus},
  missions = {
    entry = "mm_1_puzzle",
    setup = "PuzzleMenuScene",
    game = "PuzzleGameScene",
    start = function(bot)
      -- the puzzle menu needs a claimed device before it will start anything, and the overlay that
      -- claims one wants a button held rather than tapped
      bot:repeatUntil(function()
        bot:press("return", 20)
      end, function(state)
        return state.hasDevice == true
      end, 20, 30)
      startPuzzleSet(bot, bot:getArg("set", MISSION_SET))
    end,
  },
}
MODES.vsself = MODES.vs
MODES.puzzle = MODES.missions
MODES.puzzles = MODES.missions

return function(bot)
  local modeName = bot:getArg("mode", "timeattack")
  local mode = MODES[modeName]
  if not mode then
    bot:fail("no mode called " .. modeName .. " to watch a CPU in")
  end
  -- for this game only: a choice written to the config would still be seated the next time it opens
  if not CpuProvider.setSelection(bot:getArg("cpu"), false) then
    bot:fail("no CPU named " .. bot:getArg("cpu") .. " to seat")
  end
  if bot:getArg("plays") and not CpuProvider.setPlays(bot:getArg("plays"), false) then
    bot:fail("the CPU cannot play as " .. bot:getArg("plays") .. ", expected all or a player number")
  end
  if bot:getArg("strength") and not CpuProvider.setDifficulty(bot:getArg("strength"), false) then
    bot:fail("no CPU difficulty called " .. bot:getArg("strength"))
  end
  bot:log("watching " .. CpuProvider.selection() .. " at " .. CpuProvider.difficulty() .. " play " .. mode.setup)

  if mode.open then
    mode.open(bot)
  else
    menus.openMainMenuEntry(bot, mode.entry, mode.setup)
  end

  local matchNumber = 0
  while true do
    -- Only from the setup screen, because not every mode goes back to one. A puzzle that has been
    -- solved sets the next puzzle up itself and leaves the game sitting in PuzzleGameScene.
    if bot:getSceneName() == mode.setup or bot:getSceneName() == mode.rematch then
      mode.start(bot, bot:getSceneName())
    end

    bot:waitForScene(mode.game, menus.SCENE_FRAMES)
    matchNumber = matchNumber + 1
    bot:log(string.format("match %d started on frame %d", matchNumber, bot:getFrame()))
    if mode.holdsLevel then
      checkLevel(bot)
    end
    if bot:getArg("shot") then
      bot:waitSeconds(tonumber(bot:getArg("shot")))
      bot:log("screenshot at " .. tostring(bot:takeShot("watch")))
      return
    end
    -- the check that the client ends a puzzle where the headless commands say it does
    if bot:getArg("solution") and matchNumber == 1 then
      local scene = gameState.findTopScene()
      local puzzle = scene and scene.getCurrentPuzzle and scene:getCurrentPuzzle()
      -- the file holds the solution compressed; the scene plays the inputs it decompresses to
      if puzzle and puzzle.solution and scene:playPuzzleSolution(InputCompression.decompressInputString2(puzzle.solution)) then
        bot:log("playing the recorded solution")
        bot:waitSeconds(1)
        bot:waitForScene(mode.game, menus.SCENE_FRAMES)
      else
        bot:log("no recorded solution to play")
      end
    end

    bot:waitForMatchEnd()
    -- the game over screen holds for a moment before it will take a key
    bot:waitSeconds(1.5)
    local scene = gameState.findTopScene()
    bot:log(string.format("match %d ended on frame %d: %s", matchNumber, bot:getFrame(),
                          tostring(scene and scene.text or "no verdict")))

    -- a puzzle moves on to the next puzzle and everything else returns to its setup screen, so press
    -- until the game itself has left rather than assume which
    while bot:getSceneName() == mode.game and bot:hasMatchEnded() do
      bot:tapSelect(30)
    end
    -- Watched again from the start: the next puzzle is set up by now, so it is left through its pause menu
    -- for the setup screen, where the start puzzle is chosen again.
    if bot:getArg("repeat") and bot:getSceneName() == mode.game then
      bot:waitForState(function(state)
        return state.matchEnded == false
      end, menus.SCENE_FRAMES)
      menus.abortMatch(bot, mode.setup)
    end
    local verdict = mode.over and mode.over(bot)
    if verdict then
      bot:log(verdict)
      return
    end
  end
end
