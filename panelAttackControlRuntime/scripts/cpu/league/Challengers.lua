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
function Challengers.listWaiting(lobbyData, localId, gameModeId)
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

---The public ids of the rivals a host plays ranked while nobody else is waiting, from a list separated by commas.
---@param text string?
---@return table<string, true>
function Challengers.parseRivalIds(text)
  local rivals = {}
  for publicId in string.gmatch(text or "", "[^,%s]+") do
    rivals[publicId] = true
  end

  return rivals
end

---The line a ranked game leaves in the host's ranked log.
---@param endedAt string
---@param publicId any the rival's
---@return string
function Challengers.formatRankedLine(endedAt, publicId)
  return endedAt .. "\t" .. tostring(publicId)
end

-- hours in one window of ranked games, the stretch the host's cap on games against each rival counts over
local RANKED_WINDOW_HOURS = 6

---The window of ranked games a time falls in, named by its UTC day and the hour it starts at, such as 2026-11-30T06.
---@param time string an ISO 8601 UTC time, such as 2026-11-30T07:15:00Z
---@return string? window
function Challengers.getRankedWindow(time)
  local day, hour = string.match(time, "^(%d+%-%d+%-%d+)T(%d%d)")
  if not day then
    return nil
  end
  local startHour = math.floor(tonumber(hour) / RANKED_WINDOW_HOURS) * RANKED_WINDOW_HOURS
  return string.format("%sT%02d", day, startHour)
end

---The ranked games played against each rival in one window, read from the ranked log's lines.
---@param lines string[]
---@param window string as getRankedWindow names it
---@return table<string, integer> games by public id
function Challengers.countRankedGames(lines, window)
  local games = {}
  for _, line in ipairs(lines) do
    local endedAt, publicId = string.match(line, "^([^\t]+)\t(.+)$")
    if endedAt and Challengers.getRankedWindow(endedAt) == window then
      games[publicId] = (games[publicId] or 0) + 1
    end
  end

  return games
end

---The rivals that may be played ranked now: those with ranked games left this window and not set aside until later.
---@param rivals table<string, true>
---@param gamesThisWindow table<string, integer>
---@param gamesPerWindow integer
---@param setAsideUntil table<string, number> when each rival set aside may be played again, in os.time seconds
---@param now number
---@return table<string, true>
function Challengers.filterPlayableRivals(rivals, gamesThisWindow, gamesPerWindow, setAsideUntil, now)
  local playable = {}
  for publicId in pairs(rivals) do
    if (gamesThisWindow[publicId] or 0) < gamesPerWindow and (setAsideUntil[publicId] or now) <= now then
      playable[publicId] = true
    end
  end

  return playable
end

-- the widest rating gap the server ranks, its RATING_SPREAD_MODIFIER times ALLOWABLE_RATING_SPREAD_MULTIPLIER
local RANKED_RATING_SPREAD = 400 * 0.9

---@param lobbyPlayer table?
---@return number? rating the player's versus rating, which the lobby carries only for a placed player
local function getVersusRating(lobbyPlayer)
  return lobbyPlayer and lobbyPlayer.ratings and lobbyPlayer.ratings.TWO_PLAYER_VS
end

---The rivals the server would rank against the host by the ratings in the lobby: all but those rated further
---from the host than the server allows. A rival is kept when either side has no rating there, and a rival played
---unranked is always kept.
---@param rivals table<string, true>
---@param lobbyPlayers table the lobby's players by public id
---@param localId any the host's public id
---@param unrankedRivals table<string, true>? rivals played whether or not the server ranks the game
---@return table<string, true>
function Challengers.filterRivalsInRatingRange(rivals, lobbyPlayers, localId, unrankedRivals)
  unrankedRivals = unrankedRivals or {}
  local ratingsById = {}
  for publicId, player in pairs(lobbyPlayers) do
    ratingsById[tostring(publicId)] = getVersusRating(player)
  end
  local hostRating = ratingsById[tostring(localId)]
  local inRange = {}
  for publicId in pairs(rivals) do
    local rivalRating = ratingsById[publicId]
    if unrankedRivals[publicId] or not hostRating or not rivalRating
       or math.abs(hostRating - rivalRating) <= RANKED_RATING_SPREAD then
      inRange[publicId] = true
    end
  end

  return inRange
end

