-- Shares the Challenge Mode menu's saved runs between verification scripts.
---@class VerifyChallengeRuns
local challengeRuns = {}

local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Starts a new run of the selected difficulty, throwing away the unfinished one an earlier run left
---@param bot ScriptBot
function challengeRuns.startNewRun(bot)
  if not GAME.challengeModeSave then
    -- a game without saved runs starts every run from its one start entry
    menus.chooseEntry(bot, "go_", true)
    return
  end
  local menu = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  -- the menu keeps the picked difficulty itself, older menus on their difficulty stepper
  local difficulty = menu.difficulty or menu.difficultyStepper.value
  local hasRun = challengeRuns.savedRun(difficulty) ~= nil
  menus.chooseEntry(bot, "challenge_new_game", true)
  if hasRun then
    menus.chooseEntry(bot, "challenge_discard_run_confirm", true)
  end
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

return challengeRuns
