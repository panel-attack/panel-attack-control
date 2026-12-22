--- Photograph the loading screen the game shows while it boots
--- Shows a boot scene whose setup reports one loading step and never finishes, and shoots it. A render check: the real
--- boot passes before a command can shoot it.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local BootScene = require("client.src.scenes.BootScene")
local GraphicsUtil = require("client.src.graphics.graphics_util")

return function(bot)
  menus.waitForMainMenu(bot)
  local bootScene = BootScene({setupRoutine = function()
    while true do
      coroutine.yield(loc("ld_stages"))
    end
  end})
  GAME.navigationStack:push(bootScene)
  bot:waitForScene("BootScene", 120)
  bot:wait(30)
  bot:takeShot("boot")
  -- the boot scene never finishes here, so its larger font would stay set for the suite's next command
  love.graphics.setFont(GraphicsUtil.getGlobalFont())
  bot:quit()
end
