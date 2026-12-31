--- Check Escape leaves a match no local player plays in
--- Starts Vs Self through the menus, then hands its player to no one on this machine, as a spectated online match has, and
--- presses Escape: in the frame the scene handles it, the match is aborted and the navigation stack drops towards the
--- lobby, here the main menu as there is none. A behavior check: watching a match takes two other games in an online
--- room, and the offline Vs Self room starts its next game after the abort, so the leave is read in the frame it happens.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")
local inputManager = require("client.src.inputManager")

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "MatchSetupScene")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "MatchSetupScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)

  local game = gameState.getTopScene()
  -- a watched online match has no local player and never pauses
  for _, player in ipairs(game.match.players) do
    player.isLocal = false
  end
  game.match.supportsPause = false
  if game.letWatchersLeave then
    game:letWatchersLeave()
  end
  -- the scene takes the escape among its presses, and a scene that left the stack gets no update after them
  local left
  local dispatchPresses = game.dispatchPresses
  game.dispatchPresses = function(scene, dt)
    dispatchPresses(scene, dt)
    if inputManager.allKeys.isDown.escape and not left then
      local scenes = GAME.navigationStack.scenes
      left = {aborted = scene.match.engine.aborted, top = sceneNames.getName(scenes[#scenes])}
    end
  end
  -- the game ignores Back for 2 seconds after a local player was last playing
  bot:waitSeconds(2.2)
  bot:takeShot("watched-match")
  bot:tap("escape", 10)
  game.dispatchPresses = dispatchPresses
  if not left then
    bot:fail("the watched match never saw the escape")
  end
  bot:log("in the escape frame: aborted " .. tostring(left.aborted) .. ", top scene " .. left.top)
  if not left.aborted or left.top ~= "MainMenuScene" then
    bot:fail("escape did not abort the watched match and leave it")
  end
  bot:quit()
end
