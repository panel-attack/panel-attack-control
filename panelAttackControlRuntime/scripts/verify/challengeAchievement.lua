--- Check that completing a challenge unlocks its achievements in the running game
--- Opens Challenge Mode from the main menu on the easiest difficulty and reaches its character select, then hands
--- the run its last stage and records a win there through ChallengeMode:recordStageResult, since playing all ten stages
--- is out of reach for a script. Checks beat-breezy and its no-continues row were saved to achievements.json.
local json = require("common.lib.dkjson")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.verify.challengeRuns")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

---@return table<string, boolean> unlocked
local function savedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

return function(bot)
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenu")
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallenge", 60)
  menus.claimDevices(bot, {"z"})
  local challenge = GAME.battleRoom
  bot:log(string.format("difficulty %d, %d stages, %d continues", challenge.difficulty, #challenge.stages, challenge.continues))
  if challenge.difficulty ~= 1 then
    bot:fail("expected the easiest difficulty, got " .. tostring(challenge.difficulty))
  end

  challenge:setStage(#challenge.stages)
  challenge:recordStageResult({GAME.localPlayer}, 60 * 60)
  if not challenge.challengeComplete then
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
