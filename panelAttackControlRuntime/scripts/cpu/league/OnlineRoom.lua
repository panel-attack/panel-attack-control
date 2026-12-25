-- The parts of playing one online room that every league client shares: logging in, readying up,
-- playing a match to its end and reading who won it, and finding the way back to the lobby when the
-- room goes wrong. cpu/league/onlineSeries plays a series between two league entries with these, and
-- cpu/league/hostChallenges plays the champion against whoever challenges it.
local LobbyScene = require("client.src.scenes.LobbyScene")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local onlineLobby = require("tools.panelAttackControlRuntime.scripts.lib.onlineLobby")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local OnlineRoom = {}

-- the scene an online versus match runs in
OnlineRoom.MATCH_SCENE = "GameBaseScene"
local MATCH_SCENE = OnlineRoom.MATCH_SCENE
-- the scenes a room picks characters in
local CHARACTER_SELECT_SCENES = {CharacterSelect2pScene = true, CharacterSelectVsSelfScene = true, CharacterSelectChallengeScene = true}
-- everything a player's lobby submenu contains, used to tell an open submenu from the player list
local SUBMENU_ENTRIES = {vs = true, gm_time_attack = true, back = true}
-- how long a match may go without its clock moving before the bot decides the room is wedged and
-- leaves. Both sides abort a desynced match a few seconds apart, and they come back out of step,
-- which is how one ends up waiting in a match the other has left.
local STALL_FRAMES = 60 * 15
-- how long the server may take to answer a login
local LOGIN_FRAMES = 60 * 90
-- how long to leave a server that can't be reached before trying it again
local LOGIN_RETRY_SECONDS = 15

-- Runs the way back to the lobby. A failure is logged rather than ending the client, which goes on from the scene it is left in.
---@param bot ScriptBot
---@param leave fun()
local function tryLeavingForLobby(bot, leave)
  local ok, failure = pcall(leave)
  if not ok then
    bot:log("could not get back to the lobby: " .. tostring(failure))
  end
end

-- Abandons the room the same way losing the connection does, which is the only way out of an
-- online match: online games do not support pause and character select's leave button is not
-- reachable once the match has started. Used when the room has stopped making progress at all.
---@param bot ScriptBot
---@param reason string
function OnlineRoom.abandonRoom(bot, reason)
  bot:log("abandoning the room: " .. reason .. " | " .. bot:summarizeState())
  if GAME and GAME.battleRoom then
    tryLeavingForLobby(bot, function()
      GAME.battleRoom:shutdown()
      menus.popToScene(LobbyScene)
    end)
  end
end

---The other side of a league series.
---@param side string left or right
---@return string
function OnlineRoom.getOppositeSide(side)
  return side == "left" and "right" or "left"
end

-- Whether the scene is one where the room's players pick their characters
---@param sceneName string?
---@return boolean
function OnlineRoom.isCharacterSelect(sceneName)
  return CHARACTER_SELECT_SCENES[sceneName] == true
end

---@param bot ScriptBot
---@return boolean
function OnlineRoom.isInCharacterSelect(bot)
  return OnlineRoom.isCharacterSelect(bot:getSceneName())
end

-- The scene an online match runs in, by its exact name. Matching on "Game" instead also matches
-- EndlessGameScene and TimeAttackGameScene, so a bot that strayed into another mode happily reports playing
-- matches there while its opponent waits in a lobby it has left.
---@param bot ScriptBot
---@return boolean
function OnlineRoom.isInOnlineMatch(bot)
  return bot:getSceneName() == MATCH_SCENE
end

-- Backs out of wherever a stray press landed the bot and returns it to the lobby. Pressing select
-- to get unstuck is what walked it into another mode in the first place: every menu takes select
-- as "go deeper", so the way out is back, and popping the navigation stack when that is not
-- enough.
---@param bot ScriptBot
---@param isAskedToStop (fun(): boolean)? whether to give up on a server that can't be reached; without it the client keeps trying
---@return boolean? loggedOut true when the client was asked to stop while logged out
function OnlineRoom.returnToLobby(bot, isAskedToStop)
  bot:log("unexpected scene " .. tostring(bot:getSceneName()) .. ", returning to the lobby")
  for _ = 1, 4 do
    if bot:getSceneName() == "LobbyScene" then
      return
    end
    -- logged out: back here quits the game, so log in again instead
    if bot:getSceneName() == "MainMenuScene" then
      return not OnlineRoom.logBackIn(bot, isAskedToStop)
    end
    bot:press(bot:getBackKey(), 4)
    bot:waitSeconds(1)
  end

  if GAME and GAME.navigationStack then
    tryLeavingForLobby(bot, function()
      menus.popToScene(LobbyScene)
    end)
    bot:waitSeconds(1)
  end
end

