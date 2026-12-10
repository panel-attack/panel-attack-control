--- Replay saved versus games headless and write how each stack stood while the other's garbage grew, travelled and landed
--- Plays replays from a folder anywhere on disk without writing to it and writes one tab separated line per stack whenever the sender's telegraph, the stack's incoming queue, its garbage on the board or its chain changes, and every tenth frame between: column heights, garbage panels, chain, telegraph, queue, stop, presses, swaps by side and raises since the line before.
--- @required dir  An absolute folder of replays
--- @required out  An absolute file to write the lines to
--- @arg games  How many replays to play, 100 by default
--- @arg match  Only replays whose file name contains this text, L10-.*-L10-VS by default (a Lua pattern)
--- @arg names  An absolute file of replay names, one a line, to play instead of every match in the folder
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local json = require("common.lib.dkjson")
local Match = require("common.engine.Match")
local ReplayV3 = require("common.data.ReplayV3")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

local MOUNT = "telegraphDump"
local MAX_FRAMES = 60 * 60 * 60
local EVERY = 10

---Column heights of the coloured panels, the garbage panels on the board, the highest row holding garbage and how many rows hold it.
local function getHeights(stack)
  local columns, garbage, garbageTop, garbageRows = {}, 0, 0, 0
  for col = 1, stack.width do
    columns[col] = 0
  end
  for row = 1, #stack.panels do
    local rowHasGarbage = false
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage then
        garbage = garbage + 1
        rowHasGarbage = true
      elseif panel.color ~= 0 then
        columns[col] = row
      end
    end
    if rowHasGarbage then
      garbageTop = row
      garbageRows = garbageRows + 1
    end
  end

  return table.concat(columns, ","), garbage, garbageTop, garbageRows
end

---The sender's staged garbage as the receiver's telegraph shows it: c<rows> for a chain (+ while it grows), w<width> for a combo, m for metal.
local function describeTelegraph(queue)
  local parts = {}
  for i = #queue.stagedGarbage, 1, -1 do
    local garbage = queue.stagedGarbage[i]
    if garbage.isChain then
      parts[#parts + 1] = "c" .. garbage.height .. (garbage.finalized and "" or "+")
    elseif garbage.isMetal then
      parts[#parts + 1] = "m"
    else
      parts[#parts + 1] = "w" .. garbage.width
    end
  end
  local transit = 0
  for i = queue.transitTimers.first, queue.transitTimers.last do
    local list = queue.garbageInTransit[queue.transitTimers[i]]
    if list then
      for _, garbage in ipairs(list) do
        transit = transit + (garbage.isChain and garbage.height or 1)
      end
    end
  end
  if transit > 0 then
    parts[#parts + 1] = "t" .. transit
  end

  return #parts > 0 and table.concat(parts, " ") or "-"
end

local function describeIncoming(stack)
  local parts = {}
  local staged = stack.incomingGarbage.stagedGarbage
  for i = #staged, 1, -1 do
    local garbage = staged[i]
    parts[#parts + 1] = garbage.isChain and ("c" .. garbage.height) or (garbage.isMetal and "m" or ("w" .. garbage.width))
  end

  return #parts > 0 and table.concat(parts, " ") or "-"
end

local function newTally()
  return {presses = 0, swapsLeft = 0, swapsRight = 0, raises = 0, held = {}}
end

local function tallyInputs(tally, stack)
  local keys = KeyDataEncoding.base64decode[stack.confirmedInput[stack.clock] or KeyDataEncoding.idle] or {}
  if keys[1] then
    tally.raises = tally.raises + 1
  end
  for bit = 2, 6 do
    if keys[bit] and not tally.held[bit] then
      tally.presses = tally.presses + 1
      if bit == 2 then
        if stack.cur_col <= 3 then
          tally.swapsLeft = tally.swapsLeft + 1
        else
          tally.swapsRight = tally.swapsRight + 1
        end
      end
    end
    tally.held[bit] = keys[bit]
  end
end

local function playReplay(path, name, out)
  local text = love.filesystem.read(path)
  local decoded = text and json.decode(text)
  local ok, replay = pcall(ReplayV3.createFromTable, decoded, true)
  if not ok or not replay then
    return "unreadable"
  end
  local built, match = pcall(Match.createFromReplay, replay)
  if not built or not match or #match.stacks ~= 2 then
    return "unreadable"
  end
  for _, stack in ipairs(match.stacks) do
    stack:setMaxRunsPerFrame(1)
  end
  match:start()
  local tallies = {newTally(), newTally()}
  local last = {"", ""}
  local lines = {}
  local frames = 0
  while not match:hasEnded() and frames < MAX_FRAMES do
    frames = frames + 1
    match:run()
    for side, stack in ipairs(match.stacks) do
      if not stack:game_ended() then
        local sender = match.stacks[3 - side]
        local tally = tallies[side]
        tallyInputs(tally, stack)
        local columns, garbage, garbageTop, garbageRows = getHeights(stack)
        local tele = describeTelegraph(sender.outgoingGarbage)
        local queue = describeIncoming(stack)
        local key = tele .. "|" .. queue .. "|" .. garbage .. "|" .. stack.chain_counter
        if key ~= last[side] or stack.clock % EVERY == 0 then
          last[side] = key
          lines[#lines + 1] = table.concat({name, side, stack.clock, columns, garbage, stack.chain_counter, tele, queue,
                                            stack.stop_time, stack.shake_time, stack.health or 0, stack.cur_col, tally.presses,
                                            tally.swapsLeft, tally.swapsRight, tally.raises, sender.chain_counter,
                                            garbageTop, garbageRows}, "\t")
          tallies[side] = newTally()
          tallies[side].held = tally.held
        end
      end
    end
  end
  local recorded = tonumber(string.match(name, "P(%d)%s*wins"))
  local winners = match:getWinners()
  if recorded and not (#winners == 1 and winners[1] == match.stacks[recorded]) then
    return "diverged"
  end
  for _, line in ipairs(lines) do
    out:write(line, "\n")
  end
  out:write(table.concat({name, "end", match.stacks[1].clock, match.stacks[1].game_over_clock or -1,
                          match.stacks[2].game_over_clock or -1}, "\t"), "\n")
  return nil
end

return function(bot)
  local dir = bot:getArg("dir")
  local wanted = cpuRun.getNumberArg(bot, "games", 100)
  local pattern = bot:getArg("match") or "L10%-.*%-L10%-VS"
  assert(love.filesystem.mountFullPath(dir, MOUNT, "read"), "could not read " .. dir)
  local out = assert(io.open(bot:getArg("out"), "w"))

  quietLogging.runQuietly(function()
    local names = {}
    local listed = bot:getArg("names")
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
    local stride = math.max(1, math.floor(#names / wanted))
    local games, refused = 0, {unreadable = 0, diverged = 0}
    for index = 1, #names, stride do
      if games >= wanted then
        break
      end
      local why = playReplay(MOUNT .. "/" .. names[index], names[index], out)
      if why then
        refused[why] = refused[why] + 1
      else
        games = games + 1
      end
      out:flush()
    end
    bot:log(string.format("%d games written (refused %d unreadable, %d diverged)", games, refused.unreadable, refused.diverged))
  end)
  out:close()
  love.filesystem.unmountFullPath(dir)
end
