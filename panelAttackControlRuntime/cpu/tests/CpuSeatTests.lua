local CpuSeat = require("tools.panelAttackControlRuntime.scripts.cpu.league.CpuSeat")
local CpuProvider = require("client.src.debug.CpuProvider")
local DebugSettings = require("client.src.debug.DebugSettings")
local LevelPresets = require("common.data.LevelPresets")

-- A league client plays its CPU from the game's own seat, the one the debug menu fills, so the input
-- goes straight to the stack and the HUD names the CPU with its mode and input allowance.
CpuProvider.reset()
local savedChoice = DebugSettings.get("cpuPlayer")
assert(CpuSeat.assign("DummyCpu"), "a CPU the game ships can be seated")
assert(CpuProvider.selection() == "DummyCpu", "the seat plays the CPU the client was given")
assert(CpuProvider.plays() == CpuProvider.ALL, "in whichever seat is local, since the opponent's is remote")

-- Only for this run: a league profile that remembered its CPU would play it the next time the game
-- was opened by hand.
assert(DebugSettings.get("cpuPlayer") == savedChoice, "seating a league CPU must not change the saved choice")

-- A name the game does not ship is refused rather than leaving the seat to the keyboard, which would
-- stand still for the whole series.
CpuProvider.reset()
assert(not CpuSeat.assign("nothing_by_this_name"), "an unknown CPU is refused")

CpuProvider.reset()

-- Before taking challengers a host builds its CPU once, so one that does not load fails before anyone sits down. The
-- stack it is built on carries the level the host plays, since a CPU may read the level's data as it is built.
local builtOn
package.loaded["common.engine.computerPlayers.LevelReader.LevelReader"] = setmetatable({
  getConfigs = function() return {only = {}} end,
  setConfig = function() end,
}, {__call = function(class, stack)
  builtOn = stack.levelData
  return setmetatable({}, {__index = class})
end})
CpuSeat.build("LevelReader", 10)
assert(builtOn == LevelPresets.getModern(10), "a CPU is built on a stack playing the host's level")
-- A series client plays whatever level its profile says, so its CPU is built on a stack with no level.
CpuSeat.build("LevelReader")
assert(builtOn == nil, "a CPU built for no level is built on a stack without level data")
package.loaded["common.engine.computerPlayers.LevelReader.LevelReader"] = nil
