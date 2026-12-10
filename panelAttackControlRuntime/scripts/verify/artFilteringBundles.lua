--- Open Vs Self character select with a character bundle and a stage bundle and log the filter of their prerendered icons
--- Picks the stage bundle in the stage selector, logs the filter (nearest or linear) and pixel size of the character
--- bundle's icon, the stage bundle's thumbnail and the theme's random character and random stage images, logs where
--- the character bundle's button and the stage selector are on the 1x canvas, and photographs character select.
--- @required character  id of the character bundle
--- @required stage  id of the stage bundle to pick in the stage selector
--- @arg scale  canvas scale the run has to be at, fails otherwise; any scale if left out
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")

local KEYS = menus.PLAYER_KEYS[1]

local function describe(name, texture)
  if not texture then
    return name .. ": none"
  end
  return string.format("%s: %s, %dx%d pixels at dpi scale %g", name, texture:getFilter(), texture:getPixelWidth(), texture:getPixelHeight(), texture:getDPIScale())
end

local function findElement(element, predicate)
  if predicate(element) then
    return element
  end
  for _, child in ipairs(element.children or {}) do
    local found = findElement(child, predicate)
    if found then
      return found
    end
  end
end

local function logRect(bot, name, element)
  if not element then
    bot:fail("no " .. name .. " on screen")
  end
  local x, y = element:getScreenPos()
  bot:log(string.format("rect %s %d %d %d %d", name, x, y, element.layoutRect.width, element.layoutRect.height))
end

local function pickStage(bot, stageId)
  menus.moveCursorTo(bot, "stageSelection", "left")
  bot:tap(KEYS.swap, 10)
  for _ = 1, #visibleStages + 2 do
    if GAME.localPlayer.settings.selectedStageId == stageId then
      break
    end
    bot:tap("right", 8)
  end
  bot:tap(KEYS.swap, 10)
  if GAME.localPlayer.settings.selectedStageId ~= stageId then
    bot:log("visible stages: " .. table.concat(visibleStages, ", "))
    bot:fail("the stage selector never reached " .. stageId .. ", it shows " .. tostring(GAME.localPlayer.settings.selectedStageId))
  end
end

return function(bot)
  local characterId = bot:getArg("character")
  local stageId = bot:getArg("stage")
  local scale = tonumber(bot:getArg("scale"))
  menus.toMainMenu(bot)
  bot:log("canvas scale " .. GAME.canvasXScale)
  if scale and GAME.canvasXScale ~= scale then
    bot:fail("the canvas is at " .. GAME.canvasXScale .. "x, not " .. scale .. "x")
  end

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {KEYS.swap})
  pickStage(bot, stageId)
  bot:wait(30)

  local theme = themes[config.theme]
  bot:log(describe("character bundle icon", characters[characterId].images.icon))
  bot:log(describe("stage bundle thumbnail", stages[stageId].images.thumbnail))
  bot:log(describe("theme random character", theme.images.IMG_random_character))
  bot:log(describe("theme random stage", theme.images.IMG_random_stage))

  local root = gameState.getTopScene().uiRoot
  logRect(bot, "character-bundle", findElement(root, function(e) return e.characterId == characterId end))
  logRect(bot, "stage-bundle", findElement(root, function(e) return e.image == stages[stageId].images.thumbnail end))
  bot:log(bot:summarizeState())
  bot:takeShot("character-select")
  bot:quit()
end
