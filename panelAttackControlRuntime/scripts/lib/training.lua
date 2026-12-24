-- Reads and picks the training menu's garbage pattern the same way on every branch: the earlier menus' Garbage Pattern
-- entry holds the pattern itself, the one UI system's choice row the index of the picked choice, whose text names the
-- pattern
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")

local training = {}

-- The preset id of the pattern the highlighted Garbage Pattern entry shows
---@param bot ScriptBot
---@return string?
function training.getShownPatternPresetId(bot)
  local value = bot:getSelectedEntryValue()
  if type(value) == "table" then
    return value.presetId
  end
  local patternRow = gameState.getTopGameScene().menuScreen:getCurrentLevel().rows[1]
  local choice = patternRow.setting.choices[value]
  return choice and choice.text
end

-- Highlights the Garbage Pattern entry and moves it right until it shows the preset, failing when it never does
---@param bot ScriptBot
---@param presetId string
function training.choosePattern(bot, presetId)
  if not bot:selectEntry("Garbage Pattern", {exact = true}) then
    bot:fail("no Garbage Pattern entry")
  end
  for _ = 1, 10 do
    if training.getShownPatternPresetId(bot) == presetId then
      return
    end
    bot:tap("right", 15)
  end
  bot:fail("no " .. presetId .. " pattern, the entry shows " .. tostring(training.getShownPatternPresetId(bot)))
end

return training
