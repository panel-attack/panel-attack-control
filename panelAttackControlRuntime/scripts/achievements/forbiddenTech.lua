--- Check that a Whirlwind challenge run counts its insert swaps and that completing it without any unlocks Forbidden Tech
--- Chooses Whirlwind in the Challenge Mode menu, plays its last stage as a real match with no swaps until the stack tops
--- out, and checks the match end reported its insert swaps to the run. Winning a level 10 stage is out of reach for a
--- script, so the earlier stages and the run's last win are recorded through stand-in matches, as
--- achievements/challengeAchievement does. Checks forbidden-tech and beat-whirlwind were saved to achievements.json.
local achievements = require("tools.panelAttackControlRuntime.scripts.lib.achievements")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local WHIRLWIND = 6

---@param bot ScriptBot
local function chooseWhirlwind(bot)
  -- the menu remembers the difficulty last played, so it picks Whirlwind from wherever it starts
  challengeRuns.pickDifficulty(bot, WHIRLWIND)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
end

return function(bot)
  achievements.forgetUnlocks()

  local stageMeasurements
  local evaluate = GAME.achievements.evaluate
  GAME.achievements.evaluate = function(gameAchievements, measurements, context, mode)
    if context.event == nil and context.mode == "challenge" then
      stageMeasurements = measurements
    end
    return evaluate(gameAchievements, measurements, context, mode)
  end

  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  chooseWhirlwind(bot)
  menus.claimDevices(bot, {"z"})
  local challenge = GAME.battleRoom
  bot:log(string.format("difficulty %d, %d stages, run insert swaps %d", challenge.difficulty, #challenge.stages,
                        GAME.achievements.challengeRunInsertSwaps))
  if challenge.difficulty ~= WHIRLWIND then
    bot:fail("expected Whirlwind, got difficulty " .. tostring(challenge.difficulty))
  end

  challengeRuns.winToLastStage(challenge)
  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  menus.checkClockRuns(bot)
  bot:takeShot("whirlwind-last-stage")
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, nil, "CharacterSelectChallengeScene")
  GAME.achievements.evaluate = evaluate

  if not stageMeasurements or stageMeasurements.insertSwaps == nil then
    bot:fail("the stage's match end did not report its insert swaps")
    return
  end
  bot:log(string.format("stage insert swaps %d, run insert swaps %d, continues %d", stageMeasurements.insertSwaps,
                        GAME.achievements.challengeRunInsertSwaps, challenge.run:getContinues()))
  if GAME.achievements.challengeRunInsertSwaps ~= 0 then
    bot:fail("a stage played without swaps added insert swaps to the run")
  end

  challengeRuns.winStage(challenge)
  if not challenge.run.complete then
    bot:fail("winning the last stage did not complete the challenge: " .. bot:summarizeState())
  end
  local unlocked = achievements.readSavedUnlocks()
  bot:log("unlocked: " .. achievements.listUnlockedIds(unlocked))
  if not (unlocked["forbidden-tech"] and unlocked["beat-whirlwind-challenge-mode"]) then
    bot:fail("forbidden-tech and the whirlwind row were not unlocked")
  end
  bot:quit()
end
