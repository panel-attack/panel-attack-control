--- Play online matches against another game, as one side of a CPU league series
--- Both games challenge each other by name from the lobby, and whoever gets there second accepts.
--- Open the game first with `launch user-id=<id> username=<name>` so it logs in to that account.
--- @arg opponent  The player name to challenge, JamBoxTest2 by default
--- @arg play  cpu to play with a computer player, random to mash, random by default
--- @arg cpu  A folder under common/engine/computerPlayers, played with --play=cpu
--- @arg entry  The league entry this side plays, for the league's status page
--- @arg input  pad to play on the controller, keyboard by default
--- @arg server  localhost to play on a local server instead of the public one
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
local Lobby = require("client.src.scenes.Lobby")
local SessionLog = require("client.src.debug.SessionLog")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local InputTranslator = require("tools.panelAttackControlRuntime.scripts.league.InputTranslator")
local CpuGuard = require("tools.panelAttackControlRuntime.scripts.league.CpuGuard")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local SeriesFile = require("tools.panelAttackControlRuntime.scripts.league.SeriesFile")
local cpuPlay = require("tools.panelAttackControlRuntime.scripts.session.cpuPlay")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

-- everything a player's lobby submenu contains, used to tell an open submenu from the player list
local SUBMENU_ENTRIES = {vs = true, gm_time_attack = true, back = true}
-- how long a match may go without its clock moving, or a room without starting a match, before the
-- bot decides the room is wedged and leaves. Both sides abort a desynced match a few seconds apart,
-- and they come back out of step, which is how one ends up waiting in a match the other has left.
local STALL_FRAMES = 60 * 15
local READY_STALL_FRAMES = 60 * 90
-- the scene an online versus match runs in
local MATCH_SCENE = "GameBase"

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
---@type ThinkBudget?
local thinkBudget = nil

---@return string
local function thinkingReport()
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
local function asksReport(player)
  local implementation = player and player.implementation
  local statistics = implementation and implementation.statistics and implementation:statistics()
  local asks = statistics and statistics.asks
  if not asks then
    return "asks not counted"
  end

  return string.format("asks skipped=%d repeated=%d dropped=%d refusals=%d", asks.skipped, asks.repeated,
                       asks.dropped, statistics.refusals or 0)
end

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
local function heapReport()
  return string.format("heap=%.1fMB", collectgarbage("count") / 1024)
end

---@return string
local function queueReport()
  return string.format("queue worst span=%d held=%d empties=%d, backed up on %d of %d frames",
                       queueWatermark.span, queueWatermark.held, queueWatermark.empties,
                       queueWatermark.backedUpFrames, queueWatermark.frames)
end

-- Abandons the room the same way losing the connection does, which is the only way out of an
-- online match: online games do not support pause and character select's leave button is not
-- reachable once the match has started. Used when the room has stopped making progress at all.
---@param bot ScriptBot
---@param reason string
local function abandonRoom(bot, reason)
  bot:log("abandoning the room: " .. reason .. " | " .. bot:stateSummary())
  if GAME and GAME.battleRoom then
    pcall(function()
      GAME.battleRoom:shutdown()
      GAME.navigationStack:popToName("Lobby")
    end)
  end
end

---@param bot ScriptBot
---@return boolean
local function inCharacterSelect(bot)
  return string.find(tostring(bot:scene()), "CharacterSelect") ~= nil
end

-- The scene an online match runs in, by its exact name. Matching on "Game" instead also matches
-- EndlessGame and TimeAttackGame, so a bot that strayed into another mode happily reports playing
-- matches there while its opponent waits in a lobby it has left.
---@param bot ScriptBot
---@return boolean
local function inOnlineMatch(bot)
  return bot:scene() == MATCH_SCENE
end

