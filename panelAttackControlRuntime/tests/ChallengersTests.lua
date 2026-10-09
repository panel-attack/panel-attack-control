local Challengers = require("tools.panelAttackControlRuntime.scripts.league.Challengers")

local VS = 2
local TIME_ATTACK = 3

-- Who is waiting is read off the lobby: an active versus challenge from a player who is still in the
-- lobby and not in a room. A withdrawn challenge, a time attack one and the host itself are not.
local lobby = {
  players = {
    host = {name = "JamBoxModem_15"},
    a = {name = "Alice"},
    b = {name = "Bob"},
    c = {name = "Carol", roomNumber = 4},
    d = {name = "Dave"},
    e = {name = "Erin"},
  },
  incomingChallenges = {
    a = {[VS] = true},
    b = {[VS] = true},
    c = {[VS] = true},
    d = {[VS] = false},
    e = {[TIME_ATTACK] = true},
    gone = {[VS] = true},
  },
}
local waiting = Challengers.waiting(lobby, "host", VS)
assert(#waiting == 2, "only Alice and Bob are waiting to play versus: " .. #waiting)
assert(waiting[1].name == "Alice" and waiting[1].publicId == "a", "the waiting list is in name order")
assert(waiting[2].name == "Bob", "and names everyone waiting")
assert(#Challengers.waiting({players = {}, incomingChallenges = {}}, "host", VS) == 0, "an empty lobby has nobody")

-- The champion takes whoever is waiting, but not the same person twice in a row while somebody else
-- is waiting too.
assert(Challengers.pick(waiting, nil).name == "Alice", "the first set goes to the first waiting")
assert(Challengers.pick(waiting, "Alice").name == "Bob", "someone else goes ahead of the last challenger")
assert(Challengers.pick({waiting[1]}, "Alice").name == "Alice", "the last challenger plays again when alone")
assert(Challengers.pick({}, "Alice") == nil, "nobody waiting is nobody to play")

-- A set is first to ten.
assert(not Challengers.setOver(10, 9, 9), "nine all is still going")
assert(Challengers.setOver(10, 10, 4), "the champion reaching ten ends it")
assert(Challengers.setOver(10, 7, 10), "so does the challenger")

-- A player's level as the tally records it: the modern level, or the classic difficulty, which has
-- no level.
assert(Challengers.levelOf({style = 2, level = 10}) == "10", "a modern level is its number")
assert(Challengers.levelOf({style = 1, level = 10, difficulty = 3}) == "classic3", "classic is its difficulty")
assert(Challengers.levelOf(nil) == "?", "a player who cannot be read is unknown")

-- Every level a side played at over a set, in the order first seen, so a challenger who changes level
-- partway shows both.
local levels = {}
Challengers.noteLevel(levels, "8")
Challengers.noteLevel(levels, "8")
Challengers.noteLevel(levels, "9")
assert(Challengers.levelsText(levels) == "8/9", "each level once, in order: " .. Challengers.levelsText(levels))
assert(Challengers.levelsText({}) == "?", "no game played has no level")

-- The tally line the league reads back: tab separated, finished or left, then both players' levels.
assert(Challengers.tallyLine("2026-09-24T21:00:00Z", "Modem-15", "Alice", 10, 4, true, "10", "8")
       == "2026-09-24T21:00:00Z\tModem-15\tAlice\t10\t4\tfinished\t10\t8", "a played out set")
assert(Challengers.tallyLine("t", "Modem-15", "Bob", 3, 1, false, "10", "8/9") == "t\tModem-15\tBob\t3\t1\tleft\t10\t8/9",
       "a set the challenger walked away from")
-- a tab or newline in a lobby name would split the line the league reads
assert(Challengers.tallyLine("t", "Modem-15", "Bad\tName\n", 0, 0, false, "10", "?")
       == "t\tModem-15\tBad Name \t0\t0\tleft\t10\t?", "a name cannot break the line")

-- What the host does in the lobby between sets. A host back on the lobby scene may not be in the lobby
-- on the server: dropped by it, and offline, or still in a room the server never saw it leave, which
-- is what backing out of a scene rather than leaving the room does. A dropped host logs in again: the
-- lobby scene does that by itself only for a drop it was showing when it came, and a drop mid-set
-- comes in a room. One still in a room, or offline again after its logins, can never be waited for,
-- so it gives up rather than polling for good; the league starts a fresh host. A stop request is
-- honoured before either.
assert(Challengers.lobbyStep(true, false, false) == "accept", "a host in the lobby with no stop request takes challengers")
assert(Challengers.lobbyStep(true, true, false) == "stop", "a stop request ends the hosting")
assert(Challengers.lobbyStep(false, false, true) == "reconnect", "a host the server dropped logs in again")
assert(Challengers.lobbyStep(false, false, false) == "outOfLobby", "a host that cannot log in again gives up")
assert(Challengers.lobbyStep(false, true, true) == "stop", "a stop request wins over logging in again")
assert(Challengers.lobbyStep(false, true, false) == "stop", "a stop request wins over being out of the lobby")
