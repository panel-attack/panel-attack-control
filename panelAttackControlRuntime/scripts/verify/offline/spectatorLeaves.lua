--- Check a spectator leaves character select with Escape
--- Opens Vs Self character select through the menus, claims a keyboard, turns its room into a spectated one the way
--- joining as a spectator would have at load, shoots it, presses Escape and checks the main menu returns. A behavior
--- check: spectating needs two other games in an online room.
--- @flag notSpectating leave the room unspectated, to check Escape alone does not leave it
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})
  bot:wait(30)
  local scene = gameState.getTopGameScene()
  if not bot:getArg("notSpectating") then
    scene.battleRoom.spectating = true
    if scene.letSpectatorsLeave then
      scene:letSpectatorsLeave()
    end
  end
  bot:takeShot("character-select")
  bot:tap("escape", 10)
  bot:waitForScene("MainMenuScene", 120)
  bot:log("escape left the spectated room")
  bot:quit()
end