-- Claims a device, puts the cursor on the ready button and readies up, checking the game's own
-- state at every step. Every one of these is a toggle or is eaten by whatever currently has focus,
-- so pressing blindly unreadies as often as it readies, and pressing while the cursor sits on the
-- leave button walks out of the room instead. A room that closes meanwhile stops the pressing: the
-- same presses in the lobby open its first entry, Endless, in a room the lobby never hears it leave.
---@param bot ScriptBot
---@param driver table
function OnlineRoom.pressReady(bot, driver)
  local function isRoomClosed(state)
    return not OnlineRoom.isCharacterSelect(state.scene)
  end

  -- the device overlay wants a button held down to assign that device to the player, and it eats
  -- every press until it has one
  bot:repeatUntil(function()
    driver.press("Start", 40)
  end, function(state)
    return isRoomClosed(state) or (not state.overlayActive and state.hasDevice)
  end, 8, 45)

  -- the cursor starts on the ready button but does not stay there: a match ends with it wherever
  -- the last press left it, and escape parks it on leave
  local onReady = bot:repeatUntil(function()
    driver.press("Up", 10)
  end, function(state)
    return isRoomClosed(state) or state.cursorElement == "readyButton"
  end, 8, 20)
  if not onReady then
    bot:log("could not get the cursor onto the ready button: " .. bot:summarizeState())
  end

  -- Swap1 is select on every checkout; only older ones take Start as one too
  bot:repeatUntil(function()
    driver.press("Swap1")
  end, function(state)
    return isRoomClosed(state) or state.wantsReady == true
  end, 5, 45)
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
function OnlineRoom.readLocalMatchResult(bot, side)
  local match = gameState.findCurrentMatch()
  if not match then
    local scene = gameState.findTopScene()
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
  return OnlineRoom.getOppositeSide(side)
end

---@param player table a room player
---@return integer
function OnlineRoom.getWins(player)
  return tonumber(player.wins) or 0
end

-- The server's own tally for the room, split into this client and the other one. The room score is
-- what the server actually recorded, and it survives the match scene being popped.
---@return table counts
function OnlineRoom.countRoomWins()
  local counts = {localPlayer = 0, opponent = 0}
  local room = GAME and GAME.battleRoom
  if not room or not room.players then
    return counts
  end
  for _, player in ipairs(room.players) do
    local wins = OnlineRoom.getWins(player)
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
function OnlineRoom.reconcileWithRoom(bot, outcome, before, side)
  if outcome ~= "draw" then
    return outcome
  end

  -- the room score arrives from the server a moment after the match ends
  for _ = 1, 180 do
    local after = OnlineRoom.countRoomWins()
    local localGain = after.localPlayer - before.localPlayer
    local opponentGain = after.opponent - before.opponent
    if localGain == 1 and opponentGain == 0 then
      bot:log("the match could not be read locally; the room scored it for this client")
      return side
    end
    if opponentGain == 1 and localGain == 0 then
      bot:log("the match could not be read locally; the room scored it for the opponent")
      return OnlineRoom.getOppositeSide(side)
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
function OnlineRoom.playUntilTheMatchEnds(bot, act, side)
  local actions = 0
  local lastClock = bot:getState().matchClock
  local lastProgressFrame = bot:getFrame()
  if lastClock == nil then
    -- refusing to guess: a clock that cannot be read is not a clock that has stopped, and treating
    -- it as one abandons every match that outlives the stall timeout
    bot:log("the match reports no clock, playing without a stall guard")
  end

  while bot:getSceneName() == MATCH_SCENE do
    if bot:hasMatchEnded() then
      -- read the winner here, while the match is still the scene on top. The pop can beat the
      -- script to it by a few frames, and the match object goes with the scene, leaving nothing to
      -- read but a game that looks like nobody won it.
      return actions, false, OnlineRoom.readLocalMatchResult(bot, side)
    end

    actions = actions + act()

    local clock = bot:getState().matchClock
    if clock == nil then
      lastProgressFrame = bot:getFrame()
    elseif clock ~= lastClock then
      lastClock = clock
      lastProgressFrame = bot:getFrame()
    elseif bot:getFrame() - lastProgressFrame > STALL_FRAMES then
      return actions, true, nil
    end
  end

  return actions, false, nil
end

-- The client stack of the local player in the match on screen, which is the seat the CPU plays.
---@return table? stack
function OnlineRoom.findLocalClientStack()
  local match = gameState.findCurrentMatch()
  local stacks = match and match.stacks or {}
  for i, player in ipairs(match and match.players or {}) do
    if player.isLocal and player.human and stacks[i] then
      return stacks[i]
    end
  end

  return nil
end

