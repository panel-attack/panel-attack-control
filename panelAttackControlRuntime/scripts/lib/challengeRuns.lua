-- Shares the Challenge Mode menu's saved runs between verification scripts.
---@class VerifyChallengeRuns
local challengeRuns = {}

local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- frames from a challenge stage's start to the end of its countdown
local COUNTDOWN_FRAMES = 190

-- The Challenge Mode menu, the scene on top
---@return table
local function challengeMenu()
  return GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
end

-- The difficulty the Challenge Mode menu has picked: the row of the difficulty opened or selected on a menu of difficulty rows,
-- else the difficulty the menu keeps itself or its stepper's value
---@return integer
function challengeRuns.pickedDifficulty()
  local menu = challengeMenu()
  local menuScreen = menu.menuScreen
  if menuScreen and menuScreen.pages then
    -- the difficulties are the first menu's rows, in order, and its page keeps the selection while a difficulty is open
    return menuScreen.pages[1].menu.selectedIndex
  elseif menuScreen then
    return menuScreen.selectedIndices[1] or menuScreen.menu.selectedIndex
  end
  return menu.difficulty or menu.difficultyStepper.value
end

-- Picks the difficulty on the Challenge Mode menu the way a player does: selects its row on a menu of difficulty rows, going back to
-- them first from a difficulty already opened, or steps an older menu's difficulty stepper to it
---@param bot ScriptBot
---@param difficulty integer
function challengeRuns.pickDifficulty(bot, difficulty)
  local menuScreen = challengeMenu().menuScreen
  if menuScreen then
    for _ = 1, #menuScreen.levels - 1 do
      bot:tap("escape", 20)
    end
  elseif not bot:selectEntry("difficulty", {exact = true}) then
    bot:fail("no difficulty entry: " .. tostring(bot:selectedText()))
  end
  local up, down = "up", "down"
  if not menuScreen then
    up, down = "left", "right"
  end
  for _ = 1, 20 do
    local picked = challengeRuns.pickedDifficulty()
    if picked == difficulty then
      return
    end
    bot:tap(picked > difficulty and up or down, 15)
  end
  bot:fail("could not pick difficulty " .. difficulty .. ", the menu is on " .. challengeRuns.pickedDifficulty())
end

-- Opens the picked difficulty's row on a menu of difficulty rows, where its Continue and New Game are; an older menu shows them
-- beside its difficulty stepper already
---@param bot ScriptBot
function challengeRuns.openPickedDifficulty(bot)
  local menuScreen = challengeMenu().menuScreen
  if menuScreen and #menuScreen.levels == 1 then
    bot:tap("z", 20)
  end
end

-- Starts a new run of the picked difficulty, throwing away the unfinished one an earlier run left
---@param bot ScriptBot
function challengeRuns.startNewRun(bot)
  if not GAME.challengeModeSave then
    -- a game without saved runs starts every run from its one start entry
    menus.chooseEntry(bot, "go_", true)
    return
  end
  challengeRuns.openPickedDifficulty(bot)
  local hasRun = challengeRuns.savedRun(challengeRuns.pickedDifficulty()) ~= nil
  menus.chooseEntry(bot, "challenge_new_game", true)
  if hasRun then
    menus.chooseEntry(bot, "challenge_discard_run_confirm", true)
  end
end

-- Highlights Continue of the picked difficulty's unfinished run, opening the difficulty first on a menu of difficulty rows
---@param bot ScriptBot
---@return boolean found
function challengeRuns.selectContinue(bot)
  challengeRuns.openPickedDifficulty(bot)
  return bot:selectEntry("challenge_continue", {exact = true})
end

-- The unfinished run of the difficulty as the game read it from its save
---@param difficulty integer
---@return table?
function challengeRuns.savedRun(difficulty)
  return GAME.challengeModeSave:getRun(difficulty)
end

-- A line for the log saying where the difficulty's unfinished run stands
---@param difficulty integer
---@return string
function challengeRuns.describe(difficulty)
  local run = challengeRuns.savedRun(difficulty)
  if not run then
    return "difficulty " .. difficulty .. " has no unfinished run"
  end
  local attempts = run.stages[run.stageIndex].attempts
  local lastAttempt = attempts[#attempts]
  return string.format("difficulty %d run: stage %d, %d continues, last attempt %s", difficulty, run.stageIndex, run:getContinues(),
                       lastAttempt and lastAttempt.result or "none")
end

-- Wins the run's stages up to its last one, so the next win completes it
---@param challenge ChallengeMode
function challengeRuns.winToLastStage(challenge)
  local run = challenge.run
  for _ = run.stageIndex, #run.stages - 1 do
    challengeRuns.winStage(challenge)
  end
end

-- Records a win of the run's current stage through the challenge, as a match the local player won would
---@param challenge ChallengeMode
function challengeRuns.winStage(challenge)
  local match = {
    getWinners = function() return {GAME.localPlayer} end,
    stacks = {{engine = {stopWatch = 60 * 60}}},
    engine = {aborted = false},
    panelSource = {seed = 1},
  }
  challenge:recordStageStart(match)
  challenge:recordStageResult(match)
end

-- Ends the running challenge stage in the player's favour by emptying the simulated opponent's health
---@param bot ScriptBot
function challengeRuns.defeatOpponent(bot)
  if not bot:waitForState(function(state)
    return (state.matchClock or 0) > COUNTDOWN_FRAMES
  end, 600) then
    bot:fail("the challenge stage never got past its countdown: " .. bot:stateSummary())
  end
  local scene = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  for _, stack in ipairs(scene.match.stacks) do
    local health = stack.engine.healthEngine
    if health then
      health.framesToppedOutToLose = 0
      health.currentLines = health.height
    end
  end
end

return challengeRuns
