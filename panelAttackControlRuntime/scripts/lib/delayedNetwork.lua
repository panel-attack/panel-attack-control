local class = require("common.lib.class")

-- Holds back what a client sends and receives, for scripts that need a slow connection. It delays whole messages, so it
-- can't imitate a dropped connection, a half sent message or low bandwidth.
local delayedNetwork = {}

-- The messages of one direction that are held back, let through in the order they came, as on a TCP connection
---@class HeldMessages
---@field tcpClient TcpClient
---@field socket TcpSocket? the connection the held messages belong to
---@field messages {dueTime: number, deliver: fun()}[]
---@overload fun(tcpClient: TcpClient): HeldMessages
local HeldMessages = class(
  ---@param self HeldMessages
  ---@param tcpClient TcpClient
  function(self, tcpClient)
    self.tcpClient = tcpClient
    self.socket = tcpClient.socket
    self.messages = {}
  end)

-- Forgets the messages of a connection that has closed since
function HeldMessages:dropClosedConnection()
  if self.socket ~= self.tcpClient.socket then
    self.socket = self.tcpClient.socket
    self.messages = {}
  end
end

-- Holds a message until the due time, or longer when the one before it is due later
---@param dueTime number
---@param deliver fun()
function HeldMessages:add(dueTime, deliver)
  self:dropClosedConnection()
  local previous = self.messages[#self.messages]
  if previous then
    dueTime = math.max(dueTime, previous.dueTime)
  end
  self.messages[#self.messages + 1] = {dueTime = dueTime, deliver = deliver}
end

-- Lets the messages due by the time through
---@param time number
function HeldMessages:deliverUntil(time)
  self:dropClosedConnection()
  while self.messages[1] and self.messages[1].dueTime <= time do
    table.remove(self.messages, 1).deliver()
  end
end

-- Delays the client's messages until the script ends or calls the function returned, which lets the held ones through.
-- Each delay gets the time a message is sent or arrives and returns when it gets through; without one there is no delay.
---@param bot ScriptBot
---@param tcpClient TcpClient
---@param getSendDueTime (fun(now: number): number)?
---@param getReceiveDueTime (fun(now: number): number)?
---@return fun() stop
function delayedNetwork.start(bot, tcpClient, getSendDueTime, getReceiveDueTime)
  local send, queueMessage = tcpClient.send, tcpClient.queueMessage
  local sends, receives = HeldMessages(tcpClient), HeldMessages(tcpClient)

  if getSendDueTime then
    tcpClient.send = function(self, message)
      if not self.socket then
        return false
      end
      sends:add(getSendDueTime(love.timer.getTime()), function()
        send(self, message)
      end)
      return true
    end
  end
  if getReceiveDueTime then
    tcpClient.queueMessage = function(self, type, message)
      receives:add(getReceiveDueTime(love.timer.getTime()), function()
        queueMessage(self, type, message)
      end)
    end
  end

  bot:watch(function()
    local now = love.timer.getTime()
    sends:deliverUntil(now)
    receives:deliverUntil(now)
  end)

  return function()
    tcpClient.send, tcpClient.queueMessage = send, queueMessage
    sends:deliverUntil(math.huge)
    receives:deliverUntil(math.huge)
  end
end

return delayedNetwork
