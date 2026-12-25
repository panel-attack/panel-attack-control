--- Sit a league host in the online lobby and play whoever challenges it, a first-to set each
--- Open the game first with `launch user-id=<id> username=<name>` so it logs in to that account.
--- Every room asks for ranked, so a challenger who wants a ranked game gets one whenever the server allows it. After
--- each set the host leaves the room and takes the next challenger, someone other than the last one whenever anyone
--- else is waiting. Controllers plugged in are ignored. While nobody else is waiting, the host plays its rivals, the
--- one rated closest first, a first-to-five set a room so people waiting for it are not kept out long, and at most a
--- number of ranked games against each rival in each six hour window of a UTC day.
--- @arg cpu  A folder under common/engine/computerPlayers, the host's CPU
--- @arg entry  What the host is called in the tally, its league entry and difficulty
--- @arg firstTo  Wins that decide a set, 10 by default
--- @arg level  The level the champion plays at, 10 by default whatever the profile says
--- @arg difficulty  A named CPU difficulty (copper, bronze, silver, gold, diamond) the CPU plays at, full strength when left out
--- @arg tallyFile  The file each set's line is appended to
--- @arg stopFile  The champion leaves the lobby once this file exists, checked between sets only
--- @arg loginFile  The file the server's answer to the login is written to
--- @arg server  The address to play on, such as localhost, instead of the public server
--- @arg port  The server's port, 49569 by default
--- @arg rankedRivals  The public ids of the players the host plays ranked while nobody else is waiting, separated by commas
--- @arg rankedGamesPerWindow  The most ranked games the host plays against one rival in a six hour window, 20 by default
--- @arg rankedLog  The file each ranked game's line is appended to, and the window's games are counted from
--- @arg unrankedRivals  The public ids of rivals the host plays even when the server will not rank the game, separated by
---   commas; their games count toward the same cap

local GameModes = require("common.data.GameModes")
local NetClient = require("client.src.network.NetClient")
local CpuProvider = require("client.src.debug.CpuProvider")
local Challengers = require("tools.panelAttackControlRuntime.scripts.cpu.league.Challengers")
local CpuSeat = require("tools.panelAttackControlRuntime.scripts.cpu.league.CpuSeat")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.cpu.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.cpu.league.Controllers")
local levelPreset = require("tools.panelAttackControlRuntime.scripts.lib.levelPreset")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- the champion always reads itself as the left side, so a game it won is "left"
local CHAMPION = "left"
-- a person picks a character and readies up in their own time, and may wander off between games
local HUMAN_READY_FRAMES = 60 * 60 * 5
-- how long a challenge just accepted may take to open the room
local ROOM_OPEN_FRAMES = 60 * 15
-- how long a room just left may take to hand the client back to the lobby on the server
local LOBBY_RETURN_FRAMES = 60 * 15
-- how long logging in again may take, and how many times in a row it is tried before giving up
local RELOGIN_FRAMES = 60 * 60
local RELOGINS = 3
-- after playing a rival, how long the host takes only others in the lobby, so a person has time to challenge it
local OTHERS_FIRST_SECONDS = 30
-- how long a rival that did not answer a challenge goes unchallenged, and one the server would not rank is not played
local UNANSWERED_RIVAL_SECONDS = 120
local UNRANKED_RIVAL_SECONDS = 60 * 60

---@class ChallengeSetInProgress
---@field challenger string
---@field championWins integer
---@field challengerWins integer
---@field championLevels string[] every level the champion played the set at
---@field challengerLevels string[] every level the challenger played the set at
---@field rivalId string? the rival's public id, for a ranked room against a rival, which leaves no tally line
---@field rankedGamesLeft integer? ranked games left this window against the rival of a rival's room

---The time now in UTC, as the tally and the ranked log write it, such as 2026-11-30T07:15:00Z.
---@return string
local function getUtcTime()
  return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

---Who the host plays ranked while nobody else is waiting, and what it has played them.
---@class Rivals
---@field ids table<string, true> every rival, ranked or not
---@field unranked table<string, true> the rivals played even when the server does not rank the game
---@field gamesPerWindow integer
---@field logPath string?
---@field setAsideUntil table<string, number> when each rival set aside may be played again, in os.time seconds
---@field unansweredUntil table<string, number> when each rival that left a challenge unanswered may be challenged again;
---its own challenge is still taken before then, as it was most likely challenging the host meanwhile
---@field othersFirstUntil number until when, in os.time seconds, only others are taken from the lobby