-- Backs out of wherever a stray press landed the bot and returns it to the lobby. Pressing select
-- to get unstuck is what walked it into another mode in the first place: every menu takes select
-- as "go deeper", so the way out is escape, and popping the navigation stack when that is not
-- enough.
---@param bot ScriptBot
local function returnToLobby(bot)
  bot:log("unexpected scene " .. tostring(bot:scene()) .. ", returning to the lobby")
  for _ = 1, 4 do
    if bot:scene() == "Lobby" then
      return
    end
    bot:press("escape", 4)
    bot:waitSeconds(1)
  end

  if GAME and GAME.navigationStack then
    pcall(function()
      GAME.navigationStack:popToName("Lobby")
    end)
    bot:waitSeconds(1)
  end
end

-- Claims a device, puts the cursor on the ready button and readies up, checking the game's own
-- state at every step. Every one of these is a toggle or is eaten by whatever currently has focus,
-- so pressing blindly unreadies as often as it readies, and pressing while the cursor sits on the
-- leave button walks out of the room instead.
---@param bot ScriptBot
---@param driver table
local function readyUp(bot, driver)
  -- the device overlay wants a button held down to assign that device to the player, and it eats
  -- every press until it has one
  bot:repeatUntil(function()
    driver.press("Start", 40)
  end, function(state)
    return not state.overlayActive and state.hasDevice
  end, 8, 45)

  -- the cursor starts on the ready button but does not stay there: a match ends with it wherever
  -- the last press left it, and escape parks it on leave
  local onReady = bot:repeatUntil(function()
    driver.press("Up", 10)
  end, function(state)
    return state.cursorElement == "readyButton"
  end, 8, 20)
  if not onReady then
    bot:log("could not get the cursor onto the ready button: " .. bot:stateSummary())
  end

  bot:repeatUntil(function()
    driver.press("Start")
  end, function(state)
    return state.wantsReady == true
  end, 5, 45)
end

-- The computer player this run plays with, by name, or nil to mash.
---@param bot ScriptBot
---@return string? name a folder under common/engine/computerPlayers
local function cpuNameFor(bot)
  if bot:arg("play", "random") ~= "cpu" then
    return nil
  end

  -- Fatal, because a league client with no CPU named is a launcher bug whose symptom is subtle: it
  -- used to fall back to the working CPU, which had both sides playing the same brain while the
  -- series looked perfectly healthy.
  local name = bot:arg("cpu")
  assert(name, "a league client must be given --cpu=<a folder under common/engine/computerPlayers>")
  -- Built once here on a throwaway stack so a name that does not load fails the run at startup
  -- rather than on the first frame of the first match, twenty minutes into a series.
  ComputerPlayer.load(name, {clock = 0})
  -- The only record of which CPU actually played. Two clients are launched with different names,
  -- and without this the logs could not tell you whether each loaded the one it was given.
  bot:log("playing CPU " .. name)

  return name
end

