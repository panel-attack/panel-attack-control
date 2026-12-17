--- Play Training with a preset garbage pattern and a custom one
--- Steps the garbage pattern off the one it opens on, checks moving the width slider switches it back to Custom, plays a match
--- against the preset to game over, then leaves through the training menu to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- the garbage pattern row's title: its localization key, or the title older checkouts write as it is
local PATTERN_TITLES = {"training_garbage_pattern", "Garbage Pattern"}

-- Whether the garbage pattern entry's value is Custom: the menu screen's choice holds Custom's index, the first, and older
-- menus held no value on it
---@param value any
---@return boolean
local function isCustom(value)
  return value == nil or value == 1
end

-- Selects the garbage pattern row, failing the run when the menu has none
---@param bot ScriptBot
local function selectPattern(bot)
  for _, title in ipairs(PATTERN_TITLES) do
    if bot:selectEntry(title, {exact = true}) then
      return
    end
  end
  bot:fail("no garbage pattern entry: " .. tostring(bot:getSelectedEntryLabel()))
end

-- Plays one training match from the training menu's go entry back to character select's leave
---@param bot ScriptBot
local function playMatch(bot)
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelfScene", 60)
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelfScene", menus.getTrainingGameSceneName())
  menus.checkClockRuns(bot)
  bot:takeShot("training-match")
  menus.raiseToTopOut(bot, {"c"})
  local result = menus.dismissResult(bot, nil, "CharacterSelectVsSelfScene")
  bot:log("training result: " .. tostring(result.resultText))
  menus.leaveSetup(bot, "CharacterSelectVsSelfScene", "TrainingMenuScene")
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenuScene")

  selectPattern(bot)
  bot:tap("right", 15)
  bot:tap("right", 15)
  if isCustom(bot:getSelectedEntryValue()) then
    bot:fail("stepping the garbage pattern right stayed on Custom")
  end

  if not bot:selectEntry("width", {exact = true}) then
    bot:fail("no width entry: " .. tostring(bot:getSelectedEntryLabel()))
  end
  -- a picked pattern can leave the width at either end, so it moves toward the middle
  local width = bot:getSelectedEntryValue()
  local key, movedWidth = "right", width + 1
  if width > 1 then
    key, movedWidth = "left", width - 1
  end
  bot:tap(key, 15)
  if bot:getSelectedEntryValue() ~= movedWidth then
    bot:fail("the width slider did not move from " .. tostring(width) .. " to " .. tostring(movedWidth))
  end
  selectPattern(bot)
  if not isCustom(bot:getSelectedEntryValue()) then
    bot:fail("moving the width slider did not switch the garbage pattern back to Custom")
  end
  bot:tap("right", 15)
  bot:takeShot("training-menu")

  playMatch(bot)
  menus.leaveMenu(bot)
  bot:waitForScene("MainMenuScene", 60)
  bot:quit()
end
