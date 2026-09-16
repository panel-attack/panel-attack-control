-- Holds a CPU to the headless arena's rule about failed decisions: a frame it cannot decide is an
-- idle frame, and play goes on. The headless runner skips a failed decision the same way, so a CPU
-- that raises on a refused swap is measured the same in both arenas rather than losing a public
-- series to one bad frame. A CPU that fails on every frame simply idles; the client stays up and
-- the series is played out, because closing the window is what left the other side alone in a
-- room for the rest of the attempt.
local CpuGuard = {}
CpuGuard.__index = CpuGuard

---@param idle string the input that says the CPU did not move
---@return CpuGuard
function CpuGuard.new(idle)
  ---@class CpuGuard
  ---@field idle string
  ---@field failedFrames integer failed frames in a row
  ---@field lastFailure string? the most recent failure's message
  local guard = {idle = idle, failedFrames = 0, lastFailure = nil}

  return setmetatable(guard, CpuGuard)
end

---Runs one decision.
---@param decide fun(): string
---@return string input idle when the decision failed
---@return string? failure the message, only on the first failed frame of a run of them
function CpuGuard:decide(decide)
  local ok, result = pcall(decide)
  if ok then
    self.failedFrames = 0
    self.lastFailure = nil
    return result
  end

  self.failedFrames = self.failedFrames + 1
  self.lastFailure = tostring(result)

  return self.idle, self.failedFrames == 1 and self.lastFailure or nil
end

return CpuGuard
