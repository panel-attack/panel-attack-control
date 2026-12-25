-- Builds the messages a server sends with the server's own ServerProtocol, for the translation capture to hand to the net client
-- in place of a crowded server: other players, their rooms and challenges, everyone's pings, a room to watch. Each goes through
-- JSON and the client's ServerMessages.sanitizeMessage as a message read off the connection does.
local json = require("common.lib.dkjson")
local ServerProtocol = require("common.network.ServerProtocol")
local ServerMessages = require("client.src.network.ServerMessages")
local GameModes = require("common.data.GameModes")
local LevelPresets = require("common.data.LevelPresets")
local ConnectionWarning = require("client.src.ui.ConnectionWarning")
-- only checkouts whose server sends its players as online players with a rating per mode have these
local hasOnlinePlayers, OnlinePlayer = pcall(require, "common.data.OnlinePlayer")
local _, ModeRating = pcall(require, "common.data.ModeRating")
local hasOnlineLeaderboard, OnlineLeaderboard = pcall(require, "client.src.network.OnlineLeaderboard")

local serverMessages = {}

-- the public ids of the made up players, past any a local server hands out in a capture
local FIRST_PLAYER_ID = 9001

-- Returns the message the client reads for what ServerProtocol built
---@param built {messageType: table, messageText: table}
---@return table
local function toReadMessage(built)
  return ServerMessages.sanitizeMessage(json.decode(json.encode(built.messageText)))
end

-- Queues the message as if it arrived from the server, for the net client's next update to hand to its listeners
---@param built {messageType: table, messageText: table}
function serverMessages.receive(built)
  GAME.netClient.tcpClient.receivedMessageQueue:push(toReadMessage(built))
end

-- Hands the message to the listener the net client has for it in the state, as its update would once it arrived
---@param state integer one of NetClient.STATES
---@param key string the message's key, such as gameAbort
---@param built {messageType: table, messageText: table}
function serverMessages.handleIn(state, key, built)
  GAME.netClient.listenersByState[state][key]:handle(toReadMessage(built))
end

---@class StagedPlayer
---@field publicPlayerID integer
---@field name string
---@field player_number integer?

-- the made up players: two in the lobby, one with a rating, then the players of three rooms and one watching
---@type StagedPlayer[]
serverMessages.PLAYERS = {}
for index, name in ipairs({"Rattles", "Esme", "Lip", "Windy", "Sherbet", "Thiana", "Jaguar", "Poochy", "Flare"}) do
  serverMessages.PLAYERS[index] = {publicPlayerID = FIRST_PLAYER_ID + index - 1, name = name}
end
local PLAYERS = serverMessages.PLAYERS
-- the versus rating of the first made up player, the one in the lobby with a rating
local RATED_PLAYER_RATING = 1612

-- the made up rooms, by the indices of their players in PLAYERS, in each state the lobby names
local ROOMS = {
  {state = "character select", players = {3, 4}, spectators = {}},
  {state = "playing", players = {5, 6}, spectators = {9}, startedSecondsAgo = 75},
  {state = "paused", players = {7, 8}, spectators = {}},
}

-- Returns the player as the server sends them to a client that reads online players, their last ranked game today
---@param publicId integer
---@param name string
---@param versusRating integer? nil for a player who isn't ranked
---@return table an OnlinePlayer
local function createOnlinePlayer(publicId, name, versusRating)
  local ratings = {}
  if versusRating then
    local today = tostring(os.date("!%Y-%m-%d"))
    ratings[GameModes.IDs.TWO_PLAYER_VS] = ModeRating({rating = versusRating, lastRankedGameDate = today})
  end
  return OnlinePlayer(publicId, name, ratings)
end

-- Returns the lobby the server would list with the made up players and rooms beside the local player
---@param ownId integer the local player's public id
---@param ownName string
---@return {messageType: table, messageText: table}
function serverMessages.buildCrowdedLobby(ownId, ownName)
  local players = {[ownId] = {publicId = ownId, name = ownName, state = "lobby", ratings = {}}}
  for index, player in ipairs(PLAYERS) do
    players[player.publicPlayerID] = {publicId = player.publicPlayerID, name = player.name, state = "lobby",
                                      ratings = index == 1 and {[GameModes.IDs.TWO_PLAYER_VS] = RATED_PLAYER_RATING} or {}}
  end
  if hasOnlinePlayers then
    for publicId, player in pairs(players) do
      player.player = createOnlinePlayer(publicId, player.name, player.ratings[GameModes.IDs.TWO_PLAYER_VS]):toMessage()
    end
  end
  local rooms = {}
  for roomNumber, room in ipairs(ROOMS) do
    local lobbyRoom = {roomNumber = roomNumber, state = room.state, gameModeId = GameModes.IDs.TWO_PLAYER_VS, players = {},
                       spectators = {}, wins = {0, 0}}
    if room.startedSecondsAgo then
      local gameStartTime = os.date("*t", to_UTC(os.time() - room.startedSecondsAgo))
      assert(type(gameStartTime) == "table", "os.date gives a table for *t")
      lobbyRoom.gameStartTime = gameStartTime
    end
    for list, playerIndices in pairs({players = room.players, spectators = room.spectators}) do
      for i, playerIndex in ipairs(playerIndices) do
        local player = PLAYERS[playerIndex]
        lobbyRoom[list][i] = player.publicPlayerID
        players[player.publicPlayerID].roomNumber = roomNumber
        players[player.publicPlayerID].state = list == "players" and room.state or "spectating"
      end
    end
    rooms[roomNumber] = lobbyRoom
  end
  return ServerProtocol.lobbyStateV2(players, rooms)
