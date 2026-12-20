--- Check that the game can be drawn before its first update, as it is on Windows with AMD graphics
--- There the updater doesn't restart into the game: it loads it in the middle of a frame of its own, which then draws it.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local secondGame = require("tools.panelAttackControlRuntime.scripts.lib.secondGame")

return function(bot)
  menus.waitForMainMenu(bot)
  secondGame.run(function()
    love.load({}, {})
    love.draw()
    bot:log("drawn before the first update, then booted to " .. secondGame.finishBoot())
  end)
  bot:quit()
end
