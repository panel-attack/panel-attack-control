local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local logger = require("common.lib.logger")

---@param args table<string, string>
local function fakeBot(args)
  return {
    arg = function(_, name)
      return args[name]
    end,
    fail = function(_, reason)
      error({failed = reason}, 0)
    end,
  }
end

local function testANumberNotGivenIsTheDefault()
  assert(cpuRun.number(fakeBot({}), "seeds", 5) == 5)
end

local function testANumberGivenIsRead()
  assert(cpuRun.number(fakeBot({seeds = "20"}), "seeds", 5) == 20)
end

local function testSomethingOtherThanANumberFailsTheCommand()
  local ok, err = pcall(cpuRun.number, fakeBot({seeds = "many"}), "seeds", 5)
  assert(not ok and err.failed == "--seeds must be a number, got many", tostring(ok and "passed" or err.failed))
end

local function testTheFirstSeedOfARunIsTheOneEveryRunnerStartsFrom()
  assert(cpuRun.seed(1) == 20260927)
  assert(cpuRun.seed(3) == 20261129)
end

local function testARunIsQuietAndTheLogLevelComesBack()
  local before = logger.logLevel
  local during = nil
  cpuRun.quietly(function()
    during = logger.logLevel
  end)
  assert(during == logger.levels.WARN, "logged at " .. tostring(during))
  assert(logger.logLevel == before)
end

local function testTheLogLevelComesBackWhenARunFails()
  local before = logger.logLevel
  local ok, err = pcall(cpuRun.quietly, function()
    error("the CPU crashed", 0)
  end)
  assert(not ok and err == "the CPU crashed", tostring(err))
  assert(logger.logLevel == before)
end

testANumberNotGivenIsTheDefault()
testANumberGivenIsRead()
testSomethingOtherThanANumberFailsTheCommand()
testTheFirstSeedOfARunIsTheOneEveryRunnerStartsFrom()
testARunIsQuietAndTheLogLevelComesBack()
testTheLogLevelComesBackWhenARunFails()
