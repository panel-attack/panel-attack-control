--- Play Challenge mode: lose a stage, then abort the retry
--- Steps the difficulty, loses stage one by topping out and checks it costs a continue, aborts the retry
--- from the pause menu and checks that costs another, then leaves to the main menu.
local ChallengeMode = require("client.src.ChallengeMode")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Fails unless the challenge is still on its first stage with this many continues spent
---@param bot ScriptBot
---@param continues integer
---@param what string
local function checkProgress(bot, continues, what)
  local state = bot:state()
  if state.challengeStage ~= 1 or state.continues ~= continues then
    bot:fail(what .. " should leave stage 1 with " .. continues .. " continues: " .. bot:stateSummary())
  end
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")

  if not bot:selectEntry("difficulty", {exact = true}) then
    bot:fail("no difficulty entry: " .. tostring(bot:selectedText()))
  end
  -- the save keeps the last difficulty played, which may already be the top one
  local difficulty = bot:entryValue()
  local step = difficulty < ChallengeMode.numDifficulties and 1 or -1
  bot:tap(step > 0 and "right" or "left", 15)
  if bot:entryValue() ~= difficulty + step then
    bot:fail("the difficulty did not step from " .. tostring(difficulty) .. " to " .. tostring(difficulty + step))
  end
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallenge", 60)
  menus.claimDevices(bot, {"z"})
  checkProgress(bot, 0, "starting the challenge")
  bot:shot("challenge-select")

  menus.startMatch(bot, "CharacterSelectChallenge", "Game1pChallenge")
  menus.checkClockRuns(bot)
  menus.topOut(bot, {"c"})
  local result = menus.dismissResult(bot, nil, "CharacterSelectChallenge")
  bot:log("stage 1 result: " .. tostring(result.resultText))
  checkProgress(bot, 1, "losing stage 1")

  menus.startMatch(bot, "CharacterSelectChallenge", "Game1pChallenge")
  menus.checkClockRuns(bot)
  menus.abortMatch(bot, "CharacterSelectChallenge")
  checkProgress(bot, 2, "aborting the retry")

  menus.leaveSetup(bot, "CharacterSelectChallenge")
  bot:quit()
end
