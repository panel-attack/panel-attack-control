--- Rename an account on the server by logging in as it once with the new name, then close
--- The login sends the account's private ID with the new name, which the server takes as a rename
--- as long as no other account holds that name. The profile's own ID and name are not changed.
--- Frees a name held by an account that no longer plays: rename that account to something else.
--- @required userId  The private user ID of the account to rename
--- @required name  The name the account gets
--- @arg server  localhost to rename on a local server instead of the public one
local LobbyScene = require("client.src.scenes.LobbyScene")
local save = require("client.src.save")
local AccountLogin = require("tools.panelAttackControlRuntime.scripts.account.AccountLogin")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- how long the server may take to answer the login
local LOGIN_FRAMES = 60 * 90

return function(bot)
  local userId = bot:getArg("userId")
  local name = bot:getArg("name")
  local problem = AccountLogin.findNameProblem(name)
  if problem then
    bot:fail("the server would refuse the name " .. name .. ": " .. problem)
  end

  menus.waitForMainMenu(bot)
  local login = {}
  GAME.netClient:connectSignal("loginFinished", login, function(_, result)
    login.result = result
  end)
  local restore = AccountLogin.loginAs(save, config, userId, name)
  bot:log("logging in as " .. userId .. " with the name " .. name)
  if bot:getArg("server") == "localhost" then
    GAME.navigationStack:push(LobbyScene({serverIp = "localhost"}))
  else
    menus.openMainMenuEntry(bot, "mm_2_vs_online")
  end

  local answered = bot:waitForState(function()
    return login.result ~= nil
  end, LOGIN_FRAMES)
  restore()
  if not answered then
    bot:fail("no answer from the server within " .. LOGIN_FRAMES / 60 .. " seconds")
  end

  local message = tostring(login.result.message):gsub("\n", "; ")
  bot:log("server: " .. message)
  if not login.result.loggedIn then
    bot:fail("login refused, the name is unchanged")
  end
  bot:quit()
end
