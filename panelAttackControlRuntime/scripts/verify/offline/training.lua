--- Play Training with a preset garbage pattern and a custom one
--- Steps the garbage pattern, checks moving the width slider switches it back to Custom, plays a match
--- against the preset to game over, then leaves through the training menu to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local PATTERN = "Garbage Pattern"

-- Plays one training match from the training menu's go entry back to character select's leave
---@param bot ScriptBot
local function playMatch(bot)
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelf", 60)
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelf", "GameBase")
  menus.checkClockRuns(bot)
  bot:shot("training-match")
  menus.topOut(bot, {"c"})
  local result = menus.dismissResult(bot, nil, "CharacterSelectVsSelf")
  bot:log("training result: " .. tostring(result.resultText))
  menus.leaveSetup(bot, "CharacterSelectVsSelf", "TrainingMenu")
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenu")

  if not bot:selectEntry(PATTERN, {exact = true}) then
    bot:fail("no " .. PATTERN .. " entry: " .. tostring(bot:selectedText()))
  end
  if bot:entryValue() ~= nil then
    bot:fail("the garbage pattern does not start on Custom")
  end
  bot:tap("right", 15)
  bot:tap("right", 15)
  if bot:entryValue() == nil then
    bot:fail("stepping the garbage pattern right stayed on Custom")
  end

  if not bot:selectEntry("width", {exact = true}) then
    bot:fail("no width entry: " .. tostring(bot:selectedText()))
  end
  local width = bot:entryValue()
  bot:tap("right", 15)
  if bot:entryValue() ~= width + 1 then
    bot:fail("the width slider did not move from " .. tostring(width) .. " to " .. tostring(width + 1))
  end
  bot:selectEntry(PATTERN, {exact = true})
  if bot:entryValue() ~= nil then
    bot:fail("moving the width slider did not switch the garbage pattern back to Custom")
  end
  bot:tap("right", 15)
  bot:shot("training-menu")

  playMatch(bot)
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenu", 60)
  bot:quit()
end
