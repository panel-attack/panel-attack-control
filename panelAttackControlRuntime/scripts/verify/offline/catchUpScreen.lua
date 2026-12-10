--- Photograph the screen a spectator sees while catching up to a match, drawn over a running Vs Self match
--- Starts Vs Self through the menus, then shows the catch-up scene for that match with its update held, so it neither
--- runs the match nor leaves, and shoots it once its progress is filled in. A render check: a spectator reaches this
--- screen only by joining an online match already under way, which no command drives yet.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local GameCatchUpScene = require("client.src.scenes.GameCatchUpScene")

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)

  local scenes = GAME.navigationStack.scenes
  local catchUp = GameCatchUpScene(scenes[#scenes])
  catchUp.update = function() end
  local engine = catchUp.match.stacks[1].engine
  local playToEnd = engine.play_to_end
  engine.play_to_end = true
  if catchUp.updateProgress then
    catchUp:updateProgress()
  else
    catchUp.progress = engine.clock / #engine.confirmedInput
  end
  engine.play_to_end = playToEnd
  GAME.navigationStack:push(catchUp)
  bot:waitForScene("GameCatchUpScene", 120)
  bot:wait(30)
  bot:log("catching up at " .. engine.clock .. " of " .. #engine.confirmedInput .. " frames, progress " .. catchUp.progress)
  bot:takeShot("catch-up")
  bot:quit()
end
