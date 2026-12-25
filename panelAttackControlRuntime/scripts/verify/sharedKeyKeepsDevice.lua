--- Check that a key two keyboard configurations share keeps the player's device in character select
--- Opens Endless, holds j to claim keyboard configuration 2, moves with d, then taps u, which is configuration 2's Raise 2
--- and configuration 1's Taunt Down in the default bindings. Fails if the input device overlay opens again or the player
--- loses the device, or if z, a key only configuration 1 binds, then fails to open it.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local SHARED_KEY = "u"
-- configuration 1's Swap 1, which configuration 2 does not bind
local UNSHARED_KEY = "z"

-- Logs the first player's configuration index and the overlay state under label
local function logDevice(bot, label)
  local player = gameState.getBattleRoom().players[1]
  local index = player.inputConfiguration and player.inputConfiguration.index
  bot:log(label .. ": configuration " .. tostring(index) .. ", " .. bot:summarizeState())
  return index
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  menus.claimDevices(bot, {"j"})
  if logDevice(bot, "after holding j") ~= 2 then
    bot:fail("holding j should claim keyboard configuration 2")
  end
  bot:takeShot("claimed-configuration-2")

  bot:tap("d", 6)
  bot:wait(20)
  if bot:getState().overlayActive or logDevice(bot, "after d") ~= 2 then
    bot:fail("moving with d should keep configuration 2")
  end

  bot:tap(SHARED_KEY, 6)
  bot:wait(30)
  local index = logDevice(bot, "after " .. SHARED_KEY)
  bot:takeShot("after-shared-key")
  if bot:getState().overlayActive or index ~= 2 then
    bot:fail("tapping " .. SHARED_KEY .. ", a key configuration 2 binds, reopened the device overlay")
  end

  bot:tap(UNSHARED_KEY, 6)
  local reopened = bot:waitForState(function(state) return state.overlayActive == true end, 60)
  logDevice(bot, "after " .. UNSHARED_KEY)
  bot:takeShot("after-unshared-key")
  if not reopened then
    bot:fail("tapping " .. UNSHARED_KEY .. ", a key only configuration 1 binds, should reopen the device overlay")
  end
  bot:quit()
end
