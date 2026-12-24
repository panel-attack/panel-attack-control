--- Leave a Challenge Mode stage, then continue the run it left
--- Starts a new run of the difficulty the menu picks and leaves its first stage, which costs a continue. Back on the Challenge Mode
--- menu, checks it offers to continue that run with the continue spent, continues it, checks leaving its stage warns that it
--- counts as a loss, and leaves to count it.
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Leaves the running stage through its pause menu, checking the warning that leaving counts as a loss, and fails unless it
-- cost a continue
---@param bot ScriptBot
---@param continues integer the continues spent before leaving
---@param difficulty integer the run's difficulty
local function leaveStage(bot, continues, difficulty)
  bot:tap(menus.PLAYER_KEYS[1].start, 20)
  menus.chooseEntry(bot, "leave", true)
  if bot:getSceneName() ~= "Game1pChallengeScene" or not bot:selectEntry("leave", {exact = true}) then
    bot:fail("leaving the stage did not warn first: " .. bot:summarizeState())
  end
  bot:takeShot("leave-warning-" .. continues)
  bot:tapSelect(20)
  bot:waitForScene("CharacterSelectChallengeScene", menus.SCENE_FRAMES)
  if bot:getState().continues ~= continues + 1 then
    bot:fail("leaving the stage should cost a continue: " .. bot:summarizeState())
  end
  bot:log(challengeRuns.describe(difficulty))
end

-- Starts the stage character select offers and checks its clock runs
---@param bot ScriptBot
local function playStage(bot)
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  menus.checkClockRuns(bot)
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  playStage(bot)
  -- starting the stage saved the run as the difficulty played last
  local difficulty = assert(GAME.challengeModeSave:getLastDifficulty(), "starting the stage saved no run")
  leaveStage(bot, 0, difficulty)
  menus.leaveSetup(bot, "CharacterSelectChallengeScene")

  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  bot:log(challengeRuns.describe(difficulty))
  local run = challengeRuns.getSavedRun(difficulty)
  if not run or run.stageIndex ~= 1 or run:getContinues() ~= 1 then
    bot:fail("the menu should offer stage 1 with 1 continue: " .. challengeRuns.describe(difficulty))
  end
  if not challengeRuns.selectContinue(bot) then
    bot:fail("the menu does not offer to continue, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:takeShot("continue-offered")

  bot:tapSelect(20)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  if bot:getState().continues ~= 1 then
    bot:fail("the continued run should carry 1 continue: " .. bot:summarizeState())
  end
  playStage(bot)
  leaveStage(bot, 1, difficulty)

  menus.leaveSetup(bot, "CharacterSelectChallengeScene")
  bot:quit()
end
