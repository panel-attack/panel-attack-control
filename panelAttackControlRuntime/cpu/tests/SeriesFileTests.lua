local SeriesFile = require("tools.panelAttackControlRuntime.scripts.cpu.league.SeriesFile")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local root = assert(os.tmpname()):gsub("%.tmp$", "")
os.remove(root)
diskFiles.makeDirectory(root)
local resultPath = root .. "/current-series.txt"

---Removes the rounds and the marker.
local function clear()
  os.remove(resultPath)
  os.remove(SeriesFile.getMarkerPath(resultPath))
end

-- Nothing on disk is the ordinary case: a series that has never been played has no rounds to read.
clear()
assert(#SeriesFile.read(resultPath) == 0, "a missing result file reads as no rounds")

-- Rounds are read in the order they were appended, blank lines and stray whitespace ignored, and
-- counted so that a draw moves nobody.
assert(diskFiles.writeFile(resultPath, "left\nright\n\ndraw\n  left  \n"))
local outcomes = SeriesFile.read(resultPath)
assert(#outcomes == 4, "four rounds were recorded")
assert(outcomes[1] == "left" and outcomes[3] == "draw" and outcomes[4] == "left", "rounds keep their order")
local wins = SeriesFile.countWins(outcomes)
assert(wins.left == 2 and wins.right == 1, "a draw is not a win for either side")

-- The marker is what the launcher stops waiting on and what the other client leaves when it sees,
-- so its name is spelled here rather than wherever a client happens to write it.
clear()
assert(SeriesFile.getMarkerPath(resultPath) == resultPath .. ".done", "the marker sits beside the rounds")
assert(SeriesFile.isComplete(resultPath) == false, "a series nobody has reported is not complete")
SeriesFile.complete(resultPath)
assert(SeriesFile.isComplete(resultPath), "a reported series is complete")

-- The marker says the set is over on its own. A set decided by the server's score rather than the
-- local tally comes back with rounds that add up to nobody having won it.
assert(diskFiles.writeFile(resultPath, "left\nright\n"))
assert(SeriesFile.isComplete(resultPath), "the marker completes a set whatever the rounds say")
assert(#SeriesFile.read(resultPath) == 2, "and completing a set does not disturb its rounds")

os.execute("rm -rf " .. diskFiles.quoteForShell(root))
