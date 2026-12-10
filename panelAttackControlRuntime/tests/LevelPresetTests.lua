local LevelPresets = require("common.data.LevelPresets")
local Player = require("client.src.Player")
local levelPreset = require("tools.panelAttackControlRuntime.scripts.lib.levelPreset")

local function testAPlayerHeldAtALevelPlaysThatLevelsPreset()
  local player = Player.createLocalPlayerFromConfig()
  player:setLevelData(LevelPresets.getModern(1))
  levelPreset.hold(player, 10)
  assert(player.settings.level == 10, tostring(player.settings.level))
  assert(player.settings.levelData.colors == 6, tostring(player.settings.levelData.colors))
  assert(player.settings.levelData == LevelPresets.getModern(10), "the level data is not level 10's preset")
end

local function testLevelDataOfAnotherLevelIsNamedAsTheWrongLevel()
  local wrong = LevelPresets.getModern(1)
  local mismatch = levelPreset.findMismatch(wrong, 10)
  assert(mismatch and string.find(mismatch, "5 colours", 1, true) and string.find(mismatch, "6 colours", 1, true), tostring(mismatch))
end

local function testALevelsOwnPresetIsNoMismatch()
  assert(levelPreset.findMismatch(LevelPresets.getModern(10), 10) == nil)
end

testAPlayerHeldAtALevelPlaysThatLevelsPreset()
testLevelDataOfAnotherLevelIsNamedAsTheWrongLevel()
testALevelsOwnPresetIsNoMismatch()
