--- Photograph the black fade between two scenes, held a quarter of the way through over the main menu
--- Puts a fade from the main menu to itself on the navigation stack with its update held at a quarter of its length,
--- where the black is half opaque, and shoots it. A render check: the real fade, starting a match, lasts 0.4 seconds.
--- A checkout that changes scenes at once has no fade, and the script only says so.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local FADE_MODULE = "client.src.scenes.Transitions.BlackFadeTransition"
local hasFade = love.filesystem.getInfo(FADE_MODULE:gsub("%.", "/") .. ".lua") ~= nil
local BlackFadeTransition = hasFade and require(FADE_MODULE) or nil

return function(bot)
  menus.waitForMainMenu(bot)
  if not BlackFadeTransition then
    bot:log("this checkout changes scenes at once, with no fade to photograph")
    bot:quit()
    return
  end
  local scenes = GAME.navigationStack.scenes
  local fade = BlackFadeTransition(GAME.timer, 1, function(share) return share end)
  fade.update = function() end
  fade.progress = 0.25
  if fade.updateScenes then
    fade:updateScenes(0)
  end
  fade.oldScene = scenes[#scenes]
  fade.newScene = scenes[#scenes]
  GAME.navigationStack.transition = fade
  bot:wait(30)
  bot:takeShot("fade")
  GAME.navigationStack.transition = nil
  bot:quit()
end
