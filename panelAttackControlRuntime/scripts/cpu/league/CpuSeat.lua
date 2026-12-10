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

---Builds the CPU once on a stand-in stack, so a name that does not load fails the run at startup rather than in front of
---an opponent. A CPU may read the level's data as it is built.
---@param name string a folder under common/engine/computerPlayers
---@param level integer? the modern level the stand-in plays, none when left out
function CpuSeat.build(name, level)
  ComputerPlayer.load(name, {clock = 0, levelData = level and LevelPresets.getModern(level)})
end

return CpuSeat
