local CpuProvider = require("client.src.debug.CpuProvider")

-- Puts the league's CPU in this client's seat the way the debug menu does, for this run only. The
-- game then asks it for every frame's input and hands that straight to the stack, and the HUD names
-- it with its mode and input allowance. Only the local stack is a seat, so ALL is this client's one.
local CpuSeat = {}

---@param name string a folder under common/engine/computerPlayers
---@return boolean seated
function CpuSeat.seat(name)
  return CpuProvider.setSelection(name, false) and CpuProvider.setPlays(CpuProvider.ALL, false)
end

return CpuSeat
