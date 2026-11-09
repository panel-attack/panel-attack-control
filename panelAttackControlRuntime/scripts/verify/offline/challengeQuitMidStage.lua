--- Start a Challenge Mode stage and stay in it
--- Starts a new run of the easiest difficulty, starts its first stage and leaves the game in the running
--- match, so the game can be force quit mid-stage. verify/offline/challengeContinue checks what that cost.
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.verify.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local DIFFICULTY = 1

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallenge", 60)
  menus.claimDevices(bot, {"z"})

  menus.startMatch(bot, "CharacterSelectChallenge", "Game1pChallenge")
  menus.checkClockRuns(bot)
  bot:log(challengeRuns.describe(DIFFICULTY))
  if bot:state().continues ~= 0 then
    bot:fail("a stage being played should not cost a continue yet: " .. bot:stateSummary())
  end
  bot:shot("stage-running")
  bot:quit()
end
