--- Open a saved replay in the game window and leave it playing
--- Finds the first replay under this profile's replays folder whose file name contains the text, opens it in the replay browser and
--- starts playback. Run it with --queue so the game stays open to watch.
--- @required file  Part of the replay's file name, such as a seed
--- @arg shot  Seconds into playback to take a screenshot and end the watch there
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local fileUtils = require("client.src.FileUtils")

local REPLAYS = "replays"

---The folder and name of the first replay whose file name contains the text.
---@param text string
---@return string? directory
---@return string? filename
local function findReplay(text)
  for _, record in ipairs(fileUtils.getFilteredFilesRecursive(REPLAYS)) do
    if string.find(record.filename, text, 1, true) then
      return record.directory, record.filename
    end
  end

  return nil
end

return function(bot)
  local text = bot:getArg("file")
  local directory, filename = findReplay(text)
  if not directory then
    bot:fail("no replay under " .. REPLAYS .. " with '" .. text .. "' in its name")
    return
  end
  bot:log("replay " .. directory .. "/" .. filename)
  local index = 0
  for i, item in ipairs(fileUtils.getFilteredDirectoryItems(directory)) do
    if item == filename then
      index = i
    end
  end

  menus.waitForMainMenu(bot)
  if menus.hasGoToLatest() then
    menus.watchDroppedReplay(bot, directory .. "/" .. filename)
  else
    -- The browser opens on the folder of the last replay saved, with its cursor on the parent entry.
    GAME.lastReplayPath = directory
    menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowserScene")
    for _ = 1, index do
      bot:tap("down", 8)
    end
    bot:tapSelect(20)
    bot:takeShot("replay-info")
    bot:tapSelect(20)
    bot:waitForScene("ReplayGameScene", menus.SCENE_FRAMES)
  end
  menus.checkClockRuns(bot)
  if bot:getArg("shot") then
    bot:waitSeconds(tonumber(bot:getArg("shot")))
    bot:log("screenshot at " .. tostring(bot:takeShot("watch")))
  end
  bot:quit()
end
