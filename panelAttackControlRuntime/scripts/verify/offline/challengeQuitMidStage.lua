--- Start a Challenge Mode stage and stay in it
--- Starts a new run of the easiest difficulty, starts its first stage and leaves the game in the running
--- match, so the game can be force quit mid-stage.
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local DIFFICULTY = 1

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  menus.claimDevices(bot, {"z"})

  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  menus.checkClockRuns(bot)
  bot:log(challengeRuns.describe(DIFFICULTY))
  if bot:getState().continues ~= 0 then
    bot:fail("a stage being played should not cost a continue yet: " .. bot:summarizeState())
  end
  bot:takeShot("stage-running")
  bot:quit()
end
