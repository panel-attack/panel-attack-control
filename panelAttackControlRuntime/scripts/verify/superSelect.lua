--- Check holding select on a character super selects it, and a tap only selects it
--- Gives Magellan a stage of its own before Vs Self's character select builds its buttons, as no shipped character has
--- one, then puts the cursor on Magellan: a tap of the select key picks the character and leaves the stage, holding it
--- for most of a second picks the character's stage as well.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local CHARACTER = "PA_Magellan"
local KEYS = menus.PLAYER_KEYS[1]

local function findDescendant(element, predicate)
  if predicate(element) then
    return element
  end
  for _, child in ipairs(element.children or {}) do
    local found = findDescendant(child, predicate)
    if found then
      return found
    end
  end
end

-- a stage that is not a bundle and not the one the player has picked
local function findOtherStage(player)
  for _, id in ipairs(stageIds) do
    if stages[id] and not stages[id]:isBundle() and id ~= player.settings.selectedStageId then
      return id
    end
  end
end

local function putCursorOn(bot, scene, button)
  local cursor = scene.ui.cursors[1]
  for y = 1, scene.ui.grid.gridHeight do
    for x = 1, scene.ui.grid.gridWidth do
      local gridElement = cursor:getElementAt(y, x)
      if gridElement and gridElement.content == button then
        cursor:updatePosition(x, y, true)
        bot:wait(5)
        return
      end
    end
  end
  bot:fail("the cursor cannot reach the character button")
end

return function(bot)
  menus.toMainMenu(bot)
  local player = GAME.localPlayer
  local stage = findOtherStage(player)
  if not stage or not characters[CHARACTER] then
    bot:fail("no stage to give " .. CHARACTER)
  end
  characters[CHARACTER].stage = stage
  local stageBefore = player.settings.selectedStageId

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {KEYS.swap})
  local scene = gameState.getTopScene()
  local button = findDescendant(scene.ui.characterGrid, function(element)
    return element.characterId == CHARACTER
  end)
  if not button or not button.superSelectImage then
    bot:fail(CHARACTER .. " has no super selectable button")
  end

  putCursorOn(bot, scene, button)
  bot:tap(KEYS.swap, 4)
  bot:wait(10)
  bot:log("after a tap: character " .. tostring(player.settings.characterId) .. ", stage " .. tostring(player.settings.selectedStageId))
  if player.settings.characterId ~= CHARACTER or player.settings.selectedStageId ~= stageBefore then
    bot:fail("a tap should pick " .. CHARACTER .. " and keep the stage " .. tostring(stageBefore))
  end

  putCursorOn(bot, scene, button)
  bot:hold(KEYS.swap, 0.9)
  bot:wait(10)
  bot:takeShot("after-hold")
  bot:log("after a hold: character " .. tostring(player.settings.characterId) .. ", stage " .. tostring(player.settings.selectedStageId))
  if player.settings.selectedStageId ~= stage then
    bot:fail("holding select should pick " .. CHARACTER .. "'s stage " .. stage)
  end
  bot:quit()
end
