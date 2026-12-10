--- Check that watching a replay of the player's own game to its end unlocks "Study a replay of one of your games"
--- Plays Endless to game over to record a replay, then watches it fast-forwarded twice from the replay browser: first
--- under another name, which must unlock nothing, then under the player's own name, which must unlock the row.
local json = require("common.lib.dkjson")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local STUDY_REPLAY = "study-a-replay-of-one-of-your-games"

---@return table<string, boolean> unlocked
local function readSavedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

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
  -- leaving the setup returns to the Single Player level, and the replays row is on Home
  bot:tap("x", 20)
end

-- Opens the newest replay from the browser, fast-forwards it to its end and goes back to the main menu
---@param bot ScriptBot
---@param shotName string
local function watchToTheEnd(bot, shotName)
  menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowserScene")
  -- the browser opens on the folder of the last replay with its cursor on the parent entry
  bot:tap("down", 10)
  bot:tap("z", 20)
  bot:tap("z", 20)
  bot:waitForScene("ReplayGameScene", menus.SCENE_FRAMES)
  menus.checkClockRuns(bot)
  for _ = 1, 6 do
    bot:tap("right", 4)
  end
  bot:log("playback speed " .. tostring(bot:getState().playbackSpeed))
  if not bot:waitForState(function(state)
    return state.matchEnded == true
  end, 3600) then
    bot:fail("the replay never ended: " .. bot:summarizeState())
  end
  bot:wait(30)
  bot:takeShot(shotName)

  bot:tap("escape", 15)
  bot:tap("escape", 15)
  bot:waitForScene("ReplayBrowserScene", 120)
  bot:tap("escape", 15)
  bot:tap("escape", 15)
  bot:waitForScene("MainMenuScene", 60)
end

return function(bot)
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}
  menus.toMainMenu(bot)
  recordReplay(bot)

  local ownName = GAME.localPlayer.name
  bot:log("the player is " .. tostring(ownName) .. " with public id " .. tostring(GAME.localPlayer.publicId))
  GAME.localPlayer.name = "Someone Else"
  watchToTheEnd(bot, "replay-of-someone-else")
  GAME.localPlayer.name = ownName
  if readSavedUnlocks()[STUDY_REPLAY] then
    bot:fail("watching the replay under another name unlocked " .. STUDY_REPLAY)
  end

  watchToTheEnd(bot, "replay-of-own-game")
  if not readSavedUnlocks()[STUDY_REPLAY] then
    bot:fail("watching a replay of the player's own game to its end did not unlock " .. STUDY_REPLAY)
  end
  bot:log("unlocked " .. STUDY_REPLAY .. " only under the player's own name")
  bot:quit()
end
