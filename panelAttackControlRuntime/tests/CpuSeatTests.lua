local CpuSeat = require("tools.panelAttackControlRuntime.scripts.league.CpuSeat")
local CpuProvider = require("client.src.debug.CpuProvider")
local DebugSettings = require("client.src.debug.DebugSettings")

-- A league client plays its CPU from the game's own seat, the one the debug menu fills, so the input
-- goes straight to the stack and the HUD names the CPU with its mode and input allowance.
CpuProvider.reset()
local savedChoice = DebugSettings.get("cpuPlayer")
assert(CpuSeat.seat("DummyCpu"), "a CPU the game ships can be seated")
assert(CpuProvider.selection() == "DummyCpu", "the seat plays the CPU the client was given")
assert(CpuProvider.plays() == CpuProvider.ALL, "in whichever seat is local, since the opponent's is remote")

-- Only for this run: a league profile that remembered its CPU would play it the next time the game
-- was opened by hand.
assert(DebugSettings.get("cpuPlayer") == savedChoice, "seating a league CPU must not change the saved choice")

-- A name the game does not ship is refused rather than leaving the seat to the keyboard, which would
-- stand still for the whole series.
CpuProvider.reset()
assert(not CpuSeat.seat("nothing_by_this_name"), "an unknown CPU is refused")

CpuProvider.reset()
