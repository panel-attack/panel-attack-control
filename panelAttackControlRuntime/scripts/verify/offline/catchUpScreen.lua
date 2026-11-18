--- Photograph the screen a spectator sees while catching up to a match, drawn over a running Vs Self match
--- Starts Vs Self through the menus, then shows the catch-up scene for that match with its update held, so it neither
--- runs the match nor leaves, and shoots it once its progress is filled in. A render check: a spectator reaches this
--- screen only by joining an online match already under way, which no command drives yet.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local GameCatchUp = require("client.src.scenes.GameCatchUp")

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelf", "VsSelfGame")
  menus.checkClockRuns(bot)

  local scenes = GAME.navigationStack.scenes
  local catchUp = GameCatchUp(scenes[#scenes])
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
  bot:waitForScene("GameCatchUp", 120)
  bot:wait(30)
  bot:log("catching up at " .. engine.clock .. " of " .. #engine.confirmedInput .. " frames, progress " .. catchUp.progress)
  bot:shot("catch-up")
  bot:quit()
end
