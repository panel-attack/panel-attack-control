--- Watch a replay: play a short Endless game, find its replay in the browser and play it back
--- Changes the playback speed, pauses, advances a frame, resumes and pauses with Return, leaves the replay, goes up a folder with
--- Backspace and leaves the browser. Where each folder is a menu of its own, checks the browser opened on the replay, or on a
--- checkout whose first menu has Go to Latest, selected on opening, that it opens on the replay: selected in a menu for each
--- folder of its path where its rows are replay entries, else in its month, day and group folders; and that each back closes one
--- of them until Replays shows.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")

-- Returns the titles of the replay browser's folders open above its first menu, outermost first, where the browser keeps its open
-- menus or has a scene for each; none on an older checkout
---@return string[]
local function openFolders()
  local scenes = GAME.navigationStack.scenes
  local openMenus = scenes[#scenes].menus
  if openMenus then
    local names = {}
    for index = 2, #openMenus do
      names[index - 1] = openMenus[index]:getTitle()
    end
    return names
  end
  local titles = {}
  for index = #scenes, 1, -1 do
    local scene = scenes[index]
    if sceneNames.getName(scene) ~= "ReplayBrowserScene" or not scene.getOwner or scene:getOwner() == scene then
      break
    end
    table.insert(titles, 1, scene.options.title)
  end
  return titles
end

-- Backs out of each folder open with back, failing unless each back closes one and Replays shows after the last
---@param bot ScriptBot
local function goBackToReplays(bot)
  local open = openFolders()
  for count = #open, 1, -1 do
    bot:tapBack(15)
    local nowOpen = openFolders()
    if #nowOpen ~= count - 1 or bot:getSceneName() ~= "ReplayBrowserScene" then
      bot:fail("back from " .. open[count] .. " left " .. #nowOpen .. " folders open on " .. tostring(bot:getSceneName()))
    end
    bot:log("back from " .. open[count] .. " shows " .. tostring(nowOpen[#nowOpen] or "Replays") .. " on the row "
            .. tostring(bot:getSelectedEntryLabel()))
  end
end

-- Plays Endless to game over so the browser opens on a folder with a fresh replay in it
---@param bot ScriptBot
local function recordReplay(bot)
  menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenuScene")
  menus.claimDevices(bot, {"z"})
  local before, folderBefore = menus.countReplays(), GAME.lastReplayPath
  menus.startMatch(bot, "EndlessMenuScene", "EndlessGameScene")
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, nil, "EndlessMenuScene")
  menus.checkReplaySaved(bot, before, folderBefore)
  menus.leaveSetup(bot, "EndlessMenuScene")
end

return function(bot)
  menus.waitForMainMenu(bot)
  recordReplay(bot)

  menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowserScene")
  bot:takeShot("replay-browser")
  local browser = GAME.navigationStack:getActiveScene()
  local firstMenu = browser.menus and browser.menus[1] or browser.rootMenu
  local latestRow = firstMenu and firstMenu.rowCache and firstMenu.rowCache.latest
  if latestRow then
    local page = browser.page
    if page.shownRows[page.menu.selectedIndex] ~= latestRow then
      bot:fail("the browser opened on the row " .. tostring(bot:getSelectedEntryLabel()) .. ", not Go to Latest")
    end
    bot:tapSelect(30)
    bot:takeShot("replay-browser-latest")
  end
  local deepLink = openFolders()
  if menus.getShownPage(GAME.navigationStack:getActiveScene()) and GAME.navigationStack:getActiveScene().getOwner then
    local page = menus.getShownPage(GAME.navigationStack:getActiveScene())
    local selected = page.shownRows[page.menu.selectedIndex]
    if selected.entry then
      local _, folderCount = GAME.lastReplayPath:match("^[^/]+/(.*)/"):gsub("[^/]+", "")
      if #deepLink ~= folderCount or selected.entry:getPath() ~= GAME.lastReplayPath then
        bot:fail("the browser opened " .. table.concat(deepLink, " > ") .. " on " .. tostring(selected.entry:getPath())
                 .. ", not on " .. tostring(GAME.lastReplayPath))
      end
    elseif #deepLink ~= 3 then
      -- the last replay was saved in replays/<version>/<year>/<month>/<day>/Endless
      bot:fail("the browser opened " .. #deepLink .. " folders for the last replay: " .. table.concat(deepLink, " > "))
    end
    bot:log("the browser opened on " .. table.concat(deepLink, " > ") .. ", on the row " .. tostring(bot:getSelectedEntryLabel()))
  end
  menus.openSelectedReplay(bot)
  menus.checkClockRuns(bot)

  local speed = bot:getState().playbackSpeed
  bot:tap("right", 15)
  if bot:getState().playbackSpeed == speed then
    bot:fail("right did not change the playback speed from " .. tostring(speed))
  end
  bot:log("playback speed " .. tostring(speed) .. " -> " .. tostring(bot:getState().playbackSpeed))
  bot:tap("left", 15)
  bot:takeShot("replay")

  bot:tapBack(15)
  if not bot:waitForState(function(state)
    return state.matchPaused == true
  end, 60) then
    bot:fail("escape did not pause the replay: " .. bot:summarizeState())
  end
  bot:takeShot("replay-paused")
  local clock = bot:getState().matchClock
  bot:tap("z", 15)
  if bot:getState().matchClock ~= clock + 1 then
    bot:fail("z did not advance the paused replay one frame, from " .. clock .. " to " .. bot:getState().matchClock)
  end
  bot:tap("return", 15)
  if bot:getState().matchPaused then
    bot:fail("return did not resume the replay")
  end
  bot:tap("return", 15)
  if not bot:getState().matchPaused then
    bot:fail("return did not pause the replay again")
  end
  bot:log("z advanced a frame, return resumed and paused again")
  bot:tapBack(15)
  bot:waitForScene("ReplayBrowserScene", 120)
  bot:takeShot("replay-browser-back")
  local foldersBeforeUp = #openFolders()
  menus.goUpReplayFolder(bot)
  bot:takeShot("replay-browser-parent")
  if foldersBeforeUp > 0 then
    if #openFolders() ~= foldersBeforeUp - 1 then
      bot:fail("backspace closed " .. foldersBeforeUp - #openFolders() .. " folders, not one")
    end
    goBackToReplays(bot)
    bot:takeShot("replay-browser-replays")
  end
  menus.leaveReplayBrowser(bot)
  bot:quit()
end
