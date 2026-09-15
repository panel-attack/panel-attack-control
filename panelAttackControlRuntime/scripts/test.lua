--- Run the game's unit tests and print only the failures
--- The full test output is in game.log in the results folder.
--- @arg filter  Run only the test files whose name contains this text
--- @flag debug  Log at debug level
local Launcher = require("tools.panelAttackControlRuntime.Launcher")

return function(bot)
  local args = {}
  if bot:arg("debug") then
    args[#args + 1] = "debug"
  end
  if bot:arg("filter") then
    args[#args + 1] = bot:arg("filter")
  end

  -- the running game already built GAME, which testLauncher's love.load would replace
  local status = Launcher.run(bot, "testLauncher.lua", args, {load = false})
  if status ~= 0 then
    bot:fail("the tests failed with exit status " .. status)
  end
  bot:log("all tests passed")
end
