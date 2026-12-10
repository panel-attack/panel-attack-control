--- Pick a panel set in Vs Self character select, play a match and log the filter of every texture it draws with
--- Logs the canvas scale, then the filter (nearest or linear) and pixel size of the panel sheet, panel display icon,
--- character icon, portrait, garbage face and garbage prerender, and photographs character select and the match.
--- The character is whatever the profile's conf.json selects.
--- @required panels  id of the panel set to pick in the panel selector
--- @arg scale  canvas scale the run has to be at, fails otherwise; any scale if left out
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local KEYS = menus.PLAYER_KEYS[1]
-- long enough for the countdown to finish and panels to be on screen
local SETTLE_FRAMES = 240

local function describe(name, texture)
  if not texture then
    return name .. ": none"
  end
  local filter = texture:getFilter()
  return string.format("%s: %s, %dx%d pixels at dpi scale %g", name, filter, texture:getPixelWidth(), texture:getPixelHeight(),
                       texture:getDPIScale())
end

local function pickPanels(bot, panelId)
  menus.moveCursorTo(bot, "panelSelection", "left")
  bot:tap(KEYS.swap, 10)
  for _ = 1, 40 do
    if GAME.localPlayer.settings.panelId == panelId then
      break
    end
    bot:tap("right", 8)
  end
  bot:tap(KEYS.swap, 10)
  if GAME.localPlayer.settings.panelId ~= panelId then
    bot:fail("the panel selector never reached " .. panelId .. ", it shows " .. tostring(GAME.localPlayer.settings.panelId))
  end
end

local function logFilters(bot)
  local panelSet = panels[GAME.localPlayer.settings.panelId]
  local character = characters[GAME.localPlayer.settings.characterId]
  bot:log("panels " .. panelSet.id .. " (" .. panelSet.type .. ", " .. panelSet.size .. " canvas pixels per panel)")
  bot:log(describe("panel sheet", panelSet.sheets[1]))
  bot:log(describe("panel display icon", panelSet.displayIcons[1]))
  bot:log("character " .. character.id)
  bot:log(describe("character icon", character.images.icon))
  bot:log(describe("portrait", character.images.portrait))
  bot:log(describe("garbage face", character.images.face))
  bot:log(describe("garbage prerender 6x1", character.garbagePrerenders and character.garbagePrerenders[6][1]))
end

return function(bot)
  local panelId = bot:getArg("panels")
  local scale = tonumber(bot:getArg("scale"))
  menus.waitForMainMenu(bot)
  bot:log("canvas scale " .. GAME.canvasXScale)
  if scale and GAME.canvasXScale ~= scale then
    bot:fail("the canvas is at " .. GAME.canvasXScale .. "x, not " .. scale .. "x")
  end

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {KEYS.swap})
  pickPanels(bot, panelId)
  bot:takeShot("character-select")

  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  bot:wait(SETTLE_FRAMES)
  menus.checkClockRuns(bot)
  logFilters(bot)
  bot:log(bot:summarizeState())
  bot:takeShot("match")
  bot:quit()
end
