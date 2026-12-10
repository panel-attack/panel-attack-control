--- Play online matches against another game, as one side of a CPU league series
--- Both games challenge each other by name from the lobby, and whoever gets there second accepts.
--- Open the game first with `launch user-id=<id> username=<name>` so it logs in to that account.
--- @arg opponent  The player name to challenge
--- @arg play  cpu to play with a computer player, random to mash, random by default
--- @arg cpu  A folder under common/engine/computerPlayers, played with --play=cpu
--- @arg entry  The league entry this side plays, for the league's status page
--- @arg input  pad to play on the controller, keyboard by default
--- @arg server  The address to play on, such as localhost, instead of the public server
--- @arg port  The server's port, 49569 by default
--- @arg firstTo  Wins that decide the series; without it matches go on until stopped
--- @arg maxGames  Games after which the series ends, no limit by default
--- @arg side  The league side this game plays, left or right, left by default
--- @arg resultFile  The file each game's winner is appended to
--- @arg sessionLogFile  The file the session log is copied to when the series ends
--- @arg loginFile  The file the server's answer to the login is written to
--- @flag reporter  This side writes the results and decides when the series is over
--- @flag oneGame  End after one match when no firstTo is given

-- Reproduces sessions that only go wrong while connected. After a match both sides land back in
-- character select rather than the lobby, so the loop lives there and simply readies up again,
-- which is how a real pair plays a long set. --input=pad exercises the joystick path a keyboard
-- only run never touches.
local GameModes = require("common.data.GameModes")
local SessionLog = require("client.src.debug.SessionLog")
local CpuProvider = require("client.src.debug.CpuProvider")
local CpuSeat = require("tools.panelAttackControlRuntime.scripts.cpu.league.CpuSeat")
local SeriesFile = require("tools.panelAttackControlRuntime.scripts.cpu.league.SeriesFile")
local cpuPlay = require("tools.panelAttackControlRuntime.scripts.session.cpuPlay")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.cpu.league.Controllers")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.cpu.league.OnlineRoom")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- how long a readied-up room may go without starting a match before the bot decides the other side
-- is not coming and leaves
local READY_STALL_FRAMES = 60 * 90

-- Challenges the named player straight from the lobby data instead of walking the menu to them.
-- Walking is not stable: the entry text carries the player's rating and gains a request or received
-- suffix while challenges are in flight, and the list re-sorts on every lobby update, so the cursor
-- moves under the bot and it ends up cycling. Names are unique in the lobby, ids are exact, and
-- challengePlayerById always proposes rather than toggling the way pressing vs twice does.
---@param name string
---@return boolean challenged
local function challengeByName(name)
  local netClient = GAME and GAME.netClient
  local lobbyData = netClient and netClient.lobbyDataV2
  if not lobbyData or not lobbyData.players then
    return false
  end

  for publicId, player in pairs(lobbyData.players) do
    if player.name == name and publicId ~= GAME.localPlayer.publicId then
      netClient:challengePlayerById(publicId, GameModes.IDs.TWO_PLAYER_VS)
      return true
    end
  end

  return false
end

-- The worst the server queue has looked since the last reset. Growth there is what is suspected of
-- making an online session get slower the longer it runs, but the queue resets itself to empty the
-- moment it drains, so reading it at the end of a match always reports an empty queue no matter how
-- badly it backed up in between. Only a per frame watermark sees it at all.
local queueWatermark = {span = 0, held = 0, empties = 0, frames = 0, backedUpFrames = 0}

---Takes this frame's reading of the server queue into the watermark.
---Takes this frame's reading of the server queue into the watermark.
local function sampleQueue()
  local netClient = GAME and GAME.netClient
  local queue = netClient and netClient.tcpClient and netClient.tcpClient.receivedMessageQueue
  if not queue then
    return
  end

  local span = math.max(queue.last - queue.first + 1, 0)
  queueWatermark.frames = queueWatermark.frames + 1
  if queue:size() > 0 then
    queueWatermark.backedUpFrames = queueWatermark.backedUpFrames + 1
  end
  queueWatermark.span = math.max(queueWatermark.span, span)
  queueWatermark.held = math.max(queueWatermark.held, queue:size())
  queueWatermark.empties = math.max(queueWatermark.empties, queue.empties)
end

-- What the CPU spent deciding this match, for the line written when it ends. The budget itself is
-- the accounting: ComputerPlayer charges every frame against it, so nothing here has
-- to shadow those numbers.
---@param player table? the ComputerPlayer, nil before the first frame
---@return string
local function describeThinking(player)
  local thinkBudget = player and player.thinkBudget
  if not thinkBudget then
    return "thinking not measured"
  end

  return string.format("thinking %.0fms total, worst frame %.1fms, %d over the %.0fms ceiling",
                       thinkBudget:charged() * 1000, thinkBudget:worst() * 1000, thinkBudget:overruns(),
                       thinkBudget.ceiling * 1000)
