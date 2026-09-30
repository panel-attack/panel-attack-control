--- Take player 1's change input device button in local two player character select and claim devices again
--- Selecting it releases every local player's device in the middle of the frame's cursor loop, so the
--- cursors after player 1's run that frame with no device. Checks the overlay opens, both players can
--- claim again and player 1's cursor still moves afterwards.
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local KEYS = menus.PLAYER_KEYS

-- the grid element under player 1's cursor; the state snapshot reads whichever local cursor comes first
local function p1Element()
  for _, cursor in ipairs(gameState.currentScene().ui.cursors) do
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
  if p1Element() ~= "changeInputButton" then
    bot:fail("the cursor never reached changeInputButton: " .. tostring(p1Element()))
  end
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_2_vs_local", "LocalGameModeSelectionScene")
  menus.chooseEntry(bot, "vs", true)
  bot:waitForScene("CharacterSelect2p", 60)
  menus.claimDevices(bot, {KEYS[1].swap, KEYS[2].swap})

  moveToChangeInput(bot)
  bot:tap(KEYS[1].swap, 20)
  if bot:scene() ~= "CharacterSelect2p" or bot:state().overlayActive ~= true then
    bot:fail("change input device did not open the device overlay: " .. bot:stateSummary())
  end
  bot:shot("overlay-open")
  bot:log("overlay open after change input device")

  menus.claimDevices(bot, {KEYS[1].swap, KEYS[2].swap})
  local before = p1Element()
  bot:tap("up", 10)
  if p1Element() == before then
    bot:fail("player 1's cursor does not move after claiming again: " .. bot:stateSummary())
  end
  bot:log("devices claimed again, cursor moved " .. tostring(before) .. " -> " .. tostring(p1Element()))
  bot:quit()
end