---Who the host plays next from those waiting, and whether ranked: anyone who is not a rival goes ahead,
---unranked, then a playable rival, ranked. A rival that is not playable is left waiting.
---@param waiting WaitingChallenger[]
---@param lastName string?
---@param rivals table<string, true>
---@param playable table<string, true>
---@return WaitingChallenger? challenger
---@return boolean ranked
function Challengers.pickNext(waiting, lastName, rivals, playable)
  local others = {}
  for _, challenger in ipairs(waiting) do
    if not rivals[tostring(challenger.publicId)] then
      others[#others + 1] = challenger
    end
  end
  if #others > 0 then
    return Challengers.pick(others, lastName), false
  end
  for _, challenger in ipairs(waiting) do
    if playable[tostring(challenger.publicId)] then
      return challenger, true
    end
  end

  return nil, false
end

---The playable rival the host challenges when nobody is waiting: one in the lobby and out of a room, the one rated
---closest to the host first, as an even game is worth the most rating, then the one played least this window, then in public
---id order. A rival with no rating, or any rival while the host has none, goes after every rated one. Never the host.
---@param lobbyPlayers table the lobby's players by public id
---@param localId any the host's public id
---@param playable table<string, true>
---@param gamesThisWindow table<string, integer>
---@return any? publicId as the lobby keys it
function Challengers.pickRivalToChallenge(lobbyPlayers, localId, playable, gamesThisWindow)
  local hostRating
  for publicId, player in pairs(lobbyPlayers) do
    if tostring(publicId) == tostring(localId) then
      hostRating = getVersusRating(player)
    end
  end
  local candidates, ratingGap = {}, {}
  for publicId, player in pairs(lobbyPlayers) do
    local id = tostring(publicId)
    if playable[id] and id ~= tostring(localId) and not player.roomNumber then
      candidates[#candidates + 1] = publicId
      local rivalRating = getVersusRating(player)
      ratingGap[publicId] = (hostRating and rivalRating) and math.abs(hostRating - rivalRating) or math.huge
    end
  end
  table.sort(candidates, function(left, right)
    if ratingGap[left] ~= ratingGap[right] then
      return ratingGap[left] < ratingGap[right]
    end
    local leftGames, rightGames = gamesThisWindow[tostring(left)] or 0, gamesThisWindow[tostring(right)] or 0
    if leftGames ~= rightGames then
      return leftGames < rightGames
    end
    return tostring(left) < tostring(right)
  end)

  return candidates[1]
end

---What the host does in the lobby between sets: take challengers, leave because it was asked to, or
---give up because the server does not have it in the lobby. That is a host the server dropped, which
---the game reconnects only when the drop finds the lobby on top, or one still in a room the server
---never saw it leave. Either way nobody can ever be waiting for it.
---@param inLobby boolean whether the server has the client in the lobby
---@param stopRequested boolean
---@param canReconnect boolean whether the client is offline with logins left to try
---@return "accept"|"stop"|"reconnect"|"outOfLobby"
function Challengers.decideLobbyStep(inLobby, stopRequested, canReconnect)
  if stopRequested then
    return "stop"
  end
  if not inLobby then
    return canReconnect and "reconnect" or "outOfLobby"
  end

  return "accept"
end

---Whether a first-to set is decided.
---@param firstTo integer
---@param championWins integer
---@param challengerWins integer
---@return boolean
function Challengers.isSetOver(firstTo, championWins, challengerWins)
  return championWins >= firstTo or challengerWins >= firstTo
end

-- wins that decide a set against a rival, after which the host goes back to the lobby, where anyone else waiting
-- goes first
local RIVAL_FIRST_TO = 5

---Whether a room against a rival is over: its first-to set is decided, or no ranked games against the rival are
---left this window.
---@param championWins integer
---@param rivalWins integer
---@param rankedGamesLeft integer
---@return boolean
function Challengers.isRivalRoomOver(championWins, rivalWins, rankedGamesLeft)
  return Challengers.isSetOver(RIVAL_FIRST_TO, championWins, rivalWins) or rankedGamesLeft <= 0
end

-- the style a level preset belongs to; classic presets have a difficulty and no level
local CLASSIC_STYLE = 1

---A player's level as the tally records it: the modern level, or the classic difficulty.
---@param settings table? a player's settings
---@return string
function Challengers.getLevel(settings)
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
function Challengers.addLevel(levels, level)
  for _, seen in ipairs(levels) do
    if seen == level then
      return
    end
  end
  levels[#levels + 1] = level
end

---The levels a side played a set at, as the tally records them.
---@param levels string[]
---@return string
function Challengers.formatLevels(levels)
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
function Challengers.formatTallyLine(endedAt, champion, challenger, championWins, challengerWins, finished, championLevel,
                               challengerLevel)
  local name = string.gsub(challenger, "[\t\r\n]", " ")
  return table.concat({endedAt, champion, name, tostring(championWins), tostring(challengerWins),
                       finished and "finished" or "left", championLevel, challengerLevel}, "\t")
end

return Challengers