end

---What the version says about how it was asked, where it keeps count: the frames it was not asked
---on and the ones it was asked on twice move the frame its plans are pressed on, which is the
---first thing to look at when two copies of one version stop playing the same game.
---@param player table? the ComputerPlayer, nil before the first frame
---@return string
local function describeAsks(player)
  local implementation = player and player.implementation
  local statistics = implementation and implementation.statistics and implementation:statistics()
  local asks = statistics and statistics.asks
  if not asks then
    return "asks not counted"
  end

  return string.format("asks skipped=%d repeated=%d dropped=%d refusals=%d", asks.skipped, asks.repeated,
                       asks.dropped, statistics.refusals or 0)
end

---Starts the watermark over, for the next match.
---Starts the watermark over, for the next match.
local function resetQueueWatermark()
  queueWatermark.span = 0
  queueWatermark.held = 0
  queueWatermark.empties = 0
  queueWatermark.frames = 0
  queueWatermark.backedUpFrames = 0
end

-- What lua is holding right now. Reported per match because the suspicion is that the heap grows
-- across a set rather than within any one match, which only a per match series can show.
---@return string
local function describeHeap()
  return string.format("heap=%.1fMB", collectgarbage("count") / 1024)
end

---The watermark as the match lines print it.
---The watermark as the match lines print it.
---@return string
local function describeQueue()
  return string.format("queue worst span=%d held=%d empties=%d, backed up on %d of %d frames",
                       queueWatermark.span, queueWatermark.held, queueWatermark.empties,
                       queueWatermark.backedUpFrames, queueWatermark.frames)
end

-- The computer player this run plays with, by name, or nil to mash.
---@param bot ScriptBot
---@return string? name a folder under common/engine/computerPlayers
local function prepareCpu(bot)
  if bot:getArg("play", "random") ~= "cpu" then
    return nil
  end

  -- Fatal, because a league client with no CPU named is a launcher bug whose symptom is subtle: it
  -- used to fall back to the working CPU, which had both sides playing the same brain while the
  -- series looked perfectly healthy.
  local name = bot:getArg("cpu")
  assert(name, "a league client must be given --cpu=<a folder under common/engine/computerPlayers>")
  CpuSeat.build(name)
  assert(CpuSeat.assign(name), "the game has no CPU named " .. name .. " to seat")
  -- The only record of which CPU actually played. Two clients are launched with different names,
  -- and without this the logs could not tell you whether each loaded the one it was given.
  bot:log("playing CPU " .. name)

  return name
end

-- Online rooms receive the authoritative running score from the server.  The local outcome list
-- is still useful for the league artifact, but it can lag one network tick behind the result
-- screen.  Use the room score as a second (and decisive) first-to guard so a final game cannot
-- fall through into another ready-up cycle.
--
-- The lag it covers is one game, so the local tally has to be within one game of the server before
-- the room score is allowed to end the series. The two counts drift apart for real when a game ends
-- in a local draw: the league scores a draw as no result, while the server records a winner, so the
-- server can reach ten while the league is still two or three wins short. Ending the series there
-- reports a set nobody won, which the league refuses, and the whole ladder stops.
--
-- The room's own tally counts this room only. A series resumed after a failed attempt is finishing a
-- set whose earlier rounds were played in a room that no longer exists, so what the previous attempt
-- recorded is added back before the count is read. Without that the guard can never fire on a
-- resumed set, and with it wrongly applied it fires on the first game.
---@param firstTo integer
---@param wins table<string, integer> the wins the league has counted, by side
---@param resumedWins table<string, integer> wins carried in from a previous attempt, by side
---@param side string which side of the series this client is playing
---@return boolean
local function isServerSeriesComplete(firstTo, wins, resumedWins, side)
  local room = GAME and GAME.battleRoom
  if not room or not room.players then
    return false
  end
  if math.max(wins.left, wins.right) < firstTo - 1 then
    return false
  end
  local opposite = OnlineRoom.getOppositeSide(side)
  for _, player in ipairs(room.players) do
    local carried = player.isLocal and resumedWins[side] or resumedWins[opposite]
    if OnlineRoom.getWins(player) + carried >= firstTo then
      return true
    end
  end
  return false
end

---@param bot ScriptBot
---@return boolean
local function doesSeriesMarkerExist(bot)
  local resultPath = bot:getArg("resultFile")

  return resultPath ~= nil and SeriesFile.isComplete(resultPath)
end

