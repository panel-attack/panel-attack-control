--- Film Training Bronze at level 8 with the leftmost column covered, as a look for the Invisible Area mission
--- Opens Training through the menus, picks the Bronze pattern and level 8, then covers column 1 after the panels are
--- drawn, so its panels, garbage pieces and raising row are hidden while the cursor, frame and pop effects stay on top.
--- Holds no keys, so the stack fills and tops out. Writes a shot every few frames as shots/frame-NNNNN.png.
--- @arg seconds how long to film, default 12
--- @arg every frames between shots, default 3
-- The cover is a mock drawn by this command only; the game has no hidden column option yet.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local PlayerStack = require("client.src.PlayerStack")

local LEVEL = 8
local PRESET = "Bronze"
local COVER = {0.04, 0.04, 0.06, 1}

-- the column's left edge and width in the stack's own drawing units, as PlayerStack:drawPanels places panels
local COLUMN_X = 4
local PANEL_SIZE = 16
local FIELD_HEIGHT = 4 + 13 * PANEL_SIZE

local function coverLeftColumn()
  local drawPanels = PlayerStack.drawPanels
  PlayerStack.drawPanels = function(stack, ...)
    drawPanels(stack, ...)
    local r, g, b, a = love.graphics.getColor()
    love.graphics.setColor(COVER)
    local scale = stack.gfxScale
    love.graphics.rectangle("fill", COLUMN_X * scale, 0, PANEL_SIZE * scale, FIELD_HEIGHT * scale)
    love.graphics.setColor(r, g, b, a)
  end
end

---@param bot ScriptBot
local function chooseBronze(bot)
  if not bot:selectEntry("Garbage Pattern", {exact = true}) then
    bot:fail("no Garbage Pattern entry")
  end
  for _ = 1, 10 do
    local pattern = bot:getSelectedEntryValue()
    if pattern and pattern.presetId == PRESET then
      break
    end
    bot:tap("right", 15)
  end
  if (bot:getSelectedEntryValue() or {}).presetId ~= PRESET then
    bot:fail("no " .. PRESET .. " pattern")
  end
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelfScene", 60)
end

---@param bot ScriptBot
local function chooseLevel(bot)
  local level = bot:getState().level
  if level ~= LEVEL then
    menus.moveCursorTo(bot, "levelSelection", "left")
    menus.adjustSelection(bot, level < LEVEL and "right" or "left", math.abs(LEVEL - level))
  end
  if bot:getState().level ~= LEVEL then
    bot:fail("the level is " .. tostring(bot:getState().level))
  end
end

return function(bot)
  local seconds = tonumber(bot:getArg("seconds", "12"))
  local every = tonumber(bot:getArg("every", "3"))
  coverLeftColumn()
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenuScene")
  chooseBronze(bot)
  menus.claimDevices(bot, {"z"})
  chooseLevel(bot)
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "GameBaseScene")
  for frame = 1, seconds * 60 / every do
    bot:takeShot(string.format("frame-%05d", frame))
    -- parks the cursor on the hidden column a second in, so the clip shows it is drawn over the cover
    if frame >= 60 / every and frame < 60 / every + 3 then
      bot:tap("left", every)
    else
      bot:wait(every)
    end
    if bot:hasMatchEnded() then
      break
    end
  end
  bot:log("filmed Bronze level " .. LEVEL .. " with column 1 covered")
  bot:quit()
end
