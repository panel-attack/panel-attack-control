-- Checks when a client with a delayed connection sends its messages and takes in the server's
local delayedNetwork = require("tools.panelAttackControlRuntime.scripts.lib.delayedNetwork")
local TcpClient = require("client.src.network.TcpClient")

local now = 0
local runWatcher ---@type fun()
local bot = {watch = function(_, watcher)
  runWatcher = watcher
end}

local getTime = love.timer.getTime
love.timer.getTime = function()
  return now
end

-- Moves the clock on and runs the frame a script would run then
---@param seconds number
local function advanceClock(seconds)
  now = now + seconds
  runWatcher()
end

-- Returns a connected client that lists the messages that got through each way
---@return table tcpClient
---@return string[] sent
---@return string[] received
local function createClient()
  local sent, received = {}, {}
  local tcpClient = {
    socket = {},
    send = function(_, message)
      sent[#sent + 1] = message
      return true
    end,
    queueMessage = function(_, type, message)
      received[#received + 1] = type .. message
    end,
  }
  return tcpClient, sent, received
end

-- Returns a function that makes a message due the seconds after now
---@param seconds number
---@return fun(now: number): number
local function delayBy(seconds)
  return function(time)
    return time + seconds
  end
end

local function testTheGameStillHasTheFunctionsThatAreDelayed()
  assert(type(TcpClient.send) == "function", "TcpClient.send is gone, so nothing sent would be delayed")
  assert(type(TcpClient.queueMessage) == "function", "TcpClient.queueMessage is gone, so nothing received would be delayed")
end

local function testMessagesGetThroughOnceTheirDelayIsOver()
  local tcpClient, sent, received = createClient()
  delayedNetwork.start(bot, tcpClient, delayBy(1), delayBy(3))

  assert(tcpClient:send("input"), "a message held back counts as sent")
  tcpClient:queueMessage("J", "start")
  advanceClock(0.5)
  assert(#sent == 0 and #received == 0, "nothing gets through before its delay is over")
  advanceClock(0.5)
  assert(sent[1] == "input" and #received == 0, "each way has its own delay")
  advanceClock(2)
  assert(received[1] == "Jstart", "the server's message is taken in with its type")
  advanceClock(5)
  assert(#sent == 1 and #received == 1, "a message gets through once")
end

local function testAWayWithoutADelayIsLeftAlone()
  local tcpClient, sent, received = createClient()
  delayedNetwork.start(bot, tcpClient, nil, delayBy(1))

  tcpClient:send("input")
  tcpClient:queueMessage("J", "start")
  assert(sent[1] == "input", "sending is not delayed")
  assert(#received == 0, "receiving is")
end

local function testMessagesKeepTheirOrder()
  local tcpClient, sent = createClient()
  local delay = 5
  delayedNetwork.start(bot, tcpClient, function(time)
    return time + delay
  end)

  tcpClient:send("first")
  delay = 1
  tcpClient:send("second")
  advanceClock(2)
  assert(#sent == 0, "a message can't overtake the one before it")
  advanceClock(3)
  assert(table.concat(sent, " ") == "first second", "both get through in the order they were sent")
end

local function testStoppingLetsTheHeldMessagesThrough()
  local tcpClient, sent, received = createClient()
  local stop = delayedNetwork.start(bot, tcpClient, delayBy(10), delayBy(10))

  tcpClient:send("first")
  tcpClient:queueMessage("J", "start")
  stop()
  tcpClient:send("second")
  assert(table.concat(sent, " ") == "first second", "what was held back goes out before anything new")
  assert(#received == 1, "and what the server sent is taken in")
  advanceClock(20)
  assert(#sent == 2 and #received == 1, "nothing gets through again later")
end

local function testMessagesOfAClosedConnectionAreDropped()
  local tcpClient, sent, received = createClient()
  delayedNetwork.start(bot, tcpClient, delayBy(1), delayBy(1))

  tcpClient:send("old")
  tcpClient:queueMessage("J", "old")
  tcpClient.socket = nil
  assert(not tcpClient:send("offline"), "a client without a connection can't send")
  tcpClient.socket = {}
  tcpClient:send("new")
  advanceClock(1)
  assert(table.concat(sent, " ") == "new" and #received == 0, "only the new connection's messages get through")
end

testTheGameStillHasTheFunctionsThatAreDelayed()
testMessagesGetThroughOnceTheirDelayIsOver()
testAWayWithoutADelayIsLeftAlone()
testMessagesKeepTheirOrder()
testStoppingLetsTheHeldMessagesThrough()
testMessagesOfAClosedConnectionAreDropped()
love.timer.getTime = getTime
