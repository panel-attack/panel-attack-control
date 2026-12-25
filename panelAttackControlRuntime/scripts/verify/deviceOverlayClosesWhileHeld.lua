--- Check the input device overlay closes while keys are held, and the held keys don't reach character select
--- Opens Vs Self, whose overlay asks for a device, holds F10 (bound to nothing) the whole time, and holds Z (the first
--- keyboard configuration's Swap1) until the overlay assigns the keyboard and closes. Z is still down when it closes,
--- so the player's configuration must not read it until it is let go and pressed again.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local UNBOUND_KEY = "f10"
local ASSIGN_KEY = "z"

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  if not bot:waitForState(function(state) return state.overlayActive == true end, 60) then
    bot:fail("the input device overlay did not open: " .. bot:summarizeState())
  end

  bot:sendKeyDown(UNBOUND_KEY)
  bot:wait(10)
  bot:sendKeyDown(ASSIGN_KEY)
  local closed = bot:waitForState(function(state) return state.overlayActive ~= true end, 120)
  local player = gameState.getBattleRoom().players[1]
  local configuration = player.inputConfiguration
  bot:log("overlay closed with " .. UNBOUND_KEY .. " and " .. ASSIGN_KEY .. " held: " .. tostring(closed)
    .. ", device " .. tostring(configuration and configuration.id))
  if not closed or not configuration then
    bot:fail("holding a key bound to nothing kept the overlay open")
  end

  -- character select reads its inputs before the overlay updates, so the frame after the close is the first it acts on
  bot:wait(1)
  local heldSwapSeconds = configuration.isPressed["Swap1"]
  bot:log("Swap1 read the frame after the close, " .. ASSIGN_KEY .. " still held: " .. tostring(heldSwapSeconds))
  if heldSwapSeconds then
    bot:fail("the key held to pick the device reached character select")
  end

  bot:sendKeyUp(ASSIGN_KEY)
  bot:sendKeyUp(UNBOUND_KEY)
  bot:wait(2)
  bot:sendKeyDown(ASSIGN_KEY)
  bot:wait(2)
  local pressedAgain = configuration.isPressed["Swap1"] or configuration.isDown["Swap1"]
  bot:sendKeyUp(ASSIGN_KEY)
  bot:log("Swap1 read after a new press: " .. tostring(pressedAgain))
  if not pressedAgain then
    bot:fail("a new press of the key did not reach the player")
  end
  bot:quit()
end
