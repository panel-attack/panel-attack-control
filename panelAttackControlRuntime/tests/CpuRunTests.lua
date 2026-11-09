local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")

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

local function testEveryMissionIsTheGamesFollowedByTheBuiltOnes()
  local missions = cpuRun.allMissions(fakeBot({}))
  local game = HeadlessMission.all()
  assert(missions[1].name == game[1].name, missions[1].name)
  assert(missions[#game + 1] and missions[#game + 1].name == "bridge#1", tostring(missions[#game + 1] and missions[#game + 1].name))
end

local function testAFileGivenIsPlayedOnItsOwn()
  local missions = cpuRun.allMissions(fakeBot({file = cpuRun.BUILT_MISSIONS}))
  assert(missions[1].name == "bridge#1", missions[1].name)
end

local function testAFileWithNoPuzzlesFailsTheCommand()
  local ok, err = pcall(cpuRun.allMissions, fakeBot({file = "no/such/file.json"}))
  assert(not ok and err.failed == "no puzzles in no/such/file.json", tostring(ok and "passed" or err.failed))
end

local function testThinkingIsReadFromEitherShapeOfThinkBudget()
  local current = {
    totalThinkingSeconds = function() return 2 end,
    longestThinkingSeconds = function() return 0.5 end,
    overrunFrameCount = function() return 3 end,
  }
  local older = {
    charged = function() return 2 end,
    worst = function() return 0.5 end,
    overruns = function() return 3 end,
  }
  for _, budget in ipairs({current, older}) do
    local total, longest, overruns = cpuRun.thinking(budget)
    assert(total == 2, tostring(total))
    assert(longest == 0.5, tostring(longest))
    assert(overruns == 3, tostring(overruns))
  end
end

testANumberNotGivenIsTheDefault()
testANumberGivenIsRead()
testSomethingOtherThanANumberFailsTheCommand()
testTheFirstSeedOfARunIsTheOneEveryRunnerStartsFrom()
testEveryMissionIsTheGamesFollowedByTheBuiltOnes()
testAFileGivenIsPlayedOnItsOwn()
testAFileWithNoPuzzlesFailsTheCommand()
testThinkingIsReadFromEitherShapeOfThinkBudget()
