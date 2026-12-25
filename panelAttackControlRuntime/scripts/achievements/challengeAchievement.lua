--- Check that completing a challenge unlocks its achievements in the running game
--- Opens Challenge Mode from the main menu on the easiest difficulty and reaches its character select, then hands
--- the run wins of every stage through ChallengeMode:recordStageResult, since playing all ten stages is out of reach for
--- a script. Checks beat-breezy and its no-continues row were saved to achievements.json.
local achievements = require("tools.panelAttackControlRuntime.scripts.lib.achievements")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  achievements.forgetUnlocks()

  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  -- the menu remembers the difficulty last played, which an earlier command in the same profile may have changed
  challengeRuns.pickDifficulty(bot, 1)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  menus.claimDevices(bot, {"z"})
  local challenge = gameState.getBattleRoom()
  bot:log(string.format("difficulty %d, %d stages, %d continues", challenge.difficulty, #challenge.stages,
                        challenge.run:getContinues()))
  if challenge.difficulty ~= 1 then
    bot:fail("expected the easiest difficulty, got " .. tostring(challenge.difficulty))
  end

  challengeRuns.winToLastStage(challenge)
  challengeRuns.winStage(challenge)
  if not challenge.run.complete then
    bot:fail("winning the last stage did not complete the challenge: " .. bot:summarizeState())
  end

  local unlocked = achievements.readSavedUnlocks()
  bot:log("unlocked: " .. achievements.listUnlockedIds(unlocked))
  if not (unlocked["beat-breezy-challenge-mode"] and unlocked["beat-breezy-challenge-mode-with-no-continues"]) then
    bot:fail("the breezy rows were not unlocked")
  end
  if unlocked["beat-windy-challenge-mode"] then
    bot:fail("a breezy run unlocked the windy row")
  end
  bot:quit()
end