-- Tells the launcher how the login went, so it can start the other client only once the server has
-- accepted this one, and give up on the attempt when it has not. Written once the server has
-- answered; the answer is what the lobby shows the player, and a refusal is quoted verbatim.
---@param bot ScriptBot
---@param login table the loginFinished result once it has arrived
function OnlineRoom.reportLogin(bot, login)
  local path = bot:getArg("loginFile")
  -- shorter than the launcher's login timeout, so this report is what it reads rather than its own
  local answered = bot:waitForState(function()
    return login.result ~= nil
  end, LOGIN_FRAMES)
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
    assert(diskFiles.writeFile(path, report .. "\n"), "cannot write " .. path)
  end
  if report ~= "logged in" then
    bot:fail(report)
  end
end

-- Presses past the result screen until the game has left the match of its own accord.
---@param bot ScriptBot
---@param driver table
function OnlineRoom.leaveResultScreen(bot, driver)
  -- the game over screen holds for a second before it will take a key
  bot:waitSeconds(1.5)
  local exits = 0
  while OnlineRoom.isInOnlineMatch(bot) and exits < 40 do
    exits = exits + 1
    driver.press("Start")
    bot:wait(20)
  end
end

-- A player submenu left open hides the lobby list, and every entry the cursor can reach is one of the
-- submenu's own, so searching inside it just walks in circles. Walks to its back entry and takes it,
-- which returns the cursor to the list of players. On the lobby of tabs it takes the player's challenges away.
---@param bot ScriptBot
function OnlineRoom.closePlayerSubmenu(bot)
  if onlineLobby.hasTabs() then
    if onlineLobby.isPlayerOpen() then
      onlineLobby.closeChallenges()
      bot:wait(30)
    end
    return
  end
  local guard = 0
  while SUBMENU_ENTRIES[tostring(bot:getSelectedEntryLabel())] and guard < 12 do
    guard = guard + 1
    if bot:getSelectedEntryLabel() == "back" then
      bot:tapSelect(30)
      bot:wait(30)
    else
      bot:tap("down")
    end
  end
end

-- Opens the lobby of a server directly, which logs in to it
---@param address string
---@param port integer?
function OnlineRoom.openLobbyOn(address, port)
  GAME.navigationStack:push(LobbyScene({serverIp = address, serverPort = port}))
end

-- Whether a login failed because the server could not be reached, as while it restarts, rather than by its answer
---@param result table? the loginFinished result, nil when none came
---@return boolean
local function isServerUnreachable(result)
  return result ~= nil and not result.loggedIn
         and (result.message == loc("ss_could_not_connect") or result.message == loc("nt_conn_timeout"))
end

-- Logs a client that lost its connection back in to the server it was on, trying again for as long as the server can't be
-- reached. A server that answers and refuses the client fails the run, as the first login does.
---@param bot ScriptBot
---@param isAskedToStop (fun(): boolean)? checked before every login
---@return boolean loggedIn
function OnlineRoom.logBackIn(bot, isAskedToStop)
  local attempt = 0
  while not (isAskedToStop and isAskedToStop()) do
    attempt = attempt + 1
    -- a failed login shows its message over the main menu for a few seconds, which takes every press and scene meanwhile
    bot:waitForState(function()
      return not GAME.navigationStack.transition
    end)
    local login = {}
    GAME.netClient:connectSignal("loginFinished", login, function(_, result)
      login.result = result
    end)
    OnlineRoom.openLobbyOn(GAME.connected_server_ip, GAME.connected_server_port)
    bot:waitForState(function()
      return login.result ~= nil
    end, LOGIN_FRAMES)
    GAME.netClient:disconnectSignal("loginFinished", login)
    if not isServerUnreachable(login.result) then
      OnlineRoom.reportLogin(bot, login)
      bot:waitSeconds(5)
      return login.result ~= nil and login.result.loggedIn == true
    end
    bot:log("the server can't be reached, login " .. attempt .. "; trying again in " .. LOGIN_RETRY_SECONDS .. " seconds")
    bot:waitSeconds(LOGIN_RETRY_SECONDS)
  end

  return false
end

-- Opens the online lobby, logs in and reports how that went, then gives the first lobby state a
-- moment to arrive. A refused login fails the run.
---@param bot ScriptBot
function OnlineRoom.enterLobby(bot)
  local login = {}
  GAME.netClient:connectSignal("loginFinished", login, function(_, result)
    login.result = result
  end)
  local server = bot:getArg("server")
  if server then
    -- The main menu only reaches the public server and, behind a persisted debug setting, beta and
    -- localhost. Pushing the lobby directly reaches any address and keeps an unattended league
    -- entirely self-contained.
    OnlineRoom.openLobbyOn(server, tonumber(bot:getArg("port")))
  else
    menus.openMainMenuEntry(bot, "mm_2_vs_online")
  end

  -- logging in and receiving the first lobby state takes a moment
  bot:waitForScene("LobbyScene", 60 * 60 * 2)
  OnlineRoom.reportLogin(bot, login)
  bot:waitSeconds(5)
end

return OnlineRoom