end

-- the made up players whose connections make rollback likely: the first in the lobby and the first of the room watched
local SLOW_PLAYERS = {[1] = true, [3] = true}

-- Returns a ping update in which the local player's connection is good and the slow made up players' make rollback likely
---@param ownId integer
---@return {messageType: table, messageText: table}
local function buildPings(ownId)
  -- a slow connection's average alone is the round trip past which rollback is likely, its jitter adding half that again
  local slowAverage = math.floor(ConnectionWarning.rollbackMilliseconds())
  local slow = {current = slowAverage, average = slowAverage, jitter = math.ceil(slowAverage / 8)}
  local numbers = {[ownId] = {current = 38, average = 40, jitter = 3}}
  for index, player in ipairs(PLAYERS) do
    numbers[player.publicPlayerID] = SLOW_PLAYERS[index] and slow or {current = 60, average = 58, jitter = 4}
  end
  local players = {}
  for publicId, summary in pairs(numbers) do
    players[#players + 1] = {publicPlayerID = publicId, pingStats = {summary = function()
      return summary
    end}}
  end
  table.sort(players, function(a, b)
    return a.publicPlayerID < b.publicPlayerID
  end)
  return ServerProtocol.pingUpdate(players)
end

-- Has the net client take the made up players' pings, and ignore the pings the server sends every few seconds of the players it
-- really has until the returned function is called
---@param ownId integer
---@return fun() restore
function serverMessages.keepMadeUpPings(ownId)
  local netClient = GAME.netClient
  local listener = netClient.lobbyListeners.pingUpdate
  local process = listener.subscriptionList[netClient]
  process(netClient, toReadMessage(buildPings(ownId)))
  listener.subscriptionList[netClient] = function()
  end
  return function()
    listener.subscriptionList[netClient] = process
  end
end

-- Returns the first made up player challenging the local player to versus
---@param ownId integer
---@param ownName string
---@return {messageType: table, messageText: table}
function serverMessages.buildIncomingChallenge(ownId, ownName)
  -- the message reads no more of a ServerPlayer than the publicPlayerID and name a made up player has
  ---@diagnostic disable-next-line: param-type-mismatch, missing-fields
  return ServerProtocol.sendChallengeUpdate(PLAYERS[1], {publicPlayerID = ownId, name = ownName}, GameModes.IDs.TWO_PLAYER_VS,
                                            true)
end

-- Returns the leaderboard with the local player's line among the made up players', as the net client hands it to the lobby
---@param ownId integer
---@param ownName string
---@return table an OnlineLeaderboard, or on a checkout without it the lines of the report
function serverMessages.buildLeaderboard(ownId, ownName)
  local ranked = {
    {publicId = PLAYERS[1].publicPlayerID, name = PLAYERS[1].name, rating = RATED_PLAYER_RATING},
    {publicId = ownId, name = ownName, rating = 1500},
    {publicId = PLAYERS[2].publicPlayerID, name = PLAYERS[2].name, rating = 1488},
  }
  local report = {}
  for rank, player in ipairs(ranked) do
    if hasOnlineLeaderboard then
      report[rank] = createOnlinePlayer(player.publicId, player.name, player.rating)
    else
      report[rank] = {user_name = player.name, rating = player.rating, is_you = player.publicId == ownId or nil}
    end
  end
  if hasOnlineLeaderboard then
    return OnlineLeaderboard(report, GAME.netClient.leagueLadder, ownId)
  end
  return report
end

-- the level the made up players of a room play at
local ROOM_LEVEL = 5

-- Returns the settings a server sends for a player of a room, playing the local player's character, stage and panels
---@return table
local function getLocalPlayerSettings()
  local settings = GAME.localPlayer.settings
  return ServerProtocol.toSettings(false, ROOM_LEVEL, "controller", settings.stageId, settings.stageId, settings.characterId,
                                   settings.characterId, settings.panelId, true, false, true, LevelPresets.getModern(ROOM_LEVEL))
end

-- Returns the grant to watch the first room, in character select, of the two made up players in it
---@return {messageType: table, messageText: table}
function serverMessages.buildWatchGrant()
  local players = {}
  for number, playerIndex in ipairs(ROOMS[1].players) do
    local player = PLAYERS[playerIndex]
    players[number] = {publicPlayerID = player.publicPlayerID, name = player.name, player_number = number,
                       getSettings = getLocalPlayerSettings}
  end
  local room = {roomNumber = 1, gameMode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS), ranked = false, players = players,
                ratings = {}, win_counts = {0, 0}}
  return ServerProtocol.spectateRequestGranted(room, nil)
end

-- Returns the first room becoming ranked
---@return {messageType: table, messageText: table}
function serverMessages.buildFirstRoomRanked()
  return ServerProtocol.updateRankedStatus(1, true, {})
end

-- Returns the abort of the game the first made up player left for an unstable connection, as the server judges it
---@return {messageType: table, messageText: table}
function serverMessages.buildUnstableAbort()
  -- the message reads no more of a ServerPlayer than the name a made up player has
  ---@diagnostic disable-next-line: param-type-mismatch
  return ServerProtocol.sendGameAbort(PLAYERS[1], "latency_error")
end

return serverMessages
