--- Photograph the online lobby while it logs in and once it has
--- Pushes the lobby for the given server, shoots it a few frames in, then waits for the login to finish
--- and shoots the lobby. A server that never answers leaves only the first shot.
--- @required server  the address to log in to, such as localhost
--- @arg port  the server's port
--- @arg name  the name to log in with, LobbyScreens if not given
local Lobby = require("client.src.scenes.Lobby")
local NetClient = require("client.src.network.NetClient")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

return function(bot)
  menus.toMainMenu(bot)
  config.name = bot:arg("name") or "LobbyScreens"
  GAME.navigationStack:push(Lobby({serverIp = bot:arg("server"), serverPort = tonumber(bot:arg("port"))}))
  bot:waitForScene("Lobby", 120)
  bot:wait(3)
  bot:shot("lobby-login")
  local loggedIn = bot:waitForState(function()
    return GAME.netClient.state ~= NetClient.STATES.LOGIN and GAME.netClient.state ~= NetClient.STATES.OFFLINE
  end, 60 * 15)
  if not loggedIn then
    bot:log("still not logged in: " .. tostring(GAME.netClient.loginState))
    bot:quit()
    return
  end
  bot:waitSeconds(3)
  bot:shot("lobby")
  bot:quit()
end
