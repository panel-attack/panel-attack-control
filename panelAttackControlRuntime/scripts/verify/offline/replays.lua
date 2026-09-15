--- Watch a replay: play a short Endless game, find its replay in the browser and play it back
--- Changes the playback speed, pauses, leaves the replay and the browser.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

-- Plays Endless to game over so the browser opens on a folder with a fresh replay in it
---@param bot ScriptBot
local function recordReplay(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenu")
  menus.claimDevices(bot, {"z"})
  local before, folderBefore = menus.replayCount(), GAME.lastReplayPath
  menus.startMatch(bot, "EndlessMenu", "EndlessGame")
  menus.topOut(bot, {"c"})
  menus.dismissResult(bot, nil, "EndlessMenu")
  menus.checkReplaySaved(bot, before, folderBefore)
  menus.leaveSetup(bot, "EndlessMenu")
end

return function(bot)
  menus.toMainMenu(bot)
  recordReplay(bot)

  menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowser")
  bot:shot("replay-browser")
  -- the browser opens on the folder of the last replay with its cursor on the parent entry
  bot:tap("down", 10)
  bot:tap("return", 20)
  bot:shot("replay-info")
  bot:tap("return", 20)
  bot:waitForScene("ReplayGame", menus.SCENE_FRAMES)
  menus.checkClockRuns(bot)

  local speed = bot:state().playbackSpeed
  bot:tap("right", 15)
  if bot:state().playbackSpeed == speed then
    bot:fail("right did not change the playback speed from " .. tostring(speed))
  end
  bot:log("playback speed " .. tostring(speed) .. " -> " .. tostring(bot:state().playbackSpeed))
  bot:tap("left", 15)
  bot:shot("replay")

  bot:tap("escape", 15)
  if not bot:waitForState(function(state)
    return state.matchPaused == true
  end, 60) then
    bot:fail("escape did not pause the replay: " .. bot:stateSummary())
  end
  bot:tap("escape", 15)
  bot:waitForScene("ReplayBrowser", 120)
  -- the browser comes back on the replay's info screen, one escape away from its file list
  bot:tap("escape", 15)
  bot:tap("escape", 15)
  bot:waitForScene("MainMenu", 60)
  bot:quit()
end