-- Produces the league's neutral result from this client's view before the result screen replaces
-- the match. Only the nominated reporter writes it, so two clients never race on one result file.
--
-- Says why when it cannot read one. A set of twenty-five games was scored by the server's room
-- tally for twenty-four of them, because this returned no winner and the caller fell back - and
-- nothing recorded that it had, so a ladder that looked like it was reading its own matches had in
-- fact read one. Which of the three ways it failed is the whole question, and guessing at it from
-- the outside is what wasted the time: ClientMatch:getWinners returns nil until the engine has
-- ended, an empty list when no player matches a winning stack, and two entries on a tie.
---@param bot ScriptBot
---@param side string
---@return string
local function localMatchResult(bot, side)
  local match = gameState.currentMatch()
  if not match then
    local scene = gameState.currentScene()
    bot:log("the match could not be read: no match on the scene " .. tostring(scene and scene.name))
    return "draw"
  end

  local winners = match:getWinners()
  if type(winners) ~= "table" then
    bot:log(string.format("the match could not be read: no winners yet, ended=%s engineEnded=%s",
                          tostring(match.ended), tostring(match.engine and match.engine:hasEnded())))
    return "draw"
  end
  if #winners ~= 1 then
    bot:log(string.format("the match could not be read: %d winners, ended=%s", #winners, tostring(match.ended)))
    return "draw"
  end

  local localWon = winners[1].isLocal == true
  if localWon then
    return side
  end
  return side == "left" and "right" or "left"
end

---@param player table a room player
---@return integer
local function winsOf(player)
  return tonumber(player.wins) or 0
end

-- The server's own tally for the room, split into this client and the other one. The room score is
-- what the server actually recorded, and it survives the match scene being popped.
---@return table counts
local function roomWinCounts()
  local counts = {localPlayer = 0, opponent = 0}
  local room = GAME and GAME.battleRoom
  if not room or not room.players then
    return counts
  end
  for _, player in ipairs(room.players) do
    local wins = winsOf(player)
    if player.isLocal then
      counts.localPlayer = counts.localPlayer + wins
    else
      counts.opponent = counts.opponent + wins
    end
  end

  return counts
end

-- Asks the room who won a game this client could not read. A match the local side scored as nobody
-- winning is nearly always a match whose scene was popped before it could be read, and the league
-- throws those games away while the server counts them for somebody, which is how a first-to-ten
-- set ends with neither version on ten. A real tie moves neither count and stays a draw.
---@param bot ScriptBot
---@param outcome string
---@param before table room counts taken before the match
---@param side string
---@return string outcome
local function reconcileWithRoom(bot, outcome, before, side)
  if outcome ~= "draw" then
    return outcome
  end

  -- the room score arrives from the server a moment after the match ends
  for _ = 1, 180 do
    local after = roomWinCounts()
    local localGain = after.localPlayer - before.localPlayer
    local opponentGain = after.opponent - before.opponent
    if localGain == 1 and opponentGain == 0 then
      bot:log("the match could not be read locally; the room scored it for this client")
      return side
    end
    if opponentGain == 1 and localGain == 0 then
      bot:log("the match could not be read locally; the room scored it for the opponent")
      return side == "left" and "right" or "left"
    end
    bot:wait(1)
  end

  return "draw"
end

-- Plays until the game says the match is over, or until the match stops advancing. A match whose
-- opponent has left never ends on its own: it keeps running and taking input with its clock frozen,
-- so "play until it ends" is a loop with no exit unless the clock is watched as well.
---@param bot ScriptBot
---@param act fun(): integer takes one turn and reports how many presses it made
---@param side string which side of the league series this client is playing
---@return integer actions
---@return boolean stalled
---@return string? outcome the league result, read while the match was still on screen
local function playUntilTheMatchEnds(bot, act, side)
  local actions = 0
  local lastClock = bot:state().matchClock
  local lastProgressFrame = bot:frame()
  if lastClock == nil then
    -- refusing to guess: a clock that cannot be read is not a clock that has stopped, and treating
    -- it as one abandons every match that outlives the stall timeout
    bot:log("the match reports no clock, playing without a stall guard")
  end

  while bot:scene() == MATCH_SCENE do
    if bot:matchEnded() then
      -- read the winner here, while the match is still the scene on top. The pop can beat the
      -- script to it by a few frames, and the match object goes with the scene, leaving nothing to
      -- read but a game that looks like nobody won it.
      return actions, false, localMatchResult(bot, side)
    end

    actions = actions + act()

    local clock = bot:state().matchClock
    if clock == nil then
      lastProgressFrame = bot:frame()
    elseif clock ~= lastClock then
      lastClock = clock
      lastProgressFrame = bot:frame()
    elseif bot:frame() - lastProgressFrame > STALL_FRAMES then
      return actions, true, nil
    end
  end

  return actions, false, nil
end

-- One frame of play. The version says what should be held on this frame and the translator turns
-- that into the keys that have to change, which is the only thing the online arena does that the
-- headless one does not: there the same input goes straight to the stack.
---@param bot ScriptBot
---@param driver table
---@param decide fun(stack: table): string
---@param translator InputTranslator
---@return integer presses
local function planningFrame(bot, driver, decide, translator)
  local stack = gameState.localStack()
  local presses = 0
  if stack and stack.clock then
    local pressed, released = translator:step(decide(stack))
    -- released first, so a frame that lets go of one direction and takes another cannot briefly
    -- hold both
    for _, action in ipairs(released) do
      driver.release(action)
    end
    for _, action in ipairs(pressed) do
      driver.hold(action)
      presses = presses + 1
    end
  end
  bot:wait(1)

  return presses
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
local function serverSeriesComplete(firstTo, wins, resumedWins, side)
  local room = GAME and GAME.battleRoom
  if not room or not room.players then
    return false
  end
  if math.max(wins.left, wins.right) < firstTo - 1 then
    return false
  end
  local opposite = side == "left" and "right" or "left"
  for _, player in ipairs(room.players) do
    local carried = player.isLocal and resumedWins[side] or resumedWins[opposite]
    if winsOf(player) + carried >= firstTo then
      return true
    end
  end
  return false
end

---@param bot ScriptBot
---@return boolean
local function seriesMarkerExists(bot)
  local resultPath = bot:arg("resultFile")

  return resultPath ~= nil and SeriesFile.isComplete(resultPath)
end

---@param bot ScriptBot
---@param outcome string
---@param outcomes table
local function recordLeagueOutcome(bot, outcome, outcomes)
  outcomes[#outcomes + 1] = outcome
  if bot:arg("reporter", "false") == "true" then
    local resultPath = bot:arg("resultFile")
    assert(resultPath, "a league client needs --resultFile=<path>")
    local file = assert(io.open(resultPath, "a"))
    file:write(outcome .. "\n")
    file:flush()
    file:close()
  end
end

---@param bot ScriptBot
local function finishLeagueSeries(bot)
  SessionLog.flush("league game complete")
  local logPath = bot:arg("sessionLogFile")
  if logPath and SessionLog.sessionFile then
    local contents = love.filesystem.read("SessionLogs/" .. SessionLog.sessionFile)
    if contents then
      local logFile = assert(io.open(logPath, "w"))
      logFile:write(contents)
      logFile:close()
    end
  end
  if bot:arg("reporter", "false") == "true" then
    local resultPath = bot:arg("resultFile")
    assert(resultPath, "a league client needs --resultFile=<path>")
    -- Each round was appended as it ended and none of them is rewritten here: rewriting made a late
    -- quit race with the launcher and could leave the file empty after a set the windows visibly
    -- completed. Only the marker is written.
    SeriesFile.complete(resultPath)
  end
  bot:quit()
end

-- Tells the launcher how the login went, so it can start the other client only once the server has
-- accepted this one, and give up on the attempt when it has not. Written once the server has
-- answered; the answer is what the lobby shows the player, and a refusal is quoted verbatim.
---@param bot ScriptBot
---@param login table the loginFinished result once it has arrived
local function reportLogin(bot, login)
  local path = bot:arg("loginFile")
  -- shorter than the launcher's login timeout, so this report is what it reads rather than its own
  local answered = bot:waitForState(function()
    return login.result ~= nil
  end, 60 * 90)
  local report
  if not answered then
    report = "no answer from the server within 90 seconds"
  elseif login.result.loggedIn then
    report = "logged in"
  else
    -- the message is a header line, the reason, and a ban duration when the server sent one
    local reason = tostring(login.result.message):gsub("^[^\n]*\n", ""):gsub("\n", "; ")
    report = "denied: " .. reason
  end
  bot:log("login: " .. report)
  if path then
    local file = assert(io.open(path, "w"))
    file:write(report .. "\n")
    file:close()
  end
  if report ~= "logged in" then
    bot:fail(report)
  end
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
  bot:log(string.format("match %d started on frame %d | %s | %s", matchNumber, bot:frame(), heapReport(),
                        queueReport()))
  resetQueueWatermark()
  -- The arena's limits apply to the match and not to the menus around it: a CPU is being held
  -- to a human rate of play, and the frames spent readying up are not play. A fresh budget per
  -- match so nothing can be carried over from the last one. ComputerPlayer owns the input allowance
  -- as well, so nothing here hands one to the press driver - that would bill a version twice.
  local translator = InputTranslator.new()
  -- A fresh player per match, built on the first frame the match's own stack exists, so nothing
  -- can be carried over from the last one. Its budgets are the game's, applied by ComputerPlayer.
  local player = nil
  -- A decision that fails is an idle frame and a log line, as it is headlessly. The client never
  -- closes over it: a CPU that has stopped deciding idles out the series, which the ladder can
  -- score, where a closed window left the other side alone in the room.
  local guard = CpuGuard.new(KeyDataEncoding.idle)
  local decide = cpuName and function(stack)
    local input, failure = guard:decide(function()
      if not player then
        player = ComputerPlayer.load(cpuName, stack, gameState.engineMatch())
        thinkBudget = player.thinkBudget
      end

      return player:nextInput(stack)
    end)
    if failure then
      bot:log(cpuName .. " skipped a failed decision on frame " .. tostring(stack.clock)
              .. " and idles until one succeeds: " .. failure)
    end

    return input
  end
  local mashes = 0
  local act = decide and function()
    return planningFrame(bot, driver, decide, translator)
  end or function()
    mashes = mashes + cpuPlay.mashingTurn(bot, driver, mashes)
    return 1
  end

  local roomScoreBeforeMatch = roomWinCounts()
  local actions, stalled, matchOutcome = playUntilTheMatchEnds(bot, act, side)
  -- whatever the last frame left held, let go of: a key still down walks the cursor through the
  -- result screen and into the next room's character select
  for _, action in ipairs(translator:release()) do
    driver.release(action)
  end
  bot:log(string.format("match %d ended on frame %d after %d presses | %s | %s | %s | %s", matchNumber,
                        bot:frame(), actions, thinkingReport(), asksReport(player), heapReport(), queueReport()))
  thinkBudget = nil
  if stalled then
    abandonRoom(bot, "the match clock stopped advancing")
    bot:waitSeconds(3)
  end

  return stalled and "draw" or reconcileWithRoom(bot, matchOutcome or "draw", roomScoreBeforeMatch, side)
end

-- Presses past the result screen until the game has left the match of its own accord.
---@param bot ScriptBot
---@param driver table
local function leaveResultScreen(bot, driver)
  -- the game over screen holds for a second before it will take a key
  bot:waitSeconds(1.5)
  local exits = 0
  while inOnlineMatch(bot) and exits < 40 do
    exits = exits + 1
    driver.press("Start")
    bot:wait(20)
  end
end

---@param bot ScriptBot
local function play(bot)
  local opponent = bot:arg("opponent", "JamBoxTest2")
  local driver = inputDrivers.create(bot, bot:arg("input", "keyboard") == "pad")
  local cpuName = cpuNameFor(bot)
  local firstTo = tonumber(bot:arg("firstTo", ""))
  local maxGames = tonumber(bot:arg("maxGames", "")) or math.huge
  local side = bot:arg("side", "left")
  local isReporter = bot:arg("reporter", "false") == "true"
  -- A previous attempt at this series may have played most of it already. Those rounds were played
  -- on a public server against a live opponent and there is no way to play them again, so this
  -- client finishes the set rather than starting the count over. The launcher has already decided
  -- the rounds on disk belong to this pairing; an unrelated series leaves nothing here to read.
  -- Every round of this set in one list: the ones an earlier attempt played, and then the ones
  -- played here as each finishes. One list and not a score beside it, because a score kept
  -- separately is a second place to update, and the two come apart the moment a round is recorded
  -- anywhere but where the score is counted.
  local outcomes = firstTo and SeriesFile.read(bot:arg("resultFile", "")) or {}
  local resumedWins = SeriesFile.wins(outcomes)
  local resumedRounds = #outcomes
  bot:log("driving with the " .. driver.kind .. " playing " .. bot:arg("play", "random")
          .. ", hunting for opponent " .. opponent)
  if resumedRounds > 0 then
    bot:log(string.format("resuming a series at %d-%d after %d round(s) played by an earlier attempt",
                          resumedWins.left, resumedWins.right, resumedRounds))
  end
  bot:watch(sampleQueue)

  local login = {}
  GAME.netClient:connectSignal("loginFinished", login, function(_, result)
    login.result = result
  end)
  if bot:arg("server") == "localhost" then
    -- The local debug-server menu is optional and requires a persisted UI setting. Pushing its
    -- scene directly keeps an unattended league entirely self-contained.
    GAME.navigationStack:push(Lobby({serverIp = "localhost"}))
  else
    menus.openMainMenuEntry(bot, "mm_2_vs_online")
  end

  -- logging in and receiving the first lobby state takes a moment
  bot:waitForScene("Lobby", 60 * 60 * 2)
  reportLogin(bot, login)
  bot:waitSeconds(5)

  local matchNumber = 0
  local lastScene = nil
  while true do
    -- a full trace of where the game goes and what it believed at the time, which is the only way
    -- to tell a bot that pressed the wrong thing from a room the server closed
    local currentScene = bot:scene()
    if currentScene ~= lastScene then
      bot:log(string.format("f%d scene %s -> %s | %s", bot:frame(), tostring(lastScene), tostring(currentScene),
                            bot:stateSummary()))
      lastScene = currentScene
    end

    -- The reporter can finish a few frames before the other client receives the final server
    -- score. The shared marker closes that window before the room readies up for another game.
    if firstTo and currentScene ~= MATCH_SCENE and seriesMarkerExists(bot) then
      finishLeagueSeries(bot)
      return
    end

    -- back in the lobby means the set ended, so find the opponent and challenge again
    if bot:scene() == "Lobby" then
      -- A player submenu left open hides the lobby list, and every entry the cursor can reach is
      -- one of the submenu's own, so searching inside it just walks in circles. Walk to its back
      -- entry and take it, which returns the cursor to the list of players.
      local guard = 0
      while SUBMENU_ENTRIES[tostring(bot:selectedText())] and guard < 12 do
        guard = guard + 1
        if bot:selectedText() == "back" then
          bot:tap("return", 30)
          bot:wait(30)
        else
          bot:tap("down")
        end
      end

      if challengeByName(opponent) then
        bot:log("challenged " .. opponent .. " on frame " .. bot:frame())
      else
        bot:log("opponent " .. opponent .. " not in lobby data: " .. bot:stateSummary())
      end

      -- give the other side real time to answer before proposing again
      bot:waitForState(function(state)
        return state.scene ~= "Lobby"
      end, 900)
    elseif inCharacterSelect(bot) then
      readyUp(bot, driver)

      -- both sides ready is what starts the match, so wait on the game rather than on a guess, and
      -- say what the room looked like if it never gets there
      local started = bot:waitForState(function(state)
        return string.find(tostring(state.scene), "CharacterSelect") == nil
      end, READY_STALL_FRAMES)
      if not started and inCharacterSelect(bot) then
        -- readied up and nothing happened, so the other side is not coming: leave and challenge
        -- again rather than sit here for the rest of the night
        abandonRoom(bot, "readied up but the match never started")
        bot:waitSeconds(3)
      end
    elseif inOnlineMatch(bot) then
      matchNumber = matchNumber + 1
      local outcome = playOneMatch(bot, driver, cpuName, side, matchNumber)
      if firstTo then
        recordLeagueOutcome(bot, outcome, outcomes)
        local wins = SeriesFile.wins(outcomes)
        -- Only the reporter decides a series is over, and the other client leaves when it sees the
        -- marker the reporter writes. The two do not agree on the score: each reads its own match,
        -- most of them cannot be read at all and fall back to the room's tally, and the two clients
        -- reach that tally a moment apart. Whichever one concluded first used to quit on its own
        -- reading - and if that was the client not writing the result, the reporter was left alone
        -- in a room challenging somebody who had gone home, so a set that had been played out
        -- reported nothing and was replayed from the beginning.
        if isReporter and (wins.left >= firstTo or wins.right >= firstTo or #outcomes >= maxGames
            or serverSeriesComplete(firstTo, wins, resumedWins, side)) then
          finishLeagueSeries(bot)
          return
        end
      elseif bot:arg("oneGame", "false") == "true" then
        -- Recorded before the series is finished, because finishing it writes the marker the
        -- launcher is waiting on beside a result file it expects to have something in it.
        recordLeagueOutcome(bot, outcome, outcomes)
        finishLeagueSeries(bot)
        return
      end

      leaveResultScreen(bot, driver)
    else
      returnToLobby(bot)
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
