--- Check the input device overlay's holds: Escape held leaves it, a finger held on a slot claims touch
--- Opens Vs Self, whose overlay asks for a device, and holds Escape until it is left for the main menu. Opens it again,
--- presses a finger on player one's slot for a few frames, which is too short, then holds it there until touch is
--- claimed and the overlay closes.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local finger = {down = false, x = 0, y = 0}
local originalIsDown, originalGetPosition = love.mouse.isDown, love.mouse.getPosition

local function toWindow(x, y)
  return (x - GAME.globalCanvas:getWidth() / 2) * GAME.canvasXScale + GAME.canvasX,
         (y - GAME.globalCanvas:getHeight() / 2) * GAME.canvasYScale + GAME.canvasY
end

local function useFinger()
  love.mouse.isDown = function(button)
    return button == 1 and finger.down
  end
  love.mouse.getPosition = function()
    return toWindow(finger.x, finger.y)
  end
end

local function releaseFinger()
  love.mouse.isDown, love.mouse.getPosition = originalIsDown, originalGetPosition
end

local function holdFinger(bot, x, y, frames)
  finger.x, finger.y = x, y
  local windowX, windowY = toWindow(x, y)
  love.event.push("mousemoved", windowX, windowY, 0, 0, true)
  bot:wait(1)
  finger.down = true
  love.event.push("mousepressed", windowX, windowY, 1, true, 1)
  bot:wait(frames)
  finger.down = false
  love.event.push("mousereleased", windowX, windowY, 1, true, 1)
  bot:wait(1)
end

local function waitForOverlay(bot)
  if not bot:waitForState(function(state) return state.overlayActive == true end, 60) then
    bot:fail("the input device overlay did not open: " .. bot:summarizeState())
  end
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  waitForOverlay(bot)
  bot:hold("escape", 0.5)
  bot:waitForScene("MainMenuScene", 60)
  bot:log("Escape held: left for " .. bot:getSceneName())

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  waitForOverlay(bot)
  local overlay = gameState.getTopScene().inputDeviceOverlay
  local slot = overlay.playerSlots[1]
  local x, y = slot:getScreenPos()
  useFinger()
  holdFinger(bot, x + slot.layoutRect.width / 2, y + slot.layoutRect.height / 2, 6)
  bot:log("finger held 6 frames: overlay open " .. tostring(overlay:isActive()))
  if not overlay:isActive() then
    releaseFinger()
    bot:fail("a finger held for 6 frames should not claim touch")
  end
  holdFinger(bot, x + slot.layoutRect.width / 2, y + slot.layoutRect.height / 2, 30)
  releaseFinger()
  bot:waitForState(function(state) return state.overlayActive ~= true end, 60)
  local method = GAME.battleRoom.players[1].settings.inputMethod
  bot:log("finger held 30 frames: overlay open " .. tostring(overlay:isActive()) .. ", input method " .. tostring(method))
  if overlay:isActive() or method ~= "touch" then
    bot:fail("a finger held on the slot should claim touch and close the overlay")
  end
  bot:takeShot("touch-claimed")
  bot:quit()
end