---@param bot ScriptBot
---@return Rivals
local function readRivals(bot)
  local ids = Challengers.parseRivalIds(bot:getArg("rankedRivals"))
  local unranked = Challengers.parseRivalIds(bot:getArg("unrankedRivals"))
  for publicId in pairs(unranked) do
    ids[publicId] = true
  end

  return {ids = ids, unranked = unranked,
          gamesPerWindow = assert(tonumber(bot:getArg("rankedGamesPerWindow", "20")), "--rankedGamesPerWindow must be a number"),
          logPath = bot:getArg("rankedLog"), setAsideUntil = {}, unansweredUntil = {}, othersFirstUntil = 0}
end

---The ranked games played against each rival in the current six hour window.
---@param rivals Rivals
---@return table<string, integer>
local function countRankedGamesThisWindow(rivals)
  local lines = {}
  local file = rivals.logPath and io.open(rivals.logPath, "r")
  if file then
    for line in file:lines() do
      lines[#lines + 1] = line
    end
    file:close()
  end

  return Challengers.countRankedGames(lines, Challengers.getRankedWindow(getUtcTime()))
end

---@param rivals Rivals
---@param publicId string
local function logRankedGame(rivals, publicId)
  local file = assert(io.open(assert(rivals.logPath, "playing rivals ranked needs --rankedLog=<path>"), "a"))
  file:write(Challengers.formatRankedLine(getUtcTime(), publicId) .. "\n")
  file:close()
end

---Appends the set to the league's tally. A challenger who walked away before a single game ended
---played nothing worth keeping, so that set leaves no line, and neither does a room of ranked games
---against a rival, which the ranked log keeps.
---@param bot ScriptBot
---@param set ChallengeSetInProgress
---@param finished boolean
---@param rivals Rivals
local function recordSet(bot, set, finished, rivals)
  bot:log(string.format("set against %s %s at %d-%d, levels %s and %s", set.challenger,
                        finished and "finished" or "left", set.championWins, set.challengerWins,
                        Challengers.formatLevels(set.championLevels), Challengers.formatLevels(set.challengerLevels)))
  if set.rivalId then
    rivals.othersFirstUntil = os.time() + OTHERS_FIRST_SECONDS
    return
  end
  if not finished and set.championWins + set.challengerWins == 0 then
    return
  end

  local path = assert(bot:getArg("tallyFile"), "hosting challenges needs --tallyFile=<path>")
  local file = assert(io.open(path, "a"))
  file:write(Challengers.formatTallyLine(getUtcTime(), bot:getArg("entry", "unknown"), set.challenger,
                                   set.championWins, set.challengerWins, finished,
                                   Challengers.formatLevels(set.championLevels),
                                   Challengers.formatLevels(set.challengerLevels)) .. "\n")
  file:close()
end

---Challenges a player, which accepts a challenge they already sent, and waits for the room to open.
---@param bot ScriptBot
---@param publicId any as the lobby keys the player
---@param name string
---@return boolean opened
local function openRoomWith(bot, publicId, name)
  local netClient = GAME.netClient
  netClient:challengePlayerById(publicId, GameModes.IDs.TWO_PLAYER_VS)
  local opened = bot:waitForState(function(state)
    return state.scene ~= "LobbyScene"
  end, ROOM_OPEN_FRAMES)
  if not opened then
    netClient:withdrawChallengeForId(publicId, GameModes.IDs.TWO_PLAYER_VS)
    bot:log(name .. " did not come into the room")
  end

  return opened
end

---@param name string
---@param rivalId string?
---@param rankedGamesLeft integer?
---@return ChallengeSetInProgress
local function newSet(name, rivalId, rankedGamesLeft)
  return {challenger = name, championWins = 0, challengerWins = 0, championLevels = {}, challengerLevels = {},
          rivalId = rivalId, rankedGamesLeft = rankedGamesLeft}
end

---Opens a room with the next challenger: anyone waiting who is not a rival, then a playable rival waiting, then a
---playable rival in the lobby the host challenges itself. Nil when there is nobody to play or they did not come.
---@param bot ScriptBot
---@param lastChallenger string?
---@param rivals Rivals
---@return ChallengeSetInProgress?
local function openNextRoom(bot, lastChallenger, rivals)
  local lobby = GAME.netClient.lobbyDataV2
  local localId = GAME.localPlayer.publicId
  local waiting = Challengers.listWaiting(lobby, localId, GameModes.IDs.TWO_PLAYER_VS)
  local now = os.time()
  local gamesThisWindow = countRankedGamesThisWindow(rivals)
  local rankable = Challengers.filterRivalsInRatingRange(rivals.ids, lobby.players or {}, localId, rivals.unranked)
  local playable = now < rivals.othersFirstUntil and {}
                   or Challengers.filterPlayableRivals(rankable, gamesThisWindow, rivals.gamesPerWindow, rivals.setAsideUntil, now)
  local challenger, ranked = Challengers.pickNext(waiting, lastChallenger, rivals.ids, playable)
  if challenger then
    local isRankedRival = ranked and not rivals.unranked[tostring(challenger.publicId)]
    bot:log(string.format("accepting %s%s, %d waiting", challenger.name, isRankedRival and " ranked" or "", #waiting))
    if not openRoomWith(bot, challenger.publicId, challenger.name) then
      return nil
    end
    if not ranked then
      return newSet(challenger.name)
    end
    local rivalId = tostring(challenger.publicId)
    return newSet(challenger.name, rivalId, rivals.gamesPerWindow - (gamesThisWindow[rivalId] or 0))
  end
  if #waiting > 0 then
    return nil
  end

  local challengeable = Challengers.filterPlayableRivals(playable, gamesThisWindow, rivals.gamesPerWindow, rivals.unansweredUntil, now)
  local rivalKey = Challengers.pickRivalToChallenge(lobby.players or {}, localId, challengeable, gamesThisWindow)
  if not rivalKey then
    return nil
  end
  local rivalId = tostring(rivalKey)
  local name = tostring(lobby.players[rivalKey].name)
  bot:log(string.format("challenging %s%s, %d games played this window", name, rivals.unranked[rivalId] and "" or " ranked",
                        gamesThisWindow[rivalId] or 0))
  if not openRoomWith(bot, rivalKey, name) then
    rivals.unansweredUntil[rivalId] = now + UNANSWERED_RIVAL_SECONDS
    return nil
  end

  return newSet(name, rivalId, rivals.gamesPerWindow - (gamesThisWindow[rivalId] or 0))
end

---Puts the champion on the modern preset of the level it plays at. The room carries each player's
---level to the other side, so this is set before every ready rather than trusted to the profile.
---@param level integer
local function holdLevel(level)
  local player = GAME.localPlayer
  levelPreset.hold(player, level)
end

---Notes the level each side is playing the match on screen at.
---@param set ChallengeSetInProgress
local function addMatchLevels(set)
  local room = GAME.battleRoom
  for _, player in ipairs(room and room.players or {}) do
    local levels = player.isLocal and set.championLevels or set.challengerLevels
    Challengers.addLevel(levels, Challengers.getLevel(player.settings))
  end
end

---Counts a game just played against a rival toward the window's games. A game the server did not rank against a
---rival meant to be played ranked ends the room and sets the rival aside for a while: ratings too far apart, or a
---rival not asking for ranked.
---@param bot ScriptBot
---@param set ChallengeSetInProgress
---@param rivals Rivals
---@param ranked boolean
local function countRivalGame(bot, set, rivals, ranked)
  if ranked or rivals.unranked[set.rivalId] then
    logRankedGame(rivals, set.rivalId)
    set.rankedGamesLeft = set.rankedGamesLeft - 1
    return
  end
  bot:log(string.format("the server did not rank the game against %s: %s", set.challenger,
                        tostring(GAME.battleRoom and GAME.battleRoom.rankedComments)))
  rivals.setAsideUntil[set.rivalId] = os.time() + UNRANKED_RIVAL_SECONDS
  set.rankedGamesLeft = 0
end

---Plays one match of the set with the seated CPU and scores it.
---@param bot ScriptBot
---@param set ChallengeSetInProgress
---@param rivals Rivals
local function playGame(bot, set, rivals)
  local act = function()
    local stack = OnlineRoom.findLocalClientStack()
    if stack then
      CpuProvider.playerFor(stack)
    end
    bot:wait(1)
    return 0
  end
  addMatchLevels(set)
  local ranked = GAME.battleRoom ~= nil and GAME.battleRoom.ranked == true
  local before = OnlineRoom.countRoomWins()
  local _, stalled, outcome = OnlineRoom.playUntilTheMatchEnds(bot, act, CHAMPION)
  if stalled then
    OnlineRoom.abandonRoom(bot, "the match clock stopped advancing")
    bot:waitSeconds(3)
    return
  end

  outcome = OnlineRoom.reconcileWithRoom(bot, outcome or "draw", before, CHAMPION)
  if outcome == CHAMPION then
    set.championWins = set.championWins + 1
  elseif outcome ~= "draw" then
    set.challengerWins = set.challengerWins + 1
  end
  bot:log(string.format("against %s: %d-%d, levels %s and %s%s", set.challenger, set.championWins, set.challengerWins,
                        Challengers.formatLevels(set.championLevels), Challengers.formatLevels(set.challengerLevels),
                        ranked and ", ranked" or ""))
  if set.rivalId then
    countRivalGame(bot, set, rivals, ranked)
  end
end

---Logs in again to the server that dropped the client, as the lobby scene does for a drop it sees,
---and waits for the lobby.
---@param bot ScriptBot
---@param attempt integer
---@return boolean inLobby
local function logInAgain(bot, attempt)
  bot:log("the server closed the connection; logging in again, attempt " .. attempt .. " of " .. RELOGINS)
  GAME.netClient:login(GAME.connected_server_ip, GAME.connected_server_port)

  return bot:waitForState(function()
    return GAME.netClient.state == NetClient.STATES.ONLINE
  end, RELOGIN_FRAMES)
end

---@param bot ScriptBot
local function playChallengers(bot)
  local cpuName = assert(bot:getArg("cpu"), "hosting challenges needs --cpu=<a folder under common/engine/computerPlayers>")
  local firstTo = tonumber(bot:getArg("firstTo", "10"))
  local level = assert(tonumber(bot:getArg("level", "10")), "--level must be a number")
  local stopFile = bot:getArg("stopFile")
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)
  CpuSeat.build(cpuName, level)
  local difficulty = bot:getArg("difficulty")
  assert(not difficulty or CpuProvider.setDifficulty(difficulty, false), "the game has no CPU difficulty named " .. tostring(difficulty))
  assert(CpuSeat.assign(cpuName), "the game has no CPU named " .. cpuName .. " to seat")
  bot:log("hosting challengers with CPU " .. cpuName .. " at difficulty " .. tostring(difficulty or "full") .. ", level " .. level
          .. ", first to " .. firstTo)

  OnlineRoom.enterLobby(bot)
  local rivals = readRivals(bot)

  ---@type ChallengeSetInProgress?
  local set = nil
  local lastChallenger = nil
  local relogins = 0
  local function isAskedToStop()
    return diskFiles.doesFileExist(stopFile)
  end

  while true do
    local scene = bot:getSceneName()
    if scene == "LobbyScene" then
      if set then
        -- back in the lobby with the set undecided: the challenger left the room
        recordSet(bot, set, false, rivals)
        set = nil
      end
      local inLobby = bot:waitForState(function()
        return GAME.netClient.state == NetClient.STATES.ONLINE
      end, LOBBY_RETURN_FRAMES)
      local offline = GAME.netClient.state == NetClient.STATES.OFFLINE
      local step = Challengers.decideLobbyStep(inLobby, isAskedToStop(), offline and relogins < RELOGINS)
      if step == "stop" then
        bot:log("asked to stop; leaving the lobby")
        bot:quit()
        return
      elseif step == "reconnect" then
        relogins = relogins + 1
        if logInAgain(bot, relogins) then
          relogins = 0
        end
      elseif step == "outOfLobby" then
        -- the league starts a fresh host, which logs in again
        bot:fail("the server does not have the host in the lobby, netclient state " .. tostring(GAME.netClient.state))
        return
      else
        OnlineRoom.closePlayerSubmenu(bot)
        set = openNextRoom(bot, lastChallenger, rivals)
        if set then
          lastChallenger = set.challenger
        else
          bot:waitSeconds(2)
        end
      end
    elseif OnlineRoom.isInCharacterSelect(bot) then
      holdLevel(level)
      -- the identity is prepared unranked; every room asks for ranked, which the server grants when both players do
      GAME.localPlayer:setWantsRanked(true)
      OnlineRoom.pressReady(bot, driver)
      local started = bot:waitForState(function(state)
        return not OnlineRoom.isCharacterSelect(state.scene)
      end, HUMAN_READY_FRAMES)
      if not started and OnlineRoom.isInCharacterSelect(bot) then
        OnlineRoom.abandonRoom(bot, "the challenger never readied up")
        bot:waitSeconds(3)
      end
    elseif OnlineRoom.isInOnlineMatch(bot) and not set then
      OnlineRoom.abandonRoom(bot, "a match with no set being played")
      bot:waitSeconds(3)
    elseif OnlineRoom.isInOnlineMatch(bot) then
      ---@cast set ChallengeSetInProgress
      playGame(bot, set, rivals)
      local rivalRoomOver = set.rivalId ~= nil
                            and Challengers.isRivalRoomOver(set.championWins, set.challengerWins, set.rankedGamesLeft)
      if rivalRoomOver or Challengers.isSetOver(firstTo, set.championWins, set.challengerWins) then
        recordSet(bot, set, true, rivals)
        set = nil
        OnlineRoom.leaveResultScreen(bot, driver)
        OnlineRoom.abandonRoom(bot, rivalRoomOver and "the set against the rival is over" or "the set is over")
        bot:waitSeconds(3)
      else
        OnlineRoom.leaveResultScreen(bot, driver)
      end
    elseif OnlineRoom.returnToLobby(bot, isAskedToStop) then
      bot:log("asked to stop while logged out")
      bot:quit()
      return
    end
  end
end

-- Any other error ends the client instead of leaving its window open with nothing driving it.
return function(bot)
  local ok, failure = xpcall(playChallengers, debug.traceback, bot)
  if not ok then
    bot:fail(tostring(failure))
  end
end
