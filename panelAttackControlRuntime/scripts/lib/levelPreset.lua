-- The one way a launch puts a player on a level. A player's level is only the number on its card;
-- the game plays its levelData, which setLevel leaves as whatever the profile last held. A match
-- labelled level 10 has been watched playing level 1's five colours and speed 17 that way.
local GameModes = require("common.data.GameModes")
local LevelPresets = require("common.data.LevelPresets")

local levelPreset = {}

---Puts the player on the modern preset of a level: the number and the data it plays.
---@param player Player
---@param level integer
function levelPreset.hold(player, level)
  player:setStyle(GameModes.Styles.MODERN)
  player:setLevel(level)
  player:setLevelData(LevelPresets.getModern(level))
end

---What is wrong with level data that should be a level's modern preset, or nil when it is that preset.
---@param levelData LevelData
---@param level integer
---@return string?
function levelPreset.findMismatch(levelData, level)
  local preset = LevelPresets.getModern(level)
  if levelData == preset then
    return nil
  end
  return string.format("level %d is %d colours at speed %d, but the stack has %d colours at speed %d", level, preset.colors,
                       preset.startingSpeed, levelData.colors, levelData.startingSpeed)
end

return levelPreset
