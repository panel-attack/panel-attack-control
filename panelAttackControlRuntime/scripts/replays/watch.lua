--- Open a saved replay in the game window and leave it playing
--- Finds the first replay under this profile's replays folder whose file name contains the text, opens it in the replay browser and
--- starts playback. Run it with --queue so the game stays open to watch.
--- @required file  Part of the replay's file name, such as a seed
--- @arg shot  Seconds into playback to take a screenshot and end the watch there
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  menus.watchReplay(bot, bot:getArg("file"))
  menus.checkClockRuns(bot)
  if bot:getArg("shot") then
    bot:waitSeconds(tonumber(bot:getArg("shot")))
    bot:log("screenshot at " .. tostring(bot:takeShot("watch")))
  end
  bot:quit()
end
