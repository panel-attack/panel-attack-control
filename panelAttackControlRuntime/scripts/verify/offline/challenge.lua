--- Play Challenge mode: lose a stage, then abort the retry
--- Picks the difficulty next to the one played last, loses stage one by topping out and checks it costs a continue, aborts the retry
--- from the pause menu and checks that costs another, then leaves to the main menu.
local ChallengeMode = require("client.src.ChallengeMode")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Fails unless the challenge is still on its first stage with this many continues spent
---@param bot ScriptBot
---@param continues integer
---@param what string
local function checkProgress(bot, continues, what)
  local state = bot:getState()
  if state.challengeStage ~= 1 or state.continues ~= continues then
    bot:fail(what .. " should leave stage 1 with " .. continues .. " continues: " .. bot:summarizeState())
  end
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")

  -- the save keeps the last difficulty played, which may already be the top one
  local difficulty = challengeRuns.getPickedDifficulty()
  local step = difficulty < ChallengeMode.numDifficulties and 1 or -1
  challengeRuns.pickDifficulty(bot, difficulty + step)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  local startedDifficulty = gameState.getBattleRoom().difficulty
  if startedDifficulty ~= difficulty + step then
    bot:fail("the challenge started on difficulty " .. tostring(startedDifficulty) .. ", not " .. difficulty + step)
  end
  menus.claimDevices(bot, {"z"})
  checkProgress(bot, 0, "starting the challenge")
  bot:takeShot("challenge-select")

  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  menus.checkClockRuns(bot)
  menus.raiseToTopOut(bot, {"c"})
  local result = menus.dismissResult(bot, nil, "CharacterSelectChallengeScene")
  bot:log("stage 1 result: " .. tostring(result.resultText))
  checkProgress(bot, 1, "losing stage 1")

  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  menus.checkClockRuns(bot)
  menus.abortMatch(bot, "CharacterSelectChallengeScene")
  checkProgress(bot, 2, "aborting the retry")

  menus.leaveSetup(bot, "CharacterSelectChallengeScene")
  bot:quit()
end
