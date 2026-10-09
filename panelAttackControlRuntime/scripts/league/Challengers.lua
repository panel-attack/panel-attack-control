-- Who the league champion plays next when it hosts challengers in the lobby, when a set is over, and
-- the line each set leaves in the league's tally. Kept apart from the host script so it can be tested
-- without a server.
local Challengers = {}

---@class WaitingChallenger
---@field publicId any
---@field name string

---Everyone in the lobby with an active challenge of the given mode to this client, by name.
---@param lobbyData table the net client's lobbyDataV2
---@param localId any this client's public id
---@param gameModeId any
---@return WaitingChallenger[]
function Challengers.waiting(lobbyData, localId, gameModeId)
  local waiting = {}
  for publicId, modes in pairs(lobbyData.incomingChallenges or {}) do
    local player = lobbyData.players and lobbyData.players[publicId]
    if modes[gameModeId] and player and not player.roomNumber and publicId ~= localId then
      waiting[#waiting + 1] = {publicId = publicId, name = tostring(player.name)}
    end
  end
  table.sort(waiting, function(left, right)
    return left.name < right.name
  end)

  return waiting
end

---The next challenger: the first waiting who did not play the last set, or the last challenger when
---nobody else is waiting.
---@param waiting WaitingChallenger[]
---@param lastName string?
---@return WaitingChallenger?
function Challengers.pick(waiting, lastName)
  for _, challenger in ipairs(waiting) do
    if challenger.name ~= lastName then
      return challenger
    end
  end

  return waiting[1]
end

---What the host does in the lobby between sets: take challengers, leave because it was asked to, or
---give up because the server does not have it in the lobby. That is a host the server dropped, which
---the game reconnects only when the drop finds the lobby on top, or one still in a room the server
---never saw it leave. Either way nobody can ever be waiting for it.
---@param inLobby boolean whether the server has the client in the lobby
---@param stopRequested boolean
---@param canReconnect boolean whether the client is offline with logins left to try
---@return "accept"|"stop"|"reconnect"|"outOfLobby"
function Challengers.lobbyStep(inLobby, stopRequested, canReconnect)
  if stopRequested then
    return "stop"
  end
  if not inLobby then
    return canReconnect and "reconnect" or "outOfLobby"
  end

  return "accept"
end

---@param firstTo integer
---@param championWins integer
---@param challengerWins integer
---@return boolean
function Challengers.setOver(firstTo, championWins, challengerWins)
  return championWins >= firstTo or challengerWins >= firstTo
end

-- the style a level preset belongs to; classic presets have a difficulty and no level
local CLASSIC_STYLE = 1

---A player's level as the tally records it: the modern level, or the classic difficulty.
---@param settings table? a player's settings
---@return string
function Challengers.levelOf(settings)
  if not settings then
    return "?"
  end
  if settings.style == CLASSIC_STYLE then
    return "classic" .. tostring(settings.difficulty)
  end

  return tostring(settings.level)
end

---Adds a level to the ones a side has played a set at, once.
---@param levels string[]
---@param level string
function Challengers.noteLevel(levels, level)
  for _, seen in ipairs(levels) do
    if seen == level then
      return
    end
  end
  levels[#levels + 1] = level
end

---@param levels string[]
---@return string
function Challengers.levelsText(levels)
  return #levels > 0 and table.concat(levels, "/") or "?"
end

---One set as the league's tally reads it.
---@param endedAt string
---@param champion string the league entry
---@param challenger string the challenger's lobby name
---@param championWins integer
---@param challengerWins integer
---@param finished boolean false when the challenger left before the set was decided
---@param championLevel string
---@param challengerLevel string every level the challenger played the set at
---@return string
function Challengers.tallyLine(endedAt, champion, challenger, championWins, challengerWins, finished, championLevel,
                               challengerLevel)
  local name = string.gsub(challenger, "[\t\r\n]", " ")
  return table.concat({endedAt, champion, name, tostring(championWins), tostring(challengerWins),
                       finished and "finished" or "left", championLevel, challengerLevel}, "\t")
end

return Challengers
