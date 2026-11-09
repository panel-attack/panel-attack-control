--- One-off: log in to a lobby, start a one player mode from it and check the match keeps running instead of
--- dropping back to the lobby. Fails, with how long the match lasted, when the client disconnects or leaves
--- the match before --seconds have passed.
--- @arg name  the name to log in with, SoloPlayer by default
--- @arg server  localhost to play on a local server instead of the public one
--- @arg mode  the lobby entry to start: mm_1_endless (the default), mm_1_time or mm_1_vs
--- @arg seconds  how long the match must keep running, 30 by default
--- @arg out  an absolute directory to film into, a PNG every --every frames with frames.tsv beside them
--- @arg every  how many frames apart the film's shots are, 6 by default
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local film = require("tools.panelAttackControlRuntime.scripts.repro.filmEvery")

local SETUP_SCENES = {mm_1_endless = "EndlessMenu", mm_1_time = "TimeAttackMenu", mm_1_vs = "CharacterSelectVsSelf"}
local GAME_SCENES = {mm_1_endless = "EndlessGame", mm_1_time = "TimeAttackGame", mm_1_vs = "VsSelfGame"}

return function(bot)
  local mode = bot:arg("mode", "mm_1_endless")
  local seconds = tonumber(bot:arg("seconds", "30"))
  local disconnects = {}
  GAME.netClient:connectSignal("clientDisconnected", disconnects, function(_, voluntary)
    disconnects[#disconnects + 1] = {time = love.timer.getTime(), voluntary = voluntary}
  end)

  config.name = bot:arg("name", "SoloPlayer")
  -- online rooms find the local player by this name
  GAME.localPlayer.name = config.name
  OnlineRoom.enterLobby(bot)
  local stopFilm = film(bot, bot:arg("out"), tonumber(bot:arg("every", "6")))
  bot:selectEntry(mode)
  bot:tap("return", 30)
  bot:waitForState(function()
    return bot:scene() == SETUP_SCENES[mode]
  end, 60 * 20)
  bot:wait(30)
  bot:shot("setup")
  menus.claimDevices(bot, {"z"})
  bot:shot("claimed")
  menus.moveCursorTo(bot, "readyButton", "right")
  bot:repeatUntil(function()
    bot:press("return", 10)
  end, function()
    return bot:scene() == GAME_SCENES[mode]
  end, 10, 60)
  if bot:scene() ~= GAME_SCENES[mode] then
    bot:fail("the match never started: " .. bot:stateSummary())
  end

  local start = love.timer.getTime()
  bot:log("match started in " .. tostring(bot:scene()) .. ", net client " .. tostring(GAME.netClient.state))
  local lasted
  while love.timer.getTime() - start < seconds do
    bot:waitSeconds(1)
    local elapsed = love.timer.getTime() - start
    bot:log(string.format("%5.1f s: scene %s, net client %s", elapsed, tostring(bot:scene()), tostring(GAME.netClient.state)))
    if bot:scene() ~= GAME_SCENES[mode] or #disconnects > 0 then
      lasted = elapsed
      break
    end
  end
  bot:waitSeconds(3)
  stopFilm()

  if lasted then
    local disconnect = disconnects[1]
    local detail = disconnect and string.format(", the client disconnected %.1f s into the match (voluntary %s)",
      disconnect.time - start, tostring(disconnect.voluntary)) or ", without a disconnect"
    bot:fail(string.format("left the match after %.1f s%s, now in %s", lasted, detail, tostring(bot:scene())))
  end
  bot:log(string.format("ok: the match kept running for %d s with the client online", seconds))
  OnlineRoom.abandonRoom(bot, "done")
  bot:quit()
end
