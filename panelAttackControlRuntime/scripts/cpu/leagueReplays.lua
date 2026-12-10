--- Play a league series' games again offline, on the same seeds and seats, and set each offline result beside the league's
--- Each replay's name says who sat where and who won; the two CPUs play that seed headless as many times as asked, so a
--- game that goes another way offline shows up as a disagreement rather than being lost in a total.
--- @required dir  The folder of the series' replays, absolute
--- @required as  The replay names mapped to CPU folders, NAME=FOLDER separated by commas
--- @arg repeats  How many times each game is played offline, 3 by default
--- @arg frames  The longest a game may run, 36000 by default
--- @arg level  The level both play at, 10 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")
local json = require("common.lib.dkjson")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- A replay's name: the version and the time it was saved, the two players with their levels, the mode and how it ended
-- (ReplayV3's filename), sometimes followed by a number that keeps the name unique
local REPLAY_PLAYERS = "^v%d+%-%d+%-%d+%-%d+%-%d+%-%d+%-%d+%-(.-)%-L%d+%-(.-)%-L%d+%-"

-- How the game a replay's name records ended: "P1wins", "P2wins" or "draw"
---@param name string
---@return string?
local function getEnding(name)
  return string.match(name, "%-(P[12]wins)[%-%.]") or string.match(name, "%-(draw)[%-%.]")
end

---@param text string NAME=FOLDER separated by commas
---@return table<string, string>
local function parseFolders(text)
  local byName = {}
  for pair in string.gmatch(text, "[^,]+") do
    local name, folder = string.match(pair, "^([^=]+)=(.+)$")
    byName[name] = folder
  end

  return byName
end

---@param path string
---@return integer seed
local function readSeed(path)
  local text = assert(cpuRun.readReplayText(path), "cannot read " .. path)
  local replay = json.decode(text)

  return replay.panelSource.seed
end

return function(bot)
  local dir = bot:getArg("dir")
  local byName = parseFolders(bot:getArg("as"))
  local repeats = cpuRun.getNumberArg(bot, "repeats", 3)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 36000)
  local level = cpuRun.getNumberArg(bot, "level", 10)

  quietLogging.runQuietly(function()
    local agreed, played = 0, 0
    local offlineWins = {}
    -- a replay's name starts with the time it was saved, so in name order the oldest comes first
    for _, name in ipairs(diskFiles.listFileNames(dir, "%.json$")) do
      local leftName, rightName = string.match(name, REPLAY_PLAYERS)
      local ending = getEnding(name)
      local left, right = byName[leftName], byName[rightName]
      assert(left and right, "no CPU folder given for " .. tostring(leftName) .. " or " .. tostring(rightName))
      local seed = readSeed(dir .. "/" .. name)
      local leagueWinner = ending == "P1wins" and left or ending == "P2wins" and right or "draw"
      local results = {}
      for _ = 1, repeats do
        local outcome = HeadlessMatch.play(left, right, seed, maxFrames, level)
        local winner = outcome == "left" and left or outcome == "right" and right or "draw"
        results[#results + 1] = winner
        offlineWins[winner] = (offlineWins[winner] or 0) + 1
        played = played + 1
        agreed = agreed + (winner == leagueWinner and 1 or 0)
      end
      bot:log(string.format("seed %d: %s left, %s right; league %s; offline %s", seed, left, right, leagueWinner,
                            table.concat(results, " ")))
    end
    local totals = {}
    for winner, count in pairs(offlineWins) do
      totals[#totals + 1] = winner .. " " .. count
    end
    table.sort(totals)
    bot:log(string.format("offline agreed with the league in %d of %d games; offline wins: %s", agreed, played,
                          table.concat(totals, ", ")))
  end)
end
