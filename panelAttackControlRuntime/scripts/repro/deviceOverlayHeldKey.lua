--- One-off: claim a device in the hold-a-button overlay of a mode's first setup screen while some other key, bound to
--- nothing, is held, and check the overlay still closes once the claiming button is let go. Fails when the overlay
--- is still open --seconds after the claim.
--- @arg server  localhost to open online Endless from a local server's lobby instead of Endless from the main menu
--- @arg name  the name to log in with online, SoloPlayer by default
--- @arg heldKey  the key held throughout, f8 by default, standing in for any key the game believes held
--- @arg seconds  how long the overlay gets to close after the claim, 4 by default
--- @arg out  an absolute directory to film into, a PNG every --every frames with frames.tsv beside them
--- @arg every  how many frames apart the film's shots are, 6 by default
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local film = require("tools.panelAttackControlRuntime.scripts.repro.filmEvery")
local inputManager = require("client.src.inputManager")

local CLAIM_KEY = menus.PLAYER_KEYS[1].swap

local function openEndlessSetup(bot)
  if bot:arg("server") then
    config.name = bot:arg("name", "SoloPlayer")
    -- online rooms find the local player by this name
    GAME.localPlayer.name = config.name
    OnlineRoom.enterLobby(bot)
    bot:selectEntry("mm_1_endless")
    bot:tap("return", 30)
  else
    menus.toMainMenu(bot)
    menus.openMainMenuEntry(bot, "mm_1_endless", "EndlessMenu")
  end
  bot:waitForScene("EndlessMenu", 60 * 20)
end

-- The overlay's state and every key the game believes is held, for the film's captions
local function caption(bot)
  local held = {}
  for key, _ in pairs(inputManager.allKeys.isPressed) do
    held[#held + 1] = key
  end
  table.sort(held)
  local state = bot:state()
  return string.format("overlay %s | device %s | keys held: %s", state.overlayActive and "OPEN" or "closed",
    state.hasDevice and "claimed" or "none", #held > 0 and table.concat(held, " ") or "none")
end

local function overlayOpen(bot)
  return bot:state().overlayActive == true
end

-- Waits up to seconds for the overlay to close, logging each second, and returns how long it took or nil
local function secondsUntilClosed(bot, seconds)
  local start = love.timer.getTime()
  while love.timer.getTime() - start < seconds do
    bot:wait(6)
    if not overlayOpen(bot) then
      return love.timer.getTime() - start
    end
  end
  bot:log(string.format("after %.1f s: %s", love.timer.getTime() - start, bot:stateSummary()))
end

return function(bot)
  local heldKey = bot:arg("heldKey", "f8")
  local seconds = tonumber(bot:arg("seconds", "4"))
  local stopFilm = film(bot, bot:arg("out"), tonumber(bot:arg("every", "6")), function()
    return caption(bot)
  end)

  openEndlessSetup(bot)
  if not bot:waitForState(function(state) return state.overlayActive == true end, 120) then
    bot:fail("the device overlay did not open on the first setup screen: " .. bot:stateSummary())
  end
  bot:shot("overlay-open")

  bot:keyDown(heldKey)
  bot:wait(30)
  bot:log("holding " .. heldKey .. ", claiming with " .. CLAIM_KEY)
  bot:hold(CLAIM_KEY, 0.6)
  if not bot:state().hasDevice then
    bot:fail("holding " .. CLAIM_KEY .. " did not claim a device: " .. bot:stateSummary())
  end
  bot:log("ok: holding " .. CLAIM_KEY .. " claimed a device")

  local closedAfter = secondsUntilClosed(bot, seconds)
  bot:shot("after-claim")
  bot:keyUp(heldKey)
  local closedAfterRelease = closedAfter or secondsUntilClosed(bot, 2)
  bot:wait(30)
  stopFilm()

  if not closedAfter then
    bot:fail(string.format("the overlay stayed open %d s after the device was claimed and its button let go, while %s was held%s",
      seconds, heldKey, closedAfterRelease and string.format("; it closed %.1f s after %s was let go", closedAfterRelease, heldKey) or ""))
  end
  bot:log(string.format("ok: the overlay closed %.1f s after the claim with %s still held", closedAfter, heldKey))
  bot:quit()
end
