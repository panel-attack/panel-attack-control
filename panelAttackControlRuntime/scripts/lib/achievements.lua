-- Reads and clears the achievements the game saved, for the scripts that check what a game unlocked.
local json = require("common.lib.dkjson")

local SAVE_FILE = "achievements.json"

local achievements = {}

-- The game's own achievements, which only checkouts that have them set
---@return table
function achievements.getGameAchievements()
  ---@type table
  local game = GAME
  return assert(game.achievements, "this checkout has no achievements")
end

-- The achievements saved to achievements.json in the save directory, by id
---@return table<string, boolean> unlocked
function achievements.readSavedUnlocks()
  local saved = json.decode(love.filesystem.read(SAVE_FILE) or "{}") or {}
  return saved.unlocked or {}
end

-- The ids of the unlocked achievements, sorted and joined with commas, for a log line
---@param unlocked table<string, boolean>
---@return string
function achievements.listUnlockedIds(unlocked)
  local ids = {}
  for id in pairs(unlocked) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  return table.concat(ids, ", ")
end

-- Logs the saved achievements, saying when they were read, and returns them
---@param bot ScriptBot
---@param when string when they were read, such as "after the game over"
---@return table<string, boolean> unlocked
function achievements.logUnlocks(bot, when)
  local unlocked = achievements.readSavedUnlocks()
  bot:log("unlocked " .. when .. ": " .. achievements.listUnlockedIds(unlocked))
  return unlocked
end

-- Deletes the saved achievements and forgets the ones in memory, which the game read from the file at boot, so a
-- check starts with none unlocked and every unlock is announced again
function achievements.forgetUnlocks()
  love.filesystem.remove(SAVE_FILE)
  achievements.getGameAchievements().progress.unlocked = {}
end

return achievements
