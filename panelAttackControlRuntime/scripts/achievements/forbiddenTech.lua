--- Check that a Whirlwind challenge run counts its insert swaps and that completing it without any unlocks Forbidden Tech
--- Chooses Whirlwind in the Challenge Mode menu, plays its last stage as a real match with no swaps until the stack tops
--- out, and checks the match end reported its insert swaps to the run. Winning a level 10 stage is out of reach for a
--- script, so the earlier stages and the run's last win are recorded through stand-in matches, as
--- achievements/challengeAchievement does. Checks forbidden-tech and beat-whirlwind were saved to achievements.json.
local json = require("common.lib.dkjson")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local WHIRLWIND = 6

---@return table<string, boolean> unlocked
local function savedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

---@param bot ScriptBot
local function chooseWhirlwind(bot)
  if not bot:selectEntry("difficulty", {exact = true}) then
    bot:fail("no difficulty entry: " .. tostring(bot:selectedText()))
  end
  -- the menu remembers the difficulty last played, so step toward Whirlwind from wherever it starts
  local menu = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  for _ = 1, 20 do
    local difficulty = menu.difficultyStepper.value
    if difficulty == WHIRLWIND then
      break
    end
    bot:tap(difficulty < WHIRLWIND and "right" or "left", 8)
  end
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallenge", 60)
end

return function(bot)
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}

  local stageMeasurements
  local evaluate = GAME.achievements.evaluate
  GAME.achievements.evaluate = function(achievements, measurements, context, mode)
    if context.event == nil and context.mode == "challenge" then
      stageMeasurements = measurements
    end
    return evaluate(achievements, measurements, context, mode)
  end

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  chooseWhirlwind(bot)
  menus.claimDevices(bot, {"z"})
  local challenge = GAME.battleRoom
  bot:log(string.format("difficulty %d, %d stages, run insert swaps %d", challenge.difficulty, #challenge.stages,
                        GAME.achievements.challengeRunInsertSwaps))
  if challenge.difficulty ~= WHIRLWIND then
    bot:fail("expected Whirlwind, got difficulty " .. tostring(challenge.difficulty))
  end

  challengeRuns.winToLastStage(challenge)
  menus.startMatch(bot, "CharacterSelectChallenge", "Game1pChallenge")
  menus.checkClockRuns(bot)
  bot:shot("whirlwind-last-stage")
  menus.topOut(bot, {"c"})
  menus.dismissResult(bot, nil, "CharacterSelectChallenge")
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
    bot:fail("winning the last stage did not complete the challenge: " .. bot:stateSummary())
  end
  local unlocked = savedUnlocks()
  local ids = {}
  for id in pairs(unlocked) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  bot:log("unlocked: " .. table.concat(ids, ", "))
  if not (unlocked["forbidden-tech"] and unlocked["beat-whirlwind-challenge-mode"]) then
    bot:fail("forbidden-tech and the whirlwind row were not unlocked")
  end
  bot:quit()
end
