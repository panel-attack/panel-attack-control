--- Take player 1's change input device button in local two player character select and claim devices again
--- Selecting it releases every local player's device in the middle of the frame's cursor loop, so the
--- cursors after player 1's run that frame with no device. Checks the overlay opens, both players can
--- claim again and player 1's cursor still moves afterwards.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local KEYS = menus.PLAYER_KEYS

-- the grid element under player 1's cursor; the state snapshot reads whichever local cursor comes first
local function getDescriptionUnderPlayer1()
  for _, cursor in ipairs(gameState.getTopScene().ui.cursors) do
    if cursor.player.playerNumber == 1 then
      local element = cursor:getElementAt(cursor.selectedGridPos.y, cursor.selectedGridPos.x)
      return element and element.description
    end
  end
end

-- player 1's back key jumps the cursor to leave, and change input device sits left of it
local function moveToChangeInput(bot)
  bot:tap(KEYS[1].back, 15)
  bot:tap("left", 8)
  if getDescriptionUnderPlayer1() ~= "changeInputButton" then
    bot:fail("the cursor never reached changeInputButton: " .. tostring(getDescriptionUnderPlayer1()))
  end
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2pScene", 60)
  menus.claimDevices(bot, {KEYS[1].swap, KEYS[2].swap})

  moveToChangeInput(bot)
  bot:tap(KEYS[1].swap, 20)
  if bot:getSceneName() ~= "CharacterSelect2pScene" or bot:getState().overlayActive ~= true then
    bot:fail("change input device did not open the device overlay: " .. bot:summarizeState())
  end
  bot:takeShot("overlay-open")
  bot:log("overlay open after change input device")

  menus.claimDevices(bot, {KEYS[1].swap, KEYS[2].swap})
  local before = getDescriptionUnderPlayer1()
  bot:tap("up", 10)
  if getDescriptionUnderPlayer1() == before then
    bot:fail("player 1's cursor does not move after claiming again: " .. bot:summarizeState())
  end
  bot:log("devices claimed again, cursor moved " .. tostring(before) .. " -> " .. tostring(getDescriptionUnderPlayer1()))
  bot:quit()
end
