--- Watch a replay: play a short Endless game, find its replay in the browser and play it back
--- Changes the playback speed, pauses, advances a frame, resumes and pauses with Return, leaves the replay, goes up a folder with
--- Backspace and leaves the browser. Where each folder is a menu of its own, checks the browser opened on the replay's month, day
--- and group, and that each back closes one of them until Replays shows.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")

-- Returns the titles of the replay browser's folders open above its own page, outermost first: none on a checkout whose browser
-- holds its folders itself
---@return string[]
local function openFolders()
  local scenes = GAME.navigationStack.scenes
  local titles = {}
  for index = #scenes, 1, -1 do
    local scene = scenes[index]
    if sceneNames.of(scene) ~= "ReplayBrowserScene" or not scene.getOwner or scene:getOwner() == scene then
      break
    end
    table.insert(titles, 1, scene.options.title)
  end
  return titles
end

-- Backs out of each folder open with Escape, failing unless each back closes one and Replays shows after the last
---@param bot ScriptBot
local function backToReplays(bot)
  local open = openFolders()
  for count = #open, 1, -1 do
    bot:tap("escape", 15)
    local nowOpen = openFolders()
    if #nowOpen ~= count - 1 or bot:scene() ~= "ReplayBrowserScene" then
      bot:fail("back from " .. open[count] .. " left " .. #nowOpen .. " folders open on " .. tostring(bot:scene()))
    end
    bot:log("back from " .. open[count] .. " shows " .. tostring(nowOpen[#nowOpen] or "Replays") .. " on the row "
            .. tostring(bot:selectedText()))
  end
end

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
  local deepLink = openFolders()
  if menus.shownPage(GAME.navigationStack:getActiveScene()) and GAME.navigationStack:getActiveScene().getOwner then
    -- the last replay was saved in replays/<version>/<year>/<month>/<day>/Endless
    if #deepLink ~= 3 then
      bot:fail("the browser opened " .. #deepLink .. " folders for the last replay: " .. table.concat(deepLink, " > "))
    end
    bot:log("the browser opened on " .. table.concat(deepLink, " > ") .. ", on the row " .. tostring(bot:selectedText()))
  end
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
  local foldersBeforeUp = #openFolders()
  menus.replayFolderUp(bot)
  bot:shot("replay-browser-parent")
  if foldersBeforeUp > 0 then
    if #openFolders() ~= foldersBeforeUp - 1 then
      bot:fail("backspace closed " .. foldersBeforeUp - #openFolders() .. " folders, not one")
    end
    backToReplays(bot)
    bot:shot("replay-browser-replays")
  end
  menus.leaveReplayBrowser(bot)
  bot:quit()
end
