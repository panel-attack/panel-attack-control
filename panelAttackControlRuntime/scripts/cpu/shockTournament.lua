--- Play two CPUs against each other over a set of seeds and count how each played its shock panels
--- Like cpu/tournament, with the level's shock frequency replaceable so shock panels come up often. Per game and side:
--- panels popped, shock panels that arrived, shock matches, shock panels taken, shock panels left standing at those
--- matches (stranded), shock rows sent, and shock panels still on the board at the end. With --boards, every board
--- a side settled with enough shock panels standing is written out in cpu/shockBoards' file format.
--- @required cpu  The challenger, a folder under common/engine/computerPlayers
--- @required opponent  The champion, a folder under common/engine/computerPlayers
--- @arg seeds  How many seeds to play, 5 by default
--- @arg frames  The longest a game may run, 7200 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg level  The level both play at, 10 by default
--- @arg shockFrequency  Pops per shock panel queued for both, the level's own by default (12 at level 1, 41 at level 10)
--- @arg shockCap  The most shock panels queued at once, the level's own by default (21 at level 1, 3 at level 10); a
---                 row that rises takes one from the queue, two while more than three are queued
--- @arg raiseEvery  Frames between rows pushed up on both sides, 0 by default: no rise but the level's own
--- @arg raiseRows  How many rows each push lifts a stack, 2 by default; a stack over row 8 is not pushed
--- @arg out  An absolute file to write one tab separated line per stack to
--- @arg boards  An absolute file to write the boards with shock panels standing to, for cpu/shockBoards
--- @arg boardShock  How many shock panels a board needs standing to be written, 3 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local shockTally = require("tools.panelAttackControlRuntime.scripts.cpu.shockTally")
local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

-- the longest a raise waits for its rows, through the rise locks of the player's own clears
local RAISE_WINDOW = 300
-- a raise is not pushed on a stack standing this high
local RAISE_CEILING = 8

-- No swap under way and no block shaking the stack: a row can be pushed under panels that clear or fall.
local function isQuietEnoughToRise(stack)
  if stack:swapQueued() or stack.shake_time > 0 then
    return false
  end
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      if stack.panels[row][col].state == "swapping" then
        return false
      end
    end
  end

  return true
end

local function findTopRow(stack)
  local top = 0
  for row = 1, 12 do
    for col = 1, stack.width do
      if stack.panels[row][col].color ~= 0 then
        top = row
      end
    end
  end

  return top
end

