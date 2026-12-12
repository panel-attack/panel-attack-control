local Challengers = require("tools.panelAttackControlRuntime.scripts.cpu.league.Challengers")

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
local waiting = Challengers.listWaiting(lobby, "host", VS)
assert(#waiting == 2, "only Alice and Bob are waiting to play versus: " .. #waiting)
assert(waiting[1].name == "Alice" and waiting[1].publicId == "a", "the waiting list is in name order")
assert(waiting[2].name == "Bob", "and names everyone waiting")
assert(#Challengers.listWaiting({players = {}, incomingChallenges = {}}, "host", VS) == 0, "an empty lobby has nobody")

-- The champion takes whoever is waiting, but not the same person twice in a row while somebody else
-- is waiting too.
assert(Challengers.pick(waiting, nil).name == "Alice", "the first set goes to the first waiting")
assert(Challengers.pick(waiting, "Alice").name == "Bob", "someone else goes ahead of the last challenger")
assert(Challengers.pick({waiting[1]}, "Alice").name == "Alice", "the last challenger plays again when alone")
assert(Challengers.pick({}, "Alice") == nil, "nobody waiting is nobody to play")

-- A set is first to ten.
assert(not Challengers.isSetOver(10, 9, 9), "nine all is still going")
assert(Challengers.isSetOver(10, 10, 4), "the champion reaching ten ends it")
assert(Challengers.isSetOver(10, 7, 10), "so does the challenger")

-- A player's level as the tally records it: the modern level, or the classic difficulty, which has
-- no level.
assert(Challengers.getLevel({style = 2, level = 10}) == "10", "a modern level is its number")
assert(Challengers.getLevel({style = 1, level = 10, difficulty = 3}) == "classic3", "classic is its difficulty")
assert(Challengers.getLevel(nil) == "?", "a player who cannot be read is unknown")

-- Every level a side played at over a set, in the order first seen, so a challenger who changes level
-- partway shows both.
local levels = {}
Challengers.addLevel(levels, "8")
Challengers.addLevel(levels, "8")
Challengers.addLevel(levels, "9")
assert(Challengers.formatLevels(levels) == "8/9", "each level once, in order: " .. Challengers.formatLevels(levels))
assert(Challengers.formatLevels({}) == "?", "no game played has no level")

-- The tally line the league reads back: tab separated, finished or left, then both players' levels.
assert(Challengers.formatTallyLine("2026-09-24T21:00:00Z", "Modem-15", "Alice", 10, 4, true, "10", "8")
       == "2026-09-24T21:00:00Z\tModem-15\tAlice\t10\t4\tfinished\t10\t8", "a played out set")
assert(Challengers.formatTallyLine("t", "Modem-15", "Bob", 3, 1, false, "10", "8/9") == "t\tModem-15\tBob\t3\t1\tleft\t10\t8/9",
       "a set the challenger walked away from")
-- a tab or newline in a lobby name would split the line the league reads
assert(Challengers.formatTallyLine("t", "Modem-15", "Bad\tName\n", 0, 0, false, "10", "?")
       == "t\tModem-15\tBad Name \t0\t0\tleft\t10\t?", "a name cannot break the line")

-- What the host does in the lobby between sets. A host back on the lobby scene may not be in the lobby
-- on the server: dropped by it, and offline, or still in a room the server never saw it leave, which
-- is what backing out of a scene rather than leaving the room does. A dropped host logs in again: the
-- lobby scene does that by itself only for a drop it was showing when it came, and a drop mid-set
-- comes in a room. One still in a room, or offline again after its logins, can never be waited for,
-- so it gives up rather than polling for good; the league starts a fresh host. A stop request is
-- honored before either.
assert(Challengers.decideLobbyStep(true, false, false) == "accept", "a host in the lobby with no stop request takes challengers")
assert(Challengers.decideLobbyStep(true, true, false) == "stop", "a stop request ends the hosting")
assert(Challengers.decideLobbyStep(false, false, true) == "reconnect", "a host the server dropped logs in again")
assert(Challengers.decideLobbyStep(false, false, false) == "outOfLobby", "a host that cannot log in again gives up")
assert(Challengers.decideLobbyStep(false, true, true) == "stop", "a stop request wins over logging in again")
assert(Challengers.decideLobbyStep(false, true, false) == "stop", "a stop request wins over being out of the lobby")

-- The hosts play each other and a few other CPUs ranked while nobody else wants them. Rivals are named
-- by public id, which the lobby keys its players by and which a player cannot change the way a name can.
local rivals = Challengers.parseRivalIds("11961, 11962,12090")
assert(rivals["11961"] and rivals["11962"] and rivals["12090"], "every id listed is a rival")
assert(not rivals["11984"], "an id not listed is not")
assert(next(Challengers.parseRivalIds(nil)) == nil and next(Challengers.parseRivalIds("")) == nil, "no list is no rivals")

-- The ranked log keeps a line per ranked game, and only the games of the window asked about count: a UTC day in four
-- windows of six hours.
assert(Challengers.formatRankedLine("2026-11-30T23:59:00Z", 11962) == "2026-11-30T23:59:00Z\t11962", "a ranked game's line")
local rankedLines = {
  "2026-11-29T23:59:00Z\t11962",
  "2026-11-30T00:01:00Z\t11962",
  "2026-11-30T05:00:00Z\t11962",
  "2026-11-30T06:00:00Z\t12090",
  "",
}
assert(Challengers.getRankedWindow("2026-11-30T05:59:59Z") == "2026-11-30T00", "the first window runs to six")
assert(Challengers.getRankedWindow("2026-11-30T06:00:00Z") == "2026-11-30T06", "the second starts at six")
assert(Challengers.getRankedWindow("2026-11-30T23:59:00Z") == "2026-11-30T18", "the last starts at eighteen")
local window = Challengers.countRankedGames(rankedLines, "2026-11-30T00")
assert(window["11962"] == 2, "games of other windows do not count: " .. tostring(window["11962"]))
assert(window["12090"] == nil, "a game at six is in the next window")
assert(Challengers.countRankedGames(rankedLines, "2026-11-30T06")["12090"] == 1, "each rival is counted on its own")

-- A rival is played ranked while it has games left this window and has not been set aside for a while.
local playable = Challengers.filterPlayableRivals(rivals, {["11962"] = 20, ["12090"] = 19}, 20, {["11961"] = 1000}, 900)
assert(not playable["11962"], "a rival with all its ranked games played this window waits for the next")
assert(playable["12090"], "a rival with one game left is still played")
assert(not playable["11961"], "a rival set aside until later is not played before then")
playable = Challengers.filterPlayableRivals(rivals, {}, 20, {["11961"] = 1000}, 1000)
assert(playable["11961"], "a rival set aside is played again once its time is up")

-- Somebody else waiting always goes ahead of a rival; a rival waiting is taken ranked only while it is playable.
local mixed = {
  {publicId = "12090", name = "Panel_silver_CPU"},
  {publicId = "a", name = "Zed"},
}
local challenger, ranked = Challengers.pickNext(mixed, nil, rivals, {["12090"] = true})
assert(challenger.name == "Zed" and not ranked, "a person waiting goes ahead of a rival, unranked")
challenger, ranked = Challengers.pickNext({mixed[1]}, nil, rivals, {["12090"] = true})
assert(challenger.name == "Panel_silver_CPU" and ranked, "a playable rival waiting alone is played ranked")
challenger = Challengers.pickNext({mixed[1]}, nil, rivals, {})
assert(challenger == nil, "a rival that is not playable is left waiting")
assert(Challengers.pickNext({}, nil, rivals, {["12090"] = true}) == nil, "nobody waiting is nobody to play")

-- With nobody waiting, the host challenges a playable rival in the lobby and out of a room, never itself. Among rivals
-- rated alike, or unrated as these are, the one it has played least this window goes first.
local lobbyPlayers = {
  ["11961"] = {name = "EASY_CPU"},
  ["11962"] = {name = "HARD_CPU"},
  ["12090"] = {name = "Panel_silver_CPU"},
  ["11984"] = {name = "MEDIUM_CPU", roomNumber = 7},
  b = {name = "Bob"},
}
local everyone = {["11961"] = true, ["11962"] = true, ["12090"] = true, ["11984"] = true}
assert(Challengers.pickRivalToChallenge(lobbyPlayers, "11961", everyone, {["11962"] = 3, ["12090"] = 1}) == "12090",
       "the rival played least this window is challenged first")
assert(Challengers.pickRivalToChallenge(lobbyPlayers, "11961", everyone, {}) == "11962",
       "rivals played alike go in public id order")
assert(Challengers.pickRivalToChallenge(lobbyPlayers, "11962", {["11984"] = true, ["11962"] = true}, {}) == nil,
       "a rival in a room cannot be challenged, and the host never challenges itself")
assert(Challengers.pickRivalToChallenge({}, "11961", everyone, {}) == nil, "a rival not in the lobby cannot be")

-- A rival whose lobby rating is further from the host's than the server ranks is not played, as the server
-- would refuse the ranked game. A rating either side lacks, as an unplaced player does, leaves the rival playable.
local rated = {
  ["11961"] = {ratings = {TWO_PLAYER_VS = 1500}},
  ["11962"] = {ratings = {TWO_PLAYER_VS = 1860}},
  ["11984"] = {ratings = {TWO_PLAYER_VS = 1861}},
  ["12090"] = {ratings = {}},
}
local rankable = Challengers.filterRivalsInRatingRange(everyone, rated, "11961")
assert(rankable["11962"], "a rival exactly at the server's rating spread is ranked")
assert(not rankable["11984"], "a rival past the server's rating spread is not played")
assert(rankable["12090"], "a rival with no rating is still tried")
rankable = Challengers.filterRivalsInRatingRange(everyone, {["11984"] = {ratings = {TWO_PLAYER_VS = 2400}}}, "11961")
assert(rankable["11984"], "a host with no rating of its own tries every rival")
-- A rival played unranked is played whatever the gap, as the server's ranking does not matter to it.
rankable = Challengers.filterRivalsInRatingRange(everyone, rated, "11961", {["11984"] = true})
assert(rankable["11984"], "a rival played unranked is played past the server's rating spread")
assert(rankable["11962"], "the other rivals are judged as before")

-- The rival rated closest to the host goes first, as the even game is worth the most rating; one with no rating goes
-- after every rated one.
local ladder = {
  ["11961"] = {name = "CPU_JB_Silver", ratings = {TWO_PLAYER_VS = 1000}},
  ["12087"] = {name = "Panel_noob_CPU", ratings = {TWO_PLAYER_VS = 720}},
  ["12088"] = {name = "Panel_copper_CPU", ratings = {TWO_PLAYER_VS = 900}},
  ["12090"] = {name = "Panel_silver_CPU", ratings = {TWO_PLAYER_VS = 1250}},
  ["12091"] = {name = "Unplaced_CPU", ratings = {}},
}
local ladderRivals = {["12087"] = true, ["12088"] = true, ["12090"] = true, ["12091"] = true}
assert(Challengers.pickRivalToChallenge(ladder, "11961", ladderRivals, {["12088"] = 30}) == "12088",
       "the closest rated rival is challenged however often it was played this window")
assert(Challengers.pickRivalToChallenge(ladder, "11961", {["12087"] = true, ["12091"] = true}, {["12087"] = 50}) == "12087",
       "a rated rival goes ahead of an unrated one")
ladder["12090"].ratings.TWO_PLAYER_VS = 1100
assert(Challengers.pickRivalToChallenge(ladder, "11961", ladderRivals, {["12088"] = 2, ["12090"] = 1}) == "12090",
       "rivals rated as close go to the one played least this window")

-- A room against a rival is a first-to-five set, cut short when the window's ranked games against it run out.
assert(not Challengers.isRivalRoomOver(4, 4, 10), "four all is still going")
assert(Challengers.isRivalRoomOver(5, 2, 10), "the host reaching five ends it")
assert(Challengers.isRivalRoomOver(3, 5, 10), "so does the rival")
assert(Challengers.isRivalRoomOver(1, 1, 0), "no ranked games left this window ends it")
