local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local logger = require("common.lib.logger")

-- The level the rest of the run is entitled to, since these tests move it about.
local LEVEL_BEFORE = logger.logLevel
-- Each test starts from a level of its own rather than from whatever the last one left, or a level
-- that was never put back would read as one that was.
local STARTING_LEVEL = logger.levels.INFO

local function testTheWorkRunsWithTheLogTurnedDownToWarnings()
  logger.setLogLevel(STARTING_LEVEL)
  local during = nil

  quietLogging.runQuietly(function()
    during = logger.logLevel
  end)

  assert(during == logger.levels.WARN, "logged at " .. tostring(during))
end

local function testTheLogLevelComesBack()
  logger.setLogLevel(STARTING_LEVEL)

  quietLogging.runQuietly(function() end)

  assert(logger.logLevel == STARTING_LEVEL, "left the log at " .. tostring(logger.logLevel))
end

-- A command whose work blows up is still followed by another command in the same game, and that one
-- is entitled to the log level it would have had.
local function testTheLogLevelComesBackWhenTheWorkFails()
  logger.setLogLevel(STARTING_LEVEL)

  local ok, err = pcall(quietLogging.runQuietly, function()
    error("the work blew up", 0)
  end)

  assert(not ok and err == "the work blew up", tostring(err))
  assert(logger.logLevel == STARTING_LEVEL, "left the log at " .. tostring(logger.logLevel))
end

testTheWorkRunsWithTheLogTurnedDownToWarnings()
testTheLogLevelComesBack()
testTheLogLevelComesBackWhenTheWorkFails()
logger.setLogLevel(LEVEL_BEFORE)
