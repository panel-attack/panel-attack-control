--- Check that completing a challenge unlocks its achievements in the running game
--- Opens Challenge Mode from the main menu on the easiest difficulty and reaches its character select, then hands
--- the run wins of every stage through ChallengeMode:recordStageResult, since playing all ten stages is out of reach for
--- a script. Checks beat-breezy and its no-continues row were saved to achievements.json.
local json = require("common.lib.dkjson")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.verify.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

---@return table<string, boolean> unlocked
local function savedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

-- The menu remembers the difficulty last played, which an earlier command in the same profile may have changed
---@param bot ScriptBot
local function chooseEasiest(bot)
  if not bot:selectEntry("difficulty", {exact = true}) then
    bot:fail("no difficulty entry: " .. tostring(bot:selectedText()))
  end
  local menu = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  for _ = 1, 20 do
    if menu.difficultyStepper.value == 1 then
      break
    end
    bot:tap("left", 8)
  end
end

return function(bot)
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  chooseEasiest(bot)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallenge", 60)
  menus.claimDevices(bot, {"z"})
  local challenge = GAME.battleRoom
  bot:log(string.format("difficulty %d, %d stages, %d continues", challenge.difficulty, #challenge.stages,
                        challenge.run:getContinues()))
  if challenge.difficulty ~= 1 then
    bot:fail("expected the easiest difficulty, got " .. tostring(challenge.difficulty))
  end

  challengeRuns.winToLastStage(challenge)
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
  if not (unlocked["beat-breezy-challenge-mode"] and unlocked["beat-breezy-challenge-mode-with-no-continues"]) then
    bot:fail("the breezy rows were not unlocked")
  end
  if unlocked["beat-windy-challenge-mode"] then
    bot:fail("a breezy run unlocked the windy row")
  end
  bot:quit()
end