-- A settled board as rows top row first, or nil while anything on it moves or a block stands on it.
local function getSettledRows(stack)
  local rows, top = {}, 0
  for row = 1, 12 do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage or (panel.color ~= 0 and panel.state ~= "normal") then
        return nil
      end
      if panel.color ~= 0 then
        top = row
      end
    end
  end
  for row = top, 1, -1 do
    local line = ""
    for col = 1, stack.width do
      line = line .. stack.panels[row][col].color
    end
    rows[#rows + 1] = line
  end

  return rows
end

local function countShockStanding(stack)
  local count = 0
  for row = 1, 12 do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color == 8 and not panel.isGarbage then
        count = count + 1
      end
    end
  end

  return count
end

return function(bot)
  local challenger = bot:getArg("cpu")
  local champion = bot:getArg("opponent")
  local seedCount = cpuRun.getNumberArg(bot, "seeds", 5)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 7200)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local shockFrequency = bot:getArg("shockFrequency") and cpuRun.getNumberArg(bot, "shockFrequency", 0)
  local shockCap = bot:getArg("shockCap") and cpuRun.getNumberArg(bot, "shockCap", 0)
  local raiseEvery = cpuRun.getNumberArg(bot, "raiseEvery", 0)
  local raiseRows = cpuRun.getNumberArg(bot, "raiseRows", 2)
  local outPath = bot:getArg("out")
  local boardsPath = bot:getArg("boards")
  local boardShock = cpuRun.getNumberArg(bot, "boardShock", 3)
  cpuRun.applySwitches(bot)

  bot:log(string.format("%s vs %s at level %d, shock frequency %s, shock cap %s, %s, shock play counted", challenger,
                        champion, level, shockFrequency and tostring(shockFrequency) or "the level's own",
                        shockCap and tostring(shockCap) or "the level's own",
                        raiseEvery > 0 and string.format("%d rows raised every %d frames", raiseRows, raiseEvery) or "no raise held"))
  bot:log("seed\tside\tresult\tframes\trose\t" .. shockTally.HEADER)
  local out = outPath and assert(io.open(outPath, "w"))
  if out then
    out:write("seed\tside\tresult\tframes\trose\t" .. shockTally.HEADER .. "\n")
  end
  local boards = boardsPath and assert(io.open(boardsPath, "w"))
  local boardsWritten = 0

  quietLogging.runQuietly(function()
    local wins, losses, draws = 0, 0, 0
    local sums = {shockTally.new(), shockTally.new()}
    for offset = 1, seedCount do
      local seed = cpuRun.getSeed(startIndex + offset)
      local names = {challenger, champion}
      local tallies = {shockTally.new(), shockTally.new()}

      local mode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS)
      local match = Match(GeneratorSource(seed, true), mode.matchRules)
      local stacks = {}
      for side = 1, 2 do
        local levelData = LevelPresets.getModern(level)
        if shockFrequency then
          levelData:setShockFrequency(shockFrequency)
        end
        if shockCap then
          levelData:setShockCap(shockCap)
        end
        stacks[side] = match:createStackWithSettings(levelData, false, "controller")
        stacks[side]:setMaxRunsPerFrame(1)
      end
      match:addTarget(stacks[1], stacks[2])
      match:addTarget(stacks[2], stacks[1])
      match:start()
      for side = 1, 2 do
        match.computerPlayers[side] = ComputerPlayer.load(names[side], stacks[side], match)
      end

      local rowsMade, subscribers = {0, 0}, {}
      for side = 1, 2 do
        subscribers[side] = {side = side}
        stacks[side]:connectSignal("newRow", subscribers[side], function(subscriber)
          rowsMade[subscriber.side] = rowsMade[subscriber.side] + 1
        end)
      end
      -- Rows pushed up on both sides on a schedule, through the engine's own new_row as a raise that completes
      -- does, but under panels still clearing or falling: a shock panel only ever comes up with a row, and these
      -- players keep their stacks active and in stop time too long for the rise or a held raise to bring one.
      local raising = {nil, nil}
      local frames, winner = 0, "draw"
      local lastBoardAt = {-1000, -1000}
      for frame = 1, maxFrames do
        if raiseEvery > 0 and frame % raiseEvery == 0 then
          for side = 1, 2 do
            raising[side] = {until_ = frame + RAISE_WINDOW, rows = rowsMade[side] + raiseRows}
          end
        end
        for side, stack in ipairs(stacks) do
          if raising[side] and (frame > raising[side].until_ or rowsMade[side] >= raising[side].rows or stack:game_ended()) then
            raising[side] = nil
          end
          if raising[side] and isQuietEnoughToRise(stack) and findTopRow(stack) <= RAISE_CEILING then
            stack.stop_time = 0
            stack:new_row()
          end
        end
        HeadlessMatch.runFrame(match)
        frames = frames + 1
        for side, stack in ipairs(stacks) do
          shockTally.tallyFrame(tallies[side], stack)
          if boards and not stack:game_ended() and stack.clock - lastBoardAt[side] >= 300 and countShockStanding(stack) >= boardShock then
            local rows = getSettledRows(stack)
            if rows then
              lastBoardAt[side] = stack.clock
              boardsWritten = boardsWritten + 1
              boards:write(string.format("seed %d %s f%d\n%s\n\n", seed, names[side], stack.clock, table.concat(rows, "\n")))
              boards:flush()
            end
          end
        end
        if match:hasEnded() then
          local winners = match:getWinners()
          if #winners == 1 then
            winner = winners[1] == stacks[1] and "left" or "right"
          end
          break
        end
      end

      local result = winner == "draw" and "draw" or (winner == "left" and "win" or "loss")
      if result == "draw" then
        draws = draws + 1
      elseif result == "win" then
        wins = wins + 1
      else
        losses = losses + 1
      end
      for side, name in ipairs(names) do
        shockTally.finish(tallies[side], stacks[side])
        local line = string.format("%d\t%s\t%s\t%d\t%d\t%s", seed, name, side == 1 and result or "-", frames, rowsMade[side],
                                   shockTally.formatLine(tallies[side]))
        bot:log(line)
        if out then
          out:write(line .. "\n")
          out:flush()
        end
        for _, key in ipairs({"pops", "arrived", "matches", "taken", "strandedAtMatch", "rows", "left"}) do
          sums[side][key] = sums[side][key] + tallies[side][key]
        end
      end
    end
    for side, name in ipairs({challenger, champion}) do
      bot:log(string.format("total\t%s\t-\t-\t-\t%s", name, shockTally.formatLine(sums[side])))
    end
    bot:log(string.format("%s vs %s over %d games: %d wins, %d losses, %d draws", challenger, champion, seedCount, wins,
                          losses, draws))
    if boards then
      boards:close()
      bot:log(string.format("%d boards with %d or more shock panels standing written to %s", boardsWritten, boardShock, boardsPath))
    end
    if out then
      out:close()
    end
  end)
end
