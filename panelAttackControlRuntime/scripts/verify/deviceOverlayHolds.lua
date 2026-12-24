--- Check the input device overlay's holds: Escape held leaves it, a finger held on a slot claims touch
--- Opens Vs Self, whose overlay asks for a device, and holds Escape until it is left for the main menu. Opens it again,
--- presses a finger on player one's slot for a few frames, which is too short, then holds it there until touch is
--- claimed and the overlay closes.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local mouse = require("tools.panelAttackControlRuntime.scripts.lib.mouse")

-- Touches the canvas point with the finger for the frames, then lifts it
---@param bot ScriptBot
---@param x number
---@param y number
---@param frames integer
local function holdFinger(bot, x, y, frames)
  mouse.moveFingerTo(bot, x, y)
  mouse.sendFingerDown(bot)
  bot:wait(frames - 1)
  mouse.sendFingerUp(bot)
end

local function waitForOverlay(bot)
  if not bot:waitForState(function(state) return state.overlayActive == true end, 60) then
    bot:fail("the input device overlay did not open: " .. bot:summarizeState())
  end
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  waitForOverlay(bot)
  bot:hold("escape", 0.5)
  bot:waitForScene("MainMenuScene", 60)
  bot:log("Escape held: left for " .. bot:getSceneName())

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  waitForOverlay(bot)
  local overlay = gameState.getTopScene().inputDeviceOverlay
  local slot = overlay.playerSlots[1]
  local x, y = mouse.getCenter(slot)
  mouse.useFinger()
  holdFinger(bot, x, y, 6)
  bot:log("finger held 6 frames: overlay open " .. tostring(overlay:isActive()))
  if not overlay:isActive() then
    mouse.restoreMouse()
    bot:fail("a finger held for 6 frames should not claim touch")
  end
  holdFinger(bot, x, y, 30)
  mouse.restoreMouse()
  bot:waitForState(function(state) return state.overlayActive ~= true end, 60)
  local method = gameState.getBattleRoom().players[1].settings.inputMethod
  bot:log("finger held 30 frames: overlay open " .. tostring(overlay:isActive()) .. ", input method " .. tostring(method))
  if overlay:isActive() or method ~= "touch" then
    bot:fail("a finger held on the slot should claim touch and close the overlay")
  end
  bot:takeShot("touch-claimed")
  bot:quit()
end
