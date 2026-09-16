--- Seat a CPU and walk the game into a mode so it can be watched playing, match after match
--- Runs until the game is closed or the timeout ends it. The CPU plays through the same input path a person's keyboard uses.
--- @required cpu  A folder under common/engine/computerPlayers, or two separated by a comma for a seat each
--- @arg mode  timeattack, endless, vs, training or missions, timeattack by default
--- @arg plays  The seat the CPU takes: all, or a player number
--- @arg level  The level a match is played at, 10 by default
--- @arg set  The puzzle set missions plays, the mission set by default
--- @arg puzzle  The puzzle of the set to start at, 1 by default
--- @arg width  How wide training's blocks are, 6 by default
--- @arg height  How tall training's blocks are, 12 by default
--- @flag solution  Play the first puzzle's recorded solution through the client instead of the CPU
local CpuProvider = require("client.src.debug.CpuProvider")
local InputCompression = require("common.data.InputCompression")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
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
  GAME.localPlayer:setLevel(cpuRun.number(bot, "level", STANDARD_LEVEL))
  menus.readyUp(bot, sceneName)
end

-- Starts a puzzle set from the menu rather than walking the cursor onto it. The set entries are
-- labelled with their localized names, so a script that navigated by text would find them in
-- English and nowhere else.
---@param bot ScriptBot
---@param setName string
local function startPuzzleSet(bot, setName)
  local scene = gameState.currentScene()
  if not scene or not scene.rootPuzzleSet then
    bot:fail("no puzzle menu to start " .. setName .. " from")
  end

  local indices = puzzleSetPath.indicesOf(scene.rootPuzzleSet, setName)
  if not indices then
    bot:fail("no puzzle set named " .. setName)
  end

  -- Set on the slider as well as in the config so the menu does not decide the level has been
  -- changed and write the config file out behind them.
  local level = cpuRun.number(bot, "level", MISSION_LEVEL)
  config.puzzle_level = level
  if scene.levelSlider then
    scene.levelSlider:setValue(level)
  end

  local startIndex = cpuRun.number(bot, "puzzle", 1)
  scene.currentPuzzleSetIndices = indices
  scene:startGame(scene.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(scene.rootPuzzleSet, indices, startIndex))
end

-- Training's menu asks for the block before it opens character select, so the first match starts
-- from the menu and every match after it from character select, which is where a finished game
-- returns to.
---@param bot ScriptBot
---@param sceneName string
local function startTraining(bot, sceneName)
  if sceneName == "TrainingMenu" then
    local width = cpuRun.number(bot, "width", TRAINING_WIDTH)
    local height = cpuRun.number(bot, "height", TRAINING_HEIGHT)
    gameState.currentScene():goToCharacterSelect(nil, width, height)
    bot:waitForScene("CharacterSelectVsSelf", menus.SCENE_FRAMES)
  end
  readyUp(bot, "CharacterSelectVsSelf")
end

-- What each mode needs: the main menu entry that opens it, the setup screen it lands on, the scene
-- its matches run in, how a match is started from that setup screen, and, where a finished match
-- returns somewhere other than the setup screen, the screen it returns to.
local MODES = {
  timeattack = {entry = "mm_1_time", setup = "TimeAttackMenu", game = "TimeAttackGame", start = readyUp},
  endless = {entry = "mm_1_endless", setup = "EndlessMenu", game = "EndlessGame", start = readyUp},
  vs = {entry = "mm_1_vs", setup = "CharacterSelectVsSelf", game = "VsSelfGame", start = readyUp},
  training = {entry = "mm_1_training", setup = "TrainingMenu", rematch = "CharacterSelectVsSelf", game = "GameBase",
              start = startTraining},
  missions = {
    entry = "mm_1_puzzle",
    setup = "PuzzleMenu",
    game = "PuzzleGame",
    start = function(bot)
      -- the puzzle menu needs a claimed device before it will start anything, and the overlay that
      -- claims one wants a button held rather than tapped
      bot:repeatUntil(function()
        bot:press("return", 20)
      end, function(state)
        return state.hasDevice == true
      end, 20, 30)
      startPuzzleSet(bot, bot:arg("set", MISSION_SET))
    end,
  },
}
MODES.vsself = MODES.vs
MODES.puzzle = MODES.missions
MODES.puzzles = MODES.missions

return function(bot)
  local modeName = bot:arg("mode", "timeattack")
  local mode = MODES[modeName]
  if not mode then
    bot:fail("no mode called " .. modeName .. " to watch a CPU in")
  end
  -- for this game only: a choice written to the config would still be seated the next time it opens
  if not CpuProvider.setSelection(bot:arg("cpu"), false) then
    bot:fail("no CPU named " .. bot:arg("cpu") .. " to seat")
  end
  if bot:arg("plays") and not CpuProvider.setPlays(bot:arg("plays"), false) then
    bot:fail("the CPU cannot play as " .. bot:arg("plays") .. ", expected all or a player number")
  end
  bot:log("watching " .. CpuProvider.selection() .. " play " .. mode.setup)

  menus.openMainMenuEntry(bot, mode.entry, mode.setup)

  local matchNumber = 0
  while true do
    -- Only from the setup screen, because not every mode goes back to one. A puzzle that has been
    -- solved sets the next puzzle up itself and leaves the game sitting in PuzzleGame.
    if bot:scene() == mode.setup or bot:scene() == mode.rematch then
      mode.start(bot, bot:scene())
    end

    bot:waitForScene(mode.game, menus.SCENE_FRAMES)
    matchNumber = matchNumber + 1
    bot:log(string.format("match %d started on frame %d", matchNumber, bot:frame()))
    -- the check that the client ends a puzzle where the headless commands say it does
    if bot:arg("solution") and matchNumber == 1 then
      local scene = gameState.currentScene()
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
    local scene = gameState.currentScene()
    bot:log(string.format("match %d ended on frame %d: %s", matchNumber, bot:frame(),
                          tostring(scene and scene.text or "no verdict")))

    -- a puzzle moves on to the next puzzle and everything else returns to its setup screen, so press
    -- until the game itself has left rather than assume which
    while bot:scene() == mode.game and bot:matchEnded() do
      bot:tap("return", 30)
    end
  end
end
