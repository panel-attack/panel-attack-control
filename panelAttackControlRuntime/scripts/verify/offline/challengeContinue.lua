--- Continue the Challenge Mode run a quit game left
--- Checks the menu offers to continue the easiest difficulty's run with the expected continues spent,
--- continues it, checks leaving its stage warns that it counts as a loss, and leaves to count it.
--- @arg continues  How many continues the run should have spent, 1 by default
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.verify.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local DIFFICULTY = 1

return function(bot)
  local continues = tonumber(bot:arg("continues")) or 1
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  bot:log(challengeRuns.describe(DIFFICULTY))
  local run = challengeRuns.savedRun(DIFFICULTY)
  if not run or run.stageIndex ~= 1 or run:getContinues() ~= continues then
    bot:fail("the menu should offer stage 1 with " .. continues .. " continues: " .. challengeRuns.describe(DIFFICULTY))
  end
  if not bot:selectEntry("challenge_continue", {exact = true}) then
    bot:fail("the menu does not offer to continue, highlighted: " .. tostring(bot:selectedText()))
  end
  bot:shot("continue-offered")

  bot:tap("z", 20)
  bot:waitForScene("CharacterSelectChallenge", 60)
  menus.claimDevices(bot, {"z"})
  if bot:state().continues ~= continues then
    bot:fail("the continued run should carry " .. continues .. " continues: " .. bot:stateSummary())
  end

  menus.startMatch(bot, "CharacterSelectChallenge", "Game1pChallenge")
  menus.checkClockRuns(bot)
  bot:tap("escape", 20)
  menus.chooseEntry(bot, "leave", true)
  if bot:scene() ~= "Game1pChallenge" or not bot:selectEntry("leave", {exact = true}) then
    bot:fail("leaving the stage did not warn first: " .. bot:stateSummary())
  end
  bot:shot("leave-warning")
  bot:tap("z", 20)
  bot:waitForScene("CharacterSelectChallenge", menus.SCENE_FRAMES)
  if bot:state().continues ~= continues + 1 then
    bot:fail("leaving the stage should cost a continue: " .. bot:stateSummary())
  end
  bot:log(challengeRuns.describe(DIFFICULTY))

  menus.leaveSetup(bot, "CharacterSelectChallenge")
  bot:quit()
end
