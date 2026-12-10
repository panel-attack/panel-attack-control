-- The rounds of the series being played right now, and the marker that says the set is finished.
--
-- A first-to-ten set on the public server runs for twenty minutes, and an attempt that dies partway
-- through used to be replayed from nothing: the launcher cleared the result file every time it
-- started, so a set that reached nine all and then lost both clients threw away twenty-two real
-- games and played them again. Those games cannot be recovered any other way - they were played on
-- a public server against a live opponent - so the file is kept and the next attempt finishes the
-- set rather than restarting it.
--
-- What the next attempt should do with the rounds already on disk - start fresh, resume them, or
-- leave a set that was played out alone - is decided before either client opens, so it belongs to
-- the launcher and lives in the league's own copy beside it. What a client needs is here: reading
-- the rounds it is resuming, counting them, and writing the marker that tells the launcher and the
-- other client that the set is over.
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local SeriesFile = {}

---Every round recorded so far, in the order they were played.
---@param path string
---@return string[] outcomes empty when nothing has been recorded
function SeriesFile.read(path)
  local outcomes = {}
  local file = io.open(path, "r")
  if not file then
    return outcomes
  end
  for line in file:lines() do
    local outcome = string.gsub(line, "%s+", "")
    if #outcome > 0 then
      outcomes[#outcomes + 1] = outcome
    end
  end
  file:close()

  return outcomes
end

---The score those rounds add up to. A draw is no result.
---@param outcomes string[]
---@return table wins keyed by side
function SeriesFile.countWins(outcomes)
  local wins = {left = 0, right = 0}
  for _, outcome in ipairs(outcomes) do
    if wins[outcome] then
      wins[outcome] = wins[outcome] + 1
    end
  end

  return wins
end

---The completion marker that sits beside the rounds. Named here rather than spelled out wherever it
---is written, since the launcher waits on this file and the other client leaves when it appears.
---@param path string the result file
---@return string
function SeriesFile.getMarkerPath(path)
  return path .. ".done"
end

---Whether the set has been reported finished.
---@param path string
---@return boolean
function SeriesFile.isComplete(path)
  return diskFiles.doesFileExist(SeriesFile.getMarkerPath(path))
end

---Reports the set finished. Written once the rounds are on disk, because it is what the launcher
---stops waiting on.
---@param path string
function SeriesFile.complete(path)
  local marker = assert(io.open(SeriesFile.getMarkerPath(path), "w"))
  marker:write("complete\n")
  marker:flush()
  marker:close()
end

return SeriesFile
