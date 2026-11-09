--- One-off: measures how far behind each stack runs on each client in an online match when one client's connection is
--- slow, to check whether starting the match at the same moment on both clients would shrink the lag.
--- Two games log in to the same lobby; the host challenges the guest to vs and neither touches the panels.
--- --delay holds back everything this game sends and everything it receives by that many ms, a real one way trip.
--- --balance holds this game's stack that many ms longer after the opponent's first input arrives, on top of the game's
--- own wait for that input, as a client evening out the lag would.
--- Every second of the match each game logs every stack's clock and how far it is behind the match clock, and at
--- the end the average from second 5 to the end, per stack.
--- The host holds raise after --seconds so the match ends. Needs a window for the room's device prompt.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
--- @arg delay  one way delay of this game's connection, in ms; 0 by default
--- @arg balance  how much longer this game holds its stack after the opponent's first input, in ms; 0 by default
--- @arg seconds  how long the match runs before the host tops out, 25 by default
local socket = require("socket")
local TcpClient = require("client.src.network.TcpClient")
local BattleRoom = require("client.src.BattleRoom")
local PlayerStack = require("client.src.PlayerStack")
-- adds the online send_controls to PlayerStack, so it has to be loaded before that is wrapped
require("client.src.network.PlayerStack")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.league.Controllers")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")

local PARTNER_FRAMES = 60 * 120
local MEASURE_FROM_SECOND = 5

---@class DelayedCall
---@field at number seconds on love's timer
---@field run fun()

---@type DelayedCall[]
local delayed = {}
---@type string[] wall clock times, comparable between the two games
local wallLog = {}

local function expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:stateSummary())
  end
  bot:log("ok: " .. message)
end

-- delays every send and every received message by delayMs, keeping their order
local function slowConnection(delayMs)
  local realSend = TcpClient.send
  local realQueue = TcpClient.queueMessage
  TcpClient.send = function(client, stringData)
    delayed[#delayed + 1] = {at = love.timer.getTime() + delayMs / 1000, run = function()
      realSend(client, stringData)
    end}
    return true
  end
  TcpClient.queueMessage = function(client, type, data)
    delayed[#delayed + 1] = {at = love.timer.getTime() + delayMs / 1000, run = function()
      realQueue(client, type, data)
    end}
  end
  -- the net client reads the socket once a frame, whatever the script is doing
  local realProcess = TcpClient.processIncomingMessages
  TcpClient.processIncomingMessages = function(client)
    local now = love.timer.getTime()
    while delayed[1] and delayed[1].at <= now do
      table.remove(delayed, 1).run()
    end
    return realProcess(client)
  end
end

