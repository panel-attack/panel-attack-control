--- Log in to the public server once under a name, so the server makes an account for it, and print the id it saved
--- Open the game first with `launch "user-id=need a new user id" username=<name>` in an identity of its own: the
--- server answers a login with no id by making a new account under the name, and the game saves its id in the
--- identity's servers folder, never in the profile.
--- @arg loginFile  The file the server's answer to the login is written to
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.cpu.league.OnlineRoom")

return function(bot)
  OnlineRoom.enterLobby(bot)
  -- read from the file, since the user-id launch argument answers every read of it with what it was given
  local id = love.filesystem.read("servers/" .. tostring(GAME.connected_server_ip) .. "/user_id.txt")
  bot:log(string.format("account %s on %s: user id %s", tostring(config.name), tostring(GAME.connected_server_ip),
                        tostring(id)))
  bot:quit()
end
