local Launcher = require("tools.panelAttackControlRuntime.Launcher")
local logger = require("common.lib.logger")

-- graphics that remember what was printed
local function fakeGraphics()
  local graphics = {printed = {}}
  graphics.printf = function(text)
    graphics.printed[#graphics.printed + 1] = text
  end

  return graphics
end

-- a bot that records what the launcher logged and how many frames it waited, without a coroutine.
-- Waiting a frame lets the game draw, as the frame loop does between two updates.
local function fakeBot(fakeLove)
  local bot = {logs = {}, frames = 0}
  function bot:log(message)
    self.logs[#self.logs + 1] = message
  end
  function bot:wait(frames)
    for _ = 1, frames do
      self.frames = self.frames + 1
      if fakeLove.draw then
        fakeLove.draw()
      end
    end
  end

  return bot
end

-- runs launcher source as if it were a file on disk, against a love with almost nothing in it
---@param source string
---@param args string[]?
---@param options table? options.love replaces the empty love
---@return integer status
---@return table bot
---@return table fakeLove
local function launch(source, args, options)
  options = options or {}
  local fakeLove = options.love or {event = {}, graphics = fakeGraphics()}
  options.love = fakeLove
  local bot = fakeBot(fakeLove)
  options.loadFile = function()
    return loadstring(source, "=fakeLauncher")
  end

  return Launcher.run(bot, "fakeLauncher.lua", args or {}, options), bot, fakeLove
end

local function testCallbacksAreCapturedInsteadOfInstalled()
  local _, _, fakeLove = launch([[
    function love.update() love.event.quit(0) end
  ]])
  assert(fakeLove.update == nil)
end

local function testTheQuitStatusIsTheResult()
  local status = launch([[
    function love.update() love.event.quit(3) end
  ]])
  assert(status == 3, status)
end

local function testNothingIsDrawnAfterTheUpdateQuits()
  local _, bot = launch([[
    function love.update() love.event.quit(0) end
    function love.draw() require("common.lib.logger").error("drawn") end
  ]])
  assert(#bot.logs == 0, bot.logs[1])
end

-- testLauncher decides it is done while drawing, and then exits from love.quit
local function testTheQuitCallbackRunsAfterTheDrawQuits()
  local status = launch([[
    function love.draw() love.event.quit() end
    function love.quit() os.exit(5) end
  ]])
  assert(status == 5, status)
end

-- testLauncher exits at load time when no test matches its filter
-- with no window the game never draws, and testLauncher only quits from its draw
local function testALauncherThatQuitsWhileDrawingEndsWithNoWindow()
  local graphics = fakeGraphics()
  graphics.isActive = function() return false end
  local fakeLove = {event = {}, graphics = graphics}
  local bot = fakeBot({})
  local frames = 0
  bot.wait = function()
    frames = frames + 1
    assert(frames < 10, "the launcher never drew")
  end
  local status = Launcher.run(bot, "fakeLauncher.lua", {}, {love = fakeLove, loadFile = function()
    return loadstring([[
      function love.draw() love.event.quit() end
      function love.quit() os.exit(5) end
    ]], "=fakeLauncher")
  end})
  assert(status == 5, status)
end

local function testExitingWhileLoadingStopsBeforeTheFirstUpdate()
  local status, bot = launch([[
    os.exit(1)
    function love.update() require("common.lib.logger").error("updated") end
  ]])
  assert(status == 1, status)
  assert(#bot.logs == 0, bot.logs[1])
end

local function testExitWithTrueIsSuccess()
  local status = launch("os.exit(true)")
  assert(status == 0, status)
end

local function testTheLoadCallbackGetsTheArgumentsWithoutTheLauncherPath()
  local _, bot = launch([[
    local logger = require("common.lib.logger")
    function love.load(args) logger.error(table.concat(args, ",")) love.event.quit(0) end
  ]], {"debug", "StackTests"})
  assert(bot.logs[1] == "debug,StackTests", bot.logs[1])
end

local function testTheLoadCallbackCanBeSkipped()
  local _, bot = launch([[
    function love.load() require("common.lib.logger").error("loaded") end
    function love.update() love.event.quit(0) end
  ]], {}, {load = false})
  assert(#bot.logs == 0, bot.logs[1])
end

local function testArgNamesTheLauncherFirst()
  local _, bot = launch([[
    require("common.lib.logger").error(arg[1] .. " " .. arg[2])
    os.exit(0)
  ]], {"debug"})
  assert(bot.logs[1] == "fakeLauncher.lua debug", bot.logs[1])
end

local function testTheScriptWaitsAFrameBetweenUpdates()
  local _, bot = launch([[
    local updates = 0
    function love.update()
      updates = updates + 1
      if updates == 3 then love.event.quit(0) end
    end
  ]])
  assert(bot.frames == 2, bot.frames)
end

-- testLauncher draws the test it is running, which is what the window should show meanwhile
local function testTheWindowShowsWhatTheLauncherDraws()
  local _, _, fakeLove = launch([[
    function love.draw() love.graphics.printf("Running StackTests", 0, 0, 10, "center") love.event.quit(0) end
  ]])
  assert(fakeLove.graphics.printed[1] == "Running StackTests", fakeLove.graphics.printed[1])
end

local function testTheGameDrawsAgainAfterTheLauncherEnds()
  local gameDraw = function() end
  local _, _, fakeLove = launch([[
    function love.draw() love.event.quit(0) end
  ]], {}, {love = {event = {}, graphics = fakeGraphics(), draw = gameDraw}})
  assert(fakeLove.draw == gameDraw)
end

local function testALauncherThatDrawsNothingLeavesTheGameOnScreen()
  local gameDraws = 0
  launch([[
    local updates = 0
    function love.update() updates = updates + 1 if updates == 2 then love.event.quit(0) end end
  ]], {}, {love = {event = {}, graphics = fakeGraphics(), draw = function() gameDraws = gameDraws + 1 end}})
  assert(gameDraws == 1, gameDraws)
end

local function testAFailingDrawFailsTheRunAndGivesTheWindowBack()
  local gameDraw = function() end
  local fakeLove = {event = {}, graphics = fakeGraphics(), draw = gameDraw}
  local ok, message = pcall(launch, [[
    function love.draw() error("draw broke") end
  ]], {}, {love = fakeLove})
  assert(not ok)
  assert(tostring(message):find("draw broke", 1, true), message)
  assert(fakeLove.draw == gameDraw)
end

-- a test that logs an error on purpose would otherwise look like a failure on the terminal
local function testOnlyErrorsTheLauncherItselfLogsReachTheScriptLog()
  local _, bot = launch([[
    local logger = require("common.lib.logger")
    package.loaded["launcherTests.fakeTest"] = {run = loadstring("require('common.lib.logger').error('elsewhere')", "=elsewhere")}
    package.loaded["launcherTests.fakeTest"].run()
    logger.error("Test failed: StackTests")
    os.exit(1)
  ]])
  assert(#bot.logs == 1, table.concat(bot.logs, " | "))
  assert(bot.logs[1] == "Test failed: StackTests", bot.logs[1])
end

-- verificationLauncher blanks logger.info for speed, which must not outlast the run
local function testTheLoggerIsRestored()
  local info, error, level = logger.info, logger.error, logger.logLevel
  launch([[
    local logger = require("common.lib.logger")
    logger.info = function() end
    logger.setLogLevel(logger.levels.ERROR)
    os.exit(0)
  ]])
  assert(logger.info == info)
  assert(logger.error == error)
  assert(logger.logLevel == level)
end

local function testModulesTheLauncherLoadedAreForgotten()
  launch([[
    package.loaded["launcherTests.loadedByTheLauncher"] = true
    os.exit(0)
  ]])
  assert(package.loaded["launcherTests.loadedByTheLauncher"] == nil)
  assert(package.loaded["common.lib.logger"] == logger)
end

local function testAFailingCallbackRaisesAndStillRestoresTheLogger()
  local info = logger.info
  local ok, message = pcall(launch, [[
    local logger = require("common.lib.logger")
    function love.update() logger.info = function() end error("update broke") end
  ]])
  assert(not ok)
  assert(tostring(message):find("update broke", 1, true), message)
  assert(logger.info == info)
end

local function testIsolatedModulesUnderThePrefixAreLoadedFresh()
  package.loaded["launcherTests.prefix.module"] = "old"
  local seen
  Launcher.isolateModules("launcherTests.prefix.", function()
    seen = package.loaded["launcherTests.prefix.module"]
    package.loaded["launcherTests.prefix.module"] = "new"
  end)
  assert(seen == nil, seen)
  assert(package.loaded["launcherTests.prefix.module"] == "old")
  package.loaded["launcherTests.prefix.module"] = nil
end

testCallbacksAreCapturedInsteadOfInstalled()
testTheQuitStatusIsTheResult()
testNothingIsDrawnAfterTheUpdateQuits()
testTheQuitCallbackRunsAfterTheDrawQuits()
testALauncherThatQuitsWhileDrawingEndsWithNoWindow()
testExitingWhileLoadingStopsBeforeTheFirstUpdate()
testExitWithTrueIsSuccess()
testTheLoadCallbackGetsTheArgumentsWithoutTheLauncherPath()
testTheLoadCallbackCanBeSkipped()
testArgNamesTheLauncherFirst()
testTheScriptWaitsAFrameBetweenUpdates()
testTheWindowShowsWhatTheLauncherDraws()
testTheGameDrawsAgainAfterTheLauncherEnds()
testALauncherThatDrawsNothingLeavesTheGameOnScreen()
testAFailingDrawFailsTheRunAndGivesTheWindowBack()
testOnlyErrorsTheLauncherItselfLogsReachTheScriptLog()
testTheLoggerIsRestored()
testModulesTheLauncherLoadedAreForgotten()
testAFailingCallbackRaisesAndStillRestoresTheLogger()
testIsolatedModulesUnderThePrefixAreLoadedFresh()
