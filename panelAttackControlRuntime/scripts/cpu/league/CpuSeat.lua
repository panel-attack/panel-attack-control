local CpuProvider = require("client.src.debug.CpuProvider")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local LevelPresets = require("common.data.LevelPresets")

-- Puts the league's CPU in this client's seat the way the debug menu does, for this run only. The
-- game then asks it for every frame's input and hands that straight to the stack, and the HUD names
-- it with its mode and input allowance. Only the local stack is a seat, so ALL is this client's one.
local CpuSeat = {}

---@param name string a folder under common/engine/computerPlayers
---@return boolean seated
function CpuSeat.assign(name)
  return CpuProvider.setSelection(name, false) and CpuProvider.setPlays(CpuProvider.ALL, false)
end

---Builds the CPU once on a stand-in stack playing the level, so one that does not load fails before a challenger sits
---down rather than in front of one. A CPU may read the level's data as it is built.
---@param name string a folder under common/engine/computerPlayers
---@param level integer
function CpuSeat.build(name, level)
  ComputerPlayer.load(name, {clock = 0, levelData = LevelPresets.getModern(level)})
end

return CpuSeat
