--- Replay saved versus games headless and describe how their players play
--- Reads replays from a folder anywhere on disk without writing to it, plays each through the engine and prints, over every stack, how fast it presses, how hard it bursts, how tall it stands, how it chains and how long it lasts.
--- @required dir  An absolute folder of replays, such as one rank of the main save's replays/by_rank
--- @arg games  How many replays to play, 100 by default
--- @arg match  Only replays whose file name contains this text, L10-.*-L10-VS by default (a Lua pattern)
--- @arg label  What to call the folder in the output, its last path part by default
--- @arg stacks  An absolute file to write one tab separated line per stack to, for sorting stacks by who played them
--- @arg names  An absolute file of replay names, one a line, to play instead of every match in the folder
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local stackStyle = require("tools.panelAttackControlRuntime.scripts.cpu.stackStyle")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local json = require("common.lib.dkjson")
local Match = require("common.engine.Match")
local ReplayV3 = require("common.data.ReplayV3")

local MOUNT = "replayProfile"
-- the frames a game may run before it is given up on: an hour, longer than any ranked game
local MAX_FRAMES = 60 * 60 * 60

---The share of values at or below a quantile of a sorted list.
---@param sorted number[]
---@param q number
---@return number
local function quantile(sorted, q)
  if #sorted == 0 then
    return 0
  end

  return sorted[math.max(1, math.ceil(q * #sorted))]
end

---Plays one replay through and returns a tally per stack, or nil when it is not a two player game that can be played.
---A game whose winner on replay is not the one its file name records was not replayed as it was played, and is
---refused with the reason "diverged".
---@param path string
---@return table[]?
---@return string? why
local function playReplay(path)
  local text = love.filesystem.read(path)
  local decoded = text and json.decode(text)
  local ok, replay = pcall(ReplayV3.createFromTable, decoded, true)
  if not ok or not replay then
    return nil, "unreadable"
  end
  local built, match = pcall(Match.createFromReplay, replay)
  if not built or not match or #match.stacks ~= 2 then
    return nil, "unreadable"
  end
  for _, stack in ipairs(match.stacks) do
    stack:setMaxRunsPerFrame(1)
  end
  match:start()
  local tallies = {stackStyle.newTally(), stackStyle.newTally()}
  local frames = 0
  while not match:hasEnded() and frames < MAX_FRAMES do
    frames = frames + 1
    match:run()
    for index, stack in ipairs(match.stacks) do
      if not stack:game_ended() then
        stackStyle.tallyFrame(tallies[index], stack)
      end
    end
  end
  local recorded = tonumber(string.match(path, "P(%d)%s*wins"))
  local winners = match:getWinners()
  if recorded and not (#winners == 1 and winners[1] == match.stacks[recorded]) then
    return nil, "diverged"
  end
  return tallies
end

return function(bot)
  local dir = bot:arg("dir")
  local wanted = cpuRun.number(bot, "games", 100)
  local pattern = bot:arg("match") or "L10%-.*%-L10%-VS"
  local label = bot:arg("label") or string.match(dir, "([^/]+)/?$")
  assert(love.filesystem.mountFullPath(dir, MOUNT, "read"), "could not read " .. dir)

  quietLogging.quietly(function()
    local names = {}
    local listed = bot:arg("names")
    if listed then
      for line in io.lines(listed) do
        names[#names + 1] = line
      end
    else
      for _, name in ipairs(love.filesystem.getDirectoryItems(MOUNT)) do
        if string.find(name, pattern) then
          names[#names + 1] = name
        end
      end
    end
    table.sort(names)
    -- spread over the folder rather than its first days
    local stride = math.max(1, math.floor(#names / wanted))
    local stacks, games, refused = {}, 0, {unreadable = 0, diverged = 0}
    for index = 1, #names, stride do
      if games >= wanted then
        break
      end
      local tallies, why = playReplay(MOUNT .. "/" .. names[index])
      if tallies then
        games = games + 1
        for side, tally in ipairs(tallies) do
          tally.name, tally.side = names[index], side
          stacks[#stacks + 1] = tally
        end
      else
        refused[why] = refused[why] + 1
      end
    end

    local apm, bursts, seconds, rows, raises, frames, chains = {}, {{}, {}, {}}, {}, 0, 0, 0, {}
    for _, tally in ipairs(stacks) do
      if tally.frames > 0 then
        frames = frames + tally.frames
        rows = rows + tally.rows
        raises = raises + tally.raises
        apm[#apm + 1] = #tally.pressedAt / (tally.frames / 3600)
        seconds[#seconds + 1] = tally.frames / 60
        for w, window in ipairs(stackStyle.BURST_WINDOWS) do
          bursts[w][#bursts[w] + 1] = stackStyle.mostInAWindow(tally.pressedAt, window)
        end
        for length, count in pairs(tally.chains) do
          chains[length] = (chains[length] or 0) + count
        end
      end
    end
    local stacksFile = bot:arg("stacks")
    if stacksFile then
      local out = assert(io.open(stacksFile, "w"))
      for _, tally in ipairs(stacks) do
        out:write(stackStyle.line(tally, tally.name, tally.side) .. "\n")
      end
      out:close()
    end
    table.sort(apm)
    table.sort(seconds)
    for w = 1, #stackStyle.BURST_WINDOWS do
      table.sort(bursts[w])
    end
    local minutes = frames / 3600
    local chainParts = {}
    for length = 2, 13 do
      if chains[length] then
        chainParts[#chainParts + 1] = string.format("x%d %.2f", length, chains[length] / minutes)
      end
    end

    bot:log(string.format("%s: %d games (refused %d unreadable, %d diverged), %d stacks, %.1f stack-minutes", label, games,
                          refused.unreadable, refused.diverged, #stacks, minutes))
    bot:log(string.format("  game seconds p10/p50/p90: %.0f / %.0f / %.0f", quantile(seconds, 0.1), quantile(seconds, 0.5),
                          quantile(seconds, 0.9)))
    bot:log(string.format("  actions/min p10/p50/p90: %.0f / %.0f / %.0f", quantile(apm, 0.1), quantile(apm, 0.5), quantile(apm, 0.9)))
    for w, window in ipairs(stackStyle.BURST_WINDOWS) do
      bot:log(string.format("  most actions in %d frames p50/p90/max: %d / %d / %d", window, quantile(bursts[w], 0.5),
                            quantile(bursts[w], 0.9), bursts[w][#bursts[w]] or 0))
    end
    bot:log(string.format("  mean rows %.2f, raise frames %.1f%%", rows / math.max(1, frames), 100 * raises / math.max(1, frames)))
    bot:log(string.format("  chains/min %s", table.concat(chainParts, " ")))
  end)
  love.filesystem.unmountFullPath(dir)
end
