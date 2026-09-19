local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")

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

testANumberNotGivenIsTheDefault()
testANumberGivenIsRead()
testSomethingOtherThanANumberFailsTheCommand()
testTheFirstSeedOfARunIsTheOneEveryRunnerStartsFrom()
