--- Watch a replay: play a short Endless game, find its replay in the browser and play it back
--- Changes the playback speed, pauses, advances a frame, resumes and pauses with Return, leaves the replay, goes up a folder with Backspace and leaves the browser.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Plays Endless to game over so the browser opens on a folder with a fresh replay in it
---@param bot ScriptBot
local function recordReplay(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  menus.claimDevices(bot, {"z"})
  local before, folderBefore = menus.replayCount(), GAME.lastReplayPath
  menus.startMatch(bot, "EndlessMenuScene", "EndlessGameScene")
  menus.topOut(bot, {"c"})
  menus.dismissResult(bot, nil, "EndlessMenuScene")
  menus.checkReplaySaved(bot, before, folderBefore)
  menus.leaveSetup(bot, "EndlessMenuScene")
end

return function(bot)
  menus.toMainMenu(bot)
  recordReplay(bot)

  menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowserScene")
  bot:shot("replay-browser")
  menus.openSelectedReplay(bot)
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
  bot:shot("replay-paused")
  local clock = bot:state().matchClock
  bot:tap("z", 15)
  if bot:state().matchClock ~= clock + 1 then
    bot:fail("z did not advance the paused replay one frame, from " .. clock .. " to " .. bot:state().matchClock)
  end
  bot:tap("return", 15)
  if bot:state().matchPaused then
    bot:fail("return did not resume the replay")
  end
  bot:tap("return", 15)
  if not bot:state().matchPaused then
    bot:fail("return did not pause the replay again")
  end
  bot:log("z advanced a frame, return resumed and paused again")
  bot:tap("escape", 15)
  bot:waitForScene("ReplayBrowserScene", 120)
  bot:shot("replay-browser-back")
  menus.replayFolderUp(bot)
  bot:shot("replay-browser-parent")
  menus.leaveReplayBrowser(bot)
  bot:quit()
end
