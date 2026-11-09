--- Sit a league host in the online lobby and play whoever challenges it, a first-to set each
--- Open the game first with `launch user-id=<id> username=<name>` so it logs in to that account.
--- The rooms are unranked. After each set the host leaves the room and takes the next challenger,
--- someone other than the last one whenever anyone else is waiting. Controllers plugged in are ignored.
--- @arg cpu  A folder under common/engine/computerPlayers, the host's CPU
--- @arg entry  What the host is called in the tally, its league entry and difficulty
--- @arg firstTo  Wins that decide a set, 10 by default
--- @arg level  The level the champion plays at, 10 by default whatever the profile says
--- @arg difficulty  A named CPU difficulty (copper, bronze, silver, gold) the CPU plays at, full strength when left out
--- @arg tallyFile  The file each set's line is appended to
--- @arg stopFile  The champion leaves the lobby once this file exists, checked between sets only
--- @arg loginFile  The file the server's answer to the login is written to
--- @arg server  The address to play on, such as localhost, instead of the public server
--- @arg port  The server's port, 49569 by default

local GameModes = require("common.data.GameModes")
local NetClient = require("client.src.network.NetClient")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local CpuProvider = require("client.src.debug.CpuProvider")
local Challengers = require("tools.panelAttackControlRuntime.scripts.league.Challengers")
local CpuSeat = require("tools.panelAttackControlRuntime.scripts.league.CpuSeat")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.league.Controllers")
local levelPreset = require("tools.panelAttackControlRuntime.scripts.levelPreset")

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

---@class ChallengeSetInProgress
---@field challenger string
---@field championWins integer
---@field challengerWins integer
---@field championLevels string[] every level the champion played the set at
---@field challengerLevels string[] every level the challenger played the set at

---@param path string?
---@return boolean
local function fileExists(path)
  local file = path and io.open(path, "r")
  if file then
    file:close()
    return true
  end

  return false
end

---Appends the set to the league's tally. A challenger who walked away before a single game ended
---played nothing worth keeping, so that set leaves no line.
---@param bot ScriptBot
---@param set ChallengeSetInProgress
---@param finished boolean
local function recordSet(bot, set, finished)
  bot:log(string.format("set against %s %s at %d-%d, levels %s and %s", set.challenger,
                        finished and "finished" or "left", set.championWins, set.challengerWins,
                        Challengers.levelsText(set.championLevels), Challengers.levelsText(set.challengerLevels)))
  if not finished and set.championWins + set.challengerWins == 0 then
    return
  end

  local path = assert(bot:arg("tallyFile"), "hosting challenges needs --tallyFile=<path>")
  local file = assert(io.open(path, "a"))
  file:write(Challengers.tallyLine(os.date("!%Y-%m-%dT%H:%M:%SZ"), bot:arg("entry", "unknown"), set.challenger,
                                   set.championWins, set.challengerWins, finished,
                                   Challengers.levelsText(set.championLevels),
                                   Challengers.levelsText(set.challengerLevels)) .. "\n")
  file:close()
end