---Whether this client writes the results and decides when the series is over.
---@param bot ScriptBot
---@return boolean
local function isReporter(bot)
  return bot:getArg("reporter", "false") == "true"
end

---The file the reporter appends each round to and writes the marker beside.
---@param bot ScriptBot
---@return string
local function getResultPath(bot)
  return assert(bot:getArg("resultFile"), "a league client needs --resultFile=<path>")
end

---Adds a round to the series, and to the result file where this client is the reporter.
---@param bot ScriptBot
---@param outcome string
---@param outcomes table
local function recordLeagueOutcome(bot, outcome, outcomes)
  outcomes[#outcomes + 1] = outcome
  if isReporter(bot) then
    local file = assert(io.open(getResultPath(bot), "a"))
    file:write(outcome .. "\n")
    file:flush()
    file:close()
  end
end

---Ends the series: copies the session log out, has the reporter write the marker, and quits.
---@param bot ScriptBot
local function finishLeagueSeries(bot)
  SessionLog.flush("league game complete")
  local logPath = bot:getArg("sessionLogFile")
  if logPath and SessionLog.sessionFile then
    local contents = love.filesystem.read("SessionLogs/" .. SessionLog.sessionFile)
    if contents then
      assert(diskFiles.writeFile(logPath, contents), "cannot write " .. logPath)
    end
  end
  if isReporter(bot) then
    -- Each round was appended as it ended and none of them is rewritten here: rewriting made a late
    -- quit race with the launcher and could leave the file empty after a set the windows visibly
    -- completed. Only the marker is written.
    SeriesFile.complete(getResultPath(bot))
  end
  bot:quit()
end

-- One online match, from the frame its scene appears to a result the series can be scored by. The
-- result screen is deliberately left up: the reporter writes the series marker between the two, and
-- the launcher and the other client are both sitting waiting on that marker.
---@param bot ScriptBot
---@param driver table
---@param cpuName string? the CPU this client plays with, or nil to mash
---@param side string which side of the league series this client is playing
---@param matchNumber integer
---@return string outcome the league result of the match
local function playOneMatch(bot, driver, cpuName, side, matchNumber)
  bot:log(string.format("match %d started on frame %d | %s | %s", matchNumber, bot:getFrame(), describeHeap(),
                        describeQueue()))
  resetQueueWatermark()
  -- The game plays the seated CPU itself: on the match's first frame CpuProvider builds a fresh one
  -- for its stack, under the game's own budgets, and every frame hands what it decided straight to
  -- the stack. A decision that fails is an idle frame and the CPU is built again from the live board,
  -- so a CPU that has stopped deciding idles out the series rather than closing the client. This only
  -- keeps hold of the player for the line written when the match ends.
  local player = nil
  local mashes = 0
  local act = cpuName and function()
    local stack = OnlineRoom.findLocalClientStack()
    player = stack and CpuProvider.playerFor(stack) or player
    bot:wait(1)
    return 0
  end or function()
    mashes = mashes + cpuPlay.takeMashingTurn(bot, driver, mashes)
    return 1
  end

  local roomScoreBeforeMatch = OnlineRoom.countRoomWins()
  local actions, stalled, matchOutcome = OnlineRoom.playUntilTheMatchEnds(bot, act, side)
  local played = cpuName and ("played by " .. cpuName) or string.format("after %d presses", actions)
  bot:log(string.format("match %d ended on frame %d %s | %s | %s | %s | %s", matchNumber, bot:getFrame(), played,
                        describeThinking(player), describeAsks(player), describeHeap(), describeQueue()))
  if stalled then
    OnlineRoom.abandonRoom(bot, "the match clock stopped advancing")
    bot:waitSeconds(3)
  end

  return stalled and "draw" or OnlineRoom.reconcileWithRoom(bot, matchOutcome or "draw", roomScoreBeforeMatch, side)
end

---@param bot ScriptBot
local function play(bot)
  local opponent = bot:getArg("opponent")
  assert(opponent, "an online series must be given --opponent=<the player name to challenge>")
  local wantsPad = bot:getArg("input", "keyboard") == "pad"
  if not wantsPad then
    Controllers.ignore()
  end
  local driver = inputDrivers.create(bot, wantsPad)
  local cpuName = prepareCpu(bot)
  local firstTo = tonumber(bot:getArg("firstTo", ""))
  local maxGames = tonumber(bot:getArg("maxGames", "")) or math.huge
  local side = bot:getArg("side", "left")
  -- A previous attempt at this series may have played most of it already. Those rounds were played
  -- on a public server against a live opponent and there is no way to play them again, so this
  -- client finishes the set rather than starting the count over. The launcher has already decided
  -- the rounds on disk belong to this pairing; an unrelated series leaves nothing here to read.
  -- Every round of this set in one list: the ones an earlier attempt played, and then the ones
  -- played here as each finishes. One list and not a score beside it, because a score kept
  -- separately is a second place to update, and the two come apart the moment a round is recorded
  -- anywhere but where the score is counted.
  local outcomes = firstTo and SeriesFile.read(bot:getArg("resultFile", "")) or {}
  local resumedWins = SeriesFile.countWins(outcomes)
  local resumedRounds = #outcomes
  bot:log("driving with the " .. driver.kind .. " playing " .. bot:getArg("play", "random")
          .. ", hunting for opponent " .. opponent)
  if resumedRounds > 0 then
    bot:log(string.format("resuming a series at %d-%d after %d round(s) played by an earlier attempt",
                          resumedWins.left, resumedWins.right, resumedRounds))
  end
  bot:watch(sampleQueue)

  OnlineRoom.enterLobby(bot)

  local matchNumber = 0
  local lastScene = nil
  while true do
    -- a full trace of where the game goes and what it believed at the time, which is the only way
    -- to tell a bot that pressed the wrong thing from a room the server closed
    local currentScene = bot:getSceneName()
    if currentScene ~= lastScene then
      bot:log(string.format("f%d scene %s -> %s | %s", bot:getFrame(), tostring(lastScene), tostring(currentScene),
                            bot:summarizeState()))
      lastScene = currentScene
    end

    -- The reporter can finish a few frames before the other client receives the final server
    -- score. The shared marker closes that window before the room readies up for another game.
    if firstTo and currentScene ~= OnlineRoom.MATCH_SCENE and doesSeriesMarkerExist(bot) then
      finishLeagueSeries(bot)
      return
    end

    -- back in the lobby means the set ended, so find the opponent and challenge again
    if bot:getSceneName() == "LobbyScene" then
      OnlineRoom.closePlayerSubmenu(bot)
      if challengeByName(opponent) then
        bot:log("challenged " .. opponent .. " on frame " .. bot:getFrame())
      else
        bot:log("opponent " .. opponent .. " not in lobby data: " .. bot:summarizeState())
      end

      -- give the other side real time to answer before proposing again
      bot:waitForState(function(state)
        return state.scene ~= "LobbyScene"
      end, 900)
    elseif OnlineRoom.isInCharacterSelect(bot) then
      OnlineRoom.pressReady(bot, driver)

      -- both sides ready is what starts the match, so wait on the game rather than on a guess, and
      -- say what the room looked like if it never gets there
      local started = bot:waitForState(function(state)
        return not OnlineRoom.isCharacterSelect(state.scene)
      end, READY_STALL_FRAMES)
      if not started and OnlineRoom.isInCharacterSelect(bot) then
        -- readied up and nothing happened, so the other side is not coming: leave and challenge
        -- again rather than sit here for the rest of the night
        OnlineRoom.abandonRoom(bot, "readied up but the match never started")
        bot:waitSeconds(3)
      end
    elseif OnlineRoom.isInOnlineMatch(bot) then
      matchNumber = matchNumber + 1
      local outcome = playOneMatch(bot, driver, cpuName, side, matchNumber)
      if firstTo then
        recordLeagueOutcome(bot, outcome, outcomes)
        local wins = SeriesFile.countWins(outcomes)
        -- Only the reporter decides a series is over, and the other client leaves when it sees the
        -- marker the reporter writes. The two do not agree on the score: each reads its own match,
        -- most of them cannot be read at all and fall back to the room's tally, and the two clients
        -- reach that tally a moment apart. Whichever one concluded first used to quit on its own
        -- reading - and if that was the client not writing the result, the reporter was left alone
        -- in a room challenging somebody who had gone home, so a set that had been played out
        -- reported nothing and was replayed from the beginning.
        if isReporter(bot) and (wins.left >= firstTo or wins.right >= firstTo or #outcomes >= maxGames
            or isServerSeriesComplete(firstTo, wins, resumedWins, side)) then
          finishLeagueSeries(bot)
          return
        end
      elseif bot:getArg("oneGame", "false") == "true" then
        -- Recorded before the series is finished, because finishing it writes the marker the
        -- launcher is waiting on beside a result file it expects to have something in it.
        recordLeagueOutcome(bot, outcome, outcomes)
        finishLeagueSeries(bot)
        return
      end

      OnlineRoom.leaveResultScreen(bot, driver)
    else
      OnlineRoom.returnToLobby(bot)
    end
  end
end

-- Any other error ends the client instead of leaving its window open: the script runner logs a
-- failed script and carries on with nothing driving the game, which looks from outside exactly
-- like a client that is playing.
return function(bot)
  local ok, failure = xpcall(play, debug.traceback, bot)
  if not ok then
    bot:fail(tostring(failure))
  end
end