-- notes when the start arrives on the shared wall clock
local function noteMatchStart()
  local realStartMatch = BattleRoom.startMatch
  BattleRoom.startMatch = function(battleRoom, replay)
    wallLog[#wallLog + 1] = string.format("start arrived at wall %.3f", socket.gettime())
    return realStartMatch(battleRoom, replay)
  end
end

-- The game already holds a local stack at frame 1 until the opponent's first input arrives (PlayerStack:send_controls).
-- This holds it balanceMs longer than that, the way a client that knows both pings could even out the lag.
local function holdAfterFirstOpponentInput(balanceMs)
  local realSendControls = PlayerStack.send_controls
  local releaseAt
  local released = false
  PlayerStack.send_controls = function(stack)
    if not released and stack.garbageTarget and #stack.garbageTarget.engine.confirmedInput > 0 then
      local now = love.timer.getTime()
      if not releaseAt then
        releaseAt = now + balanceMs / 1000
        wallLog[#wallLog + 1] = string.format("opponent's first input at wall %.3f", socket.gettime())
      end
      if now < releaseAt then
        return
      end
      released = true
      wallLog[#wallLog + 1] = string.format("local stack released at wall %.3f", socket.gettime())
    end
    return realSendControls(stack)
  end
end

local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

local function selectFirstPlayer(bot)
  for _ = 1, 12 do
    local menu = gameState.currentScene().lobbyMenu
    local entries = menu.menuItems or menu.children or {}
    if isPlayerEntry(entries[menu.selectedIndex]) then
      return
    end
    bot:tap("down", 8)
  end
end

local function openRoom(bot, role)
  if role == "guest" then
    expect(bot, bot:waitForState(function(state)
      return (state.incomingChallenges or 0) > 0
    end, PARTNER_FRAMES * 2), "a challenge arrived")
    bot:waitSeconds(1)
  end
  selectFirstPlayer(bot)
  bot:tap("return", 30)
  bot:selectEntry("vs", {exact = true})
  bot:tap("return", 30)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inCharacterSelect(bot)
  end, PARTNER_FRAMES * 2), "the room opened")
  bot:waitSeconds(2)
end

---@param stack table a client stack
---@return string
local function stackLabel(stack)
  return (stack.player and stack.player.name or "?") .. (stack.engine.is_local and " (local)" or " (remote)")
end

local function waitFrames(bot, frames)
  bot:wait(frames)
end

-- logs every stack's framesBehind once a second until the match ends, then each stack's average from MEASURE_FROM_SECOND
local function measure(bot, driver, role, seconds)
  local match = gameState.currentScene().match
  local sums, counts = {}, {}
  local second = 0
  while OnlineRoom.inOnlineMatch(bot) and not match.engine:hasEnded() do
    waitFrames(bot, 60)
    second = second + 1
    local parts = {}
    for i, stack in ipairs(match.stacks) do
      -- framesBehind only updates on frames the stack runs, so a starved stack would keep an old value
      local behind = match.engine.clock - stack.engine.clock
      parts[#parts + 1] = stackLabel(stack) .. " clock " .. stack.engine.clock .. " behind " .. behind
      if second >= MEASURE_FROM_SECOND and not match.engine:hasEnded() then
        sums[i] = (sums[i] or 0) + behind
        counts[i] = (counts[i] or 0) + 1
      end
    end
    bot:log(string.format("second %d (wall %.3f): match clock %d, %s", second, socket.gettime(), match.engine.clock,
      table.concat(parts, ", ")))
    if role == "host" and second == seconds then
      driver.hold("Raise1")
    end
  end
  for i, stack in ipairs(match.stacks) do
    if counts[i] then
      bot:log(string.format("RESULT %s: %.1f frames behind on average (%.0f ms) over %d seconds", stackLabel(stack),
        sums[i] / counts[i], sums[i] / counts[i] * 1000 / 60, counts[i]))
    end
  end
  for _, line in ipairs(wallLog) do
    bot:log(line)
  end
  if role == "host" then
    driver.release("Raise1")
  end
end

return function(bot)
  menus.toMainMenu(bot)
  config.name = bot:arg("name")
  GAME.localPlayer.name = config.name
  local role = bot:arg("role")
  local delayMs = tonumber(bot:arg("delay", "0"))
  local balanceMs = tonumber(bot:arg("balance", "0"))
  local seconds = tonumber(bot:arg("seconds", "25"))
  OnlineRoom.enterLobby(bot)
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)
  if delayMs > 0 then
    slowConnection(delayMs)
  end
  noteMatchStart()
  holdAfterFirstOpponentInput(balanceMs)
  bot:log(string.format("%s: %d ms each way, stack held %d ms after the opponent's first input", config.name, delayMs, balanceMs))

  waitFrames(bot, 60 * 4)
  openRoom(bot, role)
  waitFrames(bot, 60)
  if role == "host" then
    OnlineRoom.readyUp(bot, driver)
  else
    waitFrames(bot, 60 * 4)
    OnlineRoom.readyUp(bot, driver)
  end
  while not OnlineRoom.inOnlineMatch(bot) do
    waitFrames(bot, 1)
  end
  bot:log("ok: the match started")
  waitFrames(bot, 1)
  measure(bot, driver, role, seconds)
  waitFrames(bot, 120)
  bot:quit()
end
