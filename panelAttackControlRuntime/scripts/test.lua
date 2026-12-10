--- Run the game's unit tests and print only the failures
--- The full test output is in game.log in the results folder.
--- @arg filter  Run only the test files whose name contains this text
--- @flag debug  Log at debug level
local Launcher = require("tools.panelAttackControlRuntime.Launcher")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- The checkout's server/lib/lfs.so is built for the Linux server, so on a Mac every server test fails
-- to load server.FileIO. The server only calls lfs.mkdir, which the shell can do just as well.
local function provideLfsOnMac()
  if love.system.getOS() ~= "OS X" or package.loaded.lfs then
    return
  end

  package.preload.lfs = function()
    return {
      mkdir = function(path)
        return os.execute("mkdir " .. diskFiles.quoteForShell(path) .. " 2>/dev/null")
      end,
    }
  end
end

return function(bot)
  provideLfsOnMac()
  local args = {}
  if bot:getArg("debug") then
    args[#args + 1] = "debug"
  end
  if bot:getArg("filter") then
    args[#args + 1] = bot:getArg("filter")
  end

  -- the running game already built GAME, which testLauncher's love.load would replace
  local status = Launcher.run(bot, "testLauncher.lua", args, {load = false})
  if status ~= 0 then
    bot:fail("the tests failed with exit status " .. status)
  end
  bot:log("all tests passed")
end
