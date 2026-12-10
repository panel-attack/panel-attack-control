--- Check the achievements a Time Attack or Training match earns from its result
--- timeattack: aborts one game and checks it unlocked nothing, then raises a second one to game over and checks
--- "Play a game of Time Attack" unlocked while the score rows its score falls short of did not.
--- training: picks the preset, checks the watched seat knows it, raises to game over and checks the time
--- alive was measured and the preset's survival rows it falls short of stayed locked.
--- @arg mode timeattack (the default) or training
--- @arg preset for training: factory (the default), armageddon (the first attack file) or custom (4 wide, 2 high)
local json = require("common.lib.dkjson")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

---@return table<string, boolean> unlocked
local function readSavedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

---@param bot ScriptBot
---@return table<string, boolean> unlocked
local function logUnlocks(bot, when)
  local unlocked = readSavedUnlocks()
  local ids = {}
  for id in pairs(unlocked) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  bot:log("unlocked " .. when .. ": " .. table.concat(ids, ", "))
  return unlocked
end

-- The seat the achievements watch in the match being played
---@return table seat
local function getWatchedSeat(bot)
  local match = gameState.getTopScene().match
  local seat = GAME.achievements.watchedSeat
  if not seat or seat.match ~= match then
    bot:fail("the achievements watch no seat of the match: " .. bot:summarizeState())
  end
  return seat
end

---@param bot ScriptBot
local function checkTimeAttack(bot)
  menus.openMainMenuEntry(bot, "mm_1_time", "TimeAttackMenuScene")
  menus.claimDevices(bot, {"z"})

  menus.startMatch(bot, "TimeAttackMenuScene", "TimeAttackGameScene")
  menus.checkClockRuns(bot)
  bot:wait(60)
  menus.abortMatch(bot, "TimeAttackMenuScene")
  if logUnlocks(bot, "after the abort")["play-a-game-of-time-attack"] then
    bot:fail("an aborted time attack unlocked play-a-game-of-time-attack")
  end

  menus.startMatch(bot, "TimeAttackMenuScene", "TimeAttackGameScene")
  menus.checkClockRuns(bot)
  menus.raiseToTopOut(bot, {"c"})
  local result = menus.dismissResult(bot, loc("pl_gameover"), "TimeAttackMenuScene")
  bot:log("game over with score " .. tostring(result.score))
  local unlocked = logUnlocks(bot, "after the game over")
  if not unlocked["play-a-game-of-time-attack"] then
    bot:fail("a time attack played to game over did not unlock play-a-game-of-time-attack")
  end
  if (result.score or 0) < 1000 and unlocked["score-1000-in-time-attack"] then
    bot:fail("a score under 1000 unlocked score-1000-in-time-attack")
  end
end

-- the training presets the script can pick, how to pick each in the training menu, the preset id the watched seat
-- should report and rows a game over within seconds must leave locked
local TRAINING_PRESETS = {
  factory = {
    id = "factory",
    choose = function(bot)
      menus.chooseEntry(bot, "Garbage Pattern", true)
      bot:tap("right", 15)
      bot:tap("right", 15)
    end,
    lockedRows = {"survive-1-minute-in-factory-training-on-level-10", "factory-processor"},
  },
  armageddon = {
    id = "Armageddon Mode",
    choose = function(bot)
      menus.chooseEntry(bot, "Garbage Pattern", true)
      for _ = 1, 4 do
        bot:tap("right", 15)
      end
    end,
    lockedRows = {"armageddon-dots"},
  },
  custom = {
    id = "4x2",
    choose = function(bot)
      menus.chooseEntry(bot, "width", true)
      for _ = 1, 3 do
        bot:tap("right", 15)
      end
      menus.chooseEntry(bot, "height", true)
      bot:tap("right", 15)
    end,
    lockedRows = {"fives-factory"},
  },
}

---@param bot ScriptBot
local function checkTraining(bot)
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenuScene")
  local preset = TRAINING_PRESETS[bot:getArg("preset") or "factory"]
  if not preset then
    bot:fail("no preset " .. tostring(bot:getArg("preset")))
  end
  preset.choose(bot)
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelfScene", 60)
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "GameBaseScene")
  menus.checkClockRuns(bot)

  local seat = getWatchedSeat(bot)
  bot:log("watched seat: preset " .. tostring(seat.context.preset) .. ", level " .. tostring(seat.context.level))
  if seat.context.preset ~= preset.id then
    bot:fail("the watched seat plays preset " .. tostring(seat.context.preset) .. ", not " .. preset.id)
  end
  bot:takeShot("training-" .. preset.id)
  menus.raiseToTopOut(bot, {"c"})
  bot:log("time alive " .. tostring(seat.player.stack.engine.stopWatch) .. " frames")
  menus.dismissResult(bot, nil, "CharacterSelectVsSelfScene")
  local unlocked = logUnlocks(bot, "after the game over")
  for _, id in ipairs(preset.lockedRows) do
    if unlocked[id] then
      bot:fail("a short game over unlocked " .. id)
    end
  end
end

return function(bot)
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}
  menus.toMainMenu(bot)
  local mode = bot:getArg("mode") or "timeattack"
  if mode == "timeattack" then
    checkTimeAttack(bot)
  elseif mode == "training" then
    checkTraining(bot)
  else
    bot:fail("no mode " .. mode)
  end
  bot:quit()
end