---Accepts the next challenger's challenge, which opens the room, or reports that nobody is waiting.
---@param bot ScriptBot
---@param lastChallenger string?
---@return string? challenger the name of the one accepted, once the room is open
local function acceptNextChallenger(bot, lastChallenger)
  local netClient = GAME.netClient
  local waiting = Challengers.waiting(netClient.lobbyDataV2, GAME.localPlayer.publicId, GameModes.IDs.TWO_PLAYER_VS)
  local challenger = Challengers.pick(waiting, lastChallenger)
  if not challenger then
    return nil
  end

  bot:log(string.format("accepting %s, %d waiting", challenger.name, #waiting))
  -- challenging a player who has already challenged this client is what accepts
  netClient:challengePlayerById(challenger.publicId, GameModes.IDs.TWO_PLAYER_VS)
  local opened = bot:waitForState(function(state)
    return state.scene ~= "Lobby"
  end, ROOM_OPEN_FRAMES)
  if not opened then
    netClient:withdrawChallengeForId(challenger.publicId, GameModes.IDs.TWO_PLAYER_VS)
    bot:log(challenger.name .. " did not come into the room")
    return nil
  end

  return challenger.name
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
local function noteLevels(set)
  local room = GAME.battleRoom
  for _, player in ipairs(room and room.players or {}) do
    local levels = player.isLocal and set.championLevels or set.challengerLevels
    Challengers.noteLevel(levels, Challengers.levelOf(player.settings))
  end
end

---Plays one match of the set with the seated CPU and scores it.
---@param bot ScriptBot
---@param set ChallengeSetInProgress
local function playGame(bot, set)
  local act = function()
    local stack = OnlineRoom.localClientStack()
    if stack then
      CpuProvider.playerFor(stack)
    end
    bot:wait(1)
    return 0
  end
  noteLevels(set)
  local before = OnlineRoom.roomWinCounts()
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
  bot:log(string.format("against %s: %d-%d, levels %s and %s", set.challenger, set.championWins, set.challengerWins,
                        Challengers.levelsText(set.championLevels), Challengers.levelsText(set.challengerLevels)))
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
local function host(bot)
  local cpuName = assert(bot:arg("cpu"), "hosting challenges needs --cpu=<a folder under common/engine/computerPlayers>")
  local firstTo = tonumber(bot:arg("firstTo", "10"))
  local level = assert(tonumber(bot:arg("level", "10")), "--level must be a number")
  local stopFile = bot:arg("stopFile")
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)
  -- built once so a CPU that does not load fails here and not in front of a challenger
  ComputerPlayer.load(cpuName, {clock = 0})
  local difficulty = bot:arg("difficulty")
  assert(not difficulty or CpuProvider.setDifficulty(difficulty, false), "the game has no CPU difficulty named " .. tostring(difficulty))
  assert(CpuSeat.seat(cpuName), "the game has no CPU named " .. cpuName .. " to seat")
  bot:log("hosting challengers with CPU " .. cpuName .. " at difficulty " .. tostring(difficulty or "full") .. ", level " .. level
          .. ", first to " .. firstTo)

  OnlineRoom.enterLobby(bot)
  -- the identity is prepared unranked; set here as well so a profile change can never rank these games
  GAME.localPlayer:setWantsRanked(false)

  ---@type ChallengeSetInProgress?
  local set = nil
  local lastChallenger = nil
  local relogins = 0
  while true do
    local scene = bot:scene()
    if scene == "Lobby" then
      if set then
        -- back in the lobby with the set undecided: the challenger left the room
        recordSet(bot, set, false)
        set = nil
      end
      local inLobby = bot:waitForState(function()
        return GAME.netClient.state == NetClient.STATES.ONLINE
      end, LOBBY_RETURN_FRAMES)
      local offline = GAME.netClient.state == NetClient.STATES.OFFLINE
      local step = Challengers.lobbyStep(inLobby, fileExists(stopFile), offline and relogins < RELOGINS)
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
        local challenger = acceptNextChallenger(bot, lastChallenger)
        if challenger then
          set = {challenger = challenger, championWins = 0, challengerWins = 0, championLevels = {},
                 challengerLevels = {}}
          lastChallenger = challenger
        else
          bot:waitSeconds(2)
        end
      end
    elseif OnlineRoom.inCharacterSelect(bot) then
      holdLevel(level)
      OnlineRoom.readyUp(bot, driver)
      local started = bot:waitForState(function(state)
        return string.find(tostring(state.scene), "CharacterSelect") == nil
      end, HUMAN_READY_FRAMES)
      if not started and OnlineRoom.inCharacterSelect(bot) then
        OnlineRoom.abandonRoom(bot, "the challenger never readied up")
        bot:waitSeconds(3)
      end
    elseif OnlineRoom.inOnlineMatch(bot) and not set then
      OnlineRoom.abandonRoom(bot, "a match with no set being played")
      bot:waitSeconds(3)
    elseif OnlineRoom.inOnlineMatch(bot) then
      ---@cast set ChallengeSetInProgress
      playGame(bot, set)
      if Challengers.setOver(firstTo, set.championWins, set.challengerWins) then
        recordSet(bot, set, true)
        set = nil
        OnlineRoom.leaveResultScreen(bot, driver)
        OnlineRoom.abandonRoom(bot, "the set is over")
        bot:waitSeconds(3)
      else
        OnlineRoom.leaveResultScreen(bot, driver)
      end
    else
      OnlineRoom.returnToLobby(bot)
    end
  end
end

-- Any other error ends the client instead of leaving its window open with nothing driving it.
return function(bot)
  local ok, failure = xpcall(host, debug.traceback, bot)
  if not ok then
    bot:fail(tostring(failure))
  end
end
