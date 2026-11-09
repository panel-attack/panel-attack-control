--- One-off: log in to an online lobby and stay there for a person to play, with a key that makes this game's connection slow
--- F9 turns the slow connection on and off. While it is on, the game holds back its answer to each of the server's pings
--- for --delay ms, so the server measures a real round trip that long and every client's warnings react to it.
--- Only ping answers are held back: inputs still go out at once. The window title says whether it is on. Close the game to end.
--- @required name  the name to log in with
--- @arg server  localhost to play on a local server instead of the public one
--- @arg delay  how long each ping answer is held back while slow, in ms; 1500 by default, which the server rates 2 bars
--- @arg slow  true to start with the slow connection on
local TcpClient = require("client.src.network.TcpClient")
local NetworkProtocol = require("common.network.NetworkProtocol")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local TOGGLE_KEY = "f9"
local ACK = NetworkProtocol.clientMessageTypes.acknowledgedPing.prefix

---@class HeldAnswer
---@field client TcpClient
---@field sendAt number seconds on love's timer

local slow = false
---@type HeldAnswer[]
local held = {}

local function showState(name, delay)
  local state = slow and ("SLOW, pings answered " .. delay .. " ms late") or "normal connection"
  love.window.setTitle(name .. ": " .. state .. " (F9 toggles)")
end

-- holds back ping answers while slow; everything else goes out as usual
local function holdPingAnswers(delay)
  local realSend = TcpClient.send
  TcpClient.send = function(client, stringData)
    if slow and stringData == ACK then
      held[#held + 1] = {client = client, sendAt = love.timer.getTime() + delay / 1000}
      return true
    end
    return realSend(client, stringData)
  end
  return realSend
end

local function sendDueAnswers(realSend)
  local now = love.timer.getTime()
  while held[1] and held[1].sendAt <= now do
    local answer = table.remove(held, 1)
    realSend(answer.client, ACK)
  end
end

local lastLoggedBars
-- logs this game's ping as the server measures it whenever its bars change
local function logOwnPing(bot, name)
  local ping = GAME.netClient:pingOf(GAME.localPlayer.publicId)
  if ping and ping.bars and ping.bars ~= lastLoggedBars then
    lastLoggedBars = ping.bars
    bot:log(string.format("%s's ping: %d bars, %s ms now, %s ms avg", name, ping.bars, tostring(ping.current), tostring(ping.average)))
  end
end

local function listenForToggle(bot, name, delay)
  local realKeyPressed = love.keypressed
  love.keypressed = function(key, ...)
    if key == TOGGLE_KEY then
      slow = not slow
      bot:log(name .. (slow and " is now slow" or " is back to normal"))
      showState(name, delay)
    end
    return realKeyPressed(key, ...)
  end
end

return function(bot)
  menus.toMainMenu(bot)
  local name = bot:arg("name")
  local delay = tonumber(bot:arg("delay", "1500"))
  config.name = name
  GAME.localPlayer.name = name
  OnlineRoom.enterLobby(bot)

  slow = bot:arg("slow") == "true"
  local realSend = holdPingAnswers(delay)
  listenForToggle(bot, name, delay)
  showState(name, delay)
  bot:log(name .. " is in the lobby; press F9 in its window to make its connection slow")
  while true do
    sendDueAnswers(realSend)
    logOwnPing(bot, name)
    bot:wait(1)
  end
end
