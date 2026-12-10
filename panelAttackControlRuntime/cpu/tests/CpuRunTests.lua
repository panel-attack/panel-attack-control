local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local InputBudget = require("common.engine.computerPlayers.InputBudget")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

---@param args table<string, string>
local function fakeBot(args)
  return {
    getArg = function(_, name)
      return args[name]
    end,
    fail = function(_, reason)
      error({failed = reason}, 0)
    end,
  }
end

local function testANumberNotGivenIsTheDefault()
  assert(cpuRun.getNumberArg(fakeBot({}), "seeds", 5) == 5)
end

local function testANumberGivenIsRead()
  assert(cpuRun.getNumberArg(fakeBot({seeds = "20"}), "seeds", 5) == 20)
end

local function testSomethingOtherThanANumberFailsTheCommand()
  local ok, err = pcall(cpuRun.getNumberArg, fakeBot({seeds = "many"}), "seeds", 5)
  assert(not ok and err.failed == "--seeds must be a number, got many", tostring(ok and "passed" or err.failed))
end

local function testTheFirstSeedOfARunIsTheOneEveryRunnerStartsFrom()
  assert(cpuRun.getSeed(1) == 20260927)
  assert(cpuRun.getSeed(3) == 20261129)
end

local function testACpuWithItsOwnMissionsIsScoredOnTheGamesFollowedByThem()
  local missions = cpuRun.loadMissionsToPlay(fakeBot({cpu = "StateBasedCPU"}))
  local game = HeadlessMission.loadGameMissions()
  local files = cpuRun.listMissionFiles("StateBasedCPU")
  assert(string.find(files[1], "client/tests/StateBasedCPUMissions/", 1, true), files[1])
  assert(missions[1].name == game[1].name, missions[1].name)
  assert(missions[#game + 1] and missions[#game + 1].name == "bridge#1", tostring(missions[#game + 1] and missions[#game + 1].name))
end

local function testACpuWithoutMissionsOfItsOwnIsScoredOnTheGamesAlone()
  assert(#cpuRun.listMissionFiles("DummyCpu") == 0)
  assert(#cpuRun.loadMissionsToPlay(fakeBot({cpu = "DummyCpu"})) == #HeadlessMission.loadGameMissions())
end

-- A set named for a level is played at it, the rest at the level the missions were recorded at.
local function testASetNamedForALevelIsPlayedAtIt()
  for _, mission in ipairs(cpuRun.loadMissionsToPlay(fakeBot({cpu = "StateBasedCPU"}))) do
    local asked = string.match(mission.set, " at level (%d+)$")
    assert(mission.level == tonumber(asked), mission.name .. " " .. tostring(mission.level))
  end
end

---A player that presses `getInput` from its frame `from` on, and nothing before.
---@param from integer
---@param input string
local function pressingFrom(from, input)
  local asked = 0
  return {run = function(_, playing)
    asked = asked + 1
    playing:receiveConfirmedInput(asked >= from and input or KeyDataEncoding.idle)
  end, statistics = function() end, inputBudget = InputBudget.standard()}
end

---The checks of a CPU played on the first built mission, which waits for its first input.
---@param player table
---@return MissionChecks
local function checksOn(player)
  local mission = cpuRun.loadMissionsToPlay(fakeBot({file = cpuRun.BUILT_MISSIONS}))[1]
  local checks = cpuRun.newChecks()
  HeadlessMission.attempt(mission.puzzle, function(match, stack)
    return cpuRun.attachChecks(player, match, stack, checks)
  end, 200)

  return checks
end

-- A mission that waits for the CPU's first input holds it to pressing within the allowance.
local function testAFirstInputPastTheAllowanceIsLate()
  local checks = checksOn(pressingFrom(1000, KeyDataEncoding.idle))
  assert(checks.late and checks.thought > cpuRun.THINK_ALLOWANCE_FRAMES, tostring(checks.thought))
end

local function testAFirstInputOnTheAllowancesLastFrameIsNotLate()
  local checks = checksOn(pressingFrom(cpuRun.THINK_ALLOWANCE_FRAMES + 2, "C"))
  assert(not checks.late and checks.thought == cpuRun.THINK_ALLOWANCE_FRAMES, tostring(checks.thought))
end

-- A CPU that reads the colours its blocks will turn into while it thinks is caught at it.
local function testAReadOfTheUnseenWhileThinkingIsCounted()
  local player = pressingFrom(1, KeyDataEncoding.idle)
  local stack
  player.implementation = {getInput = function()
    return string.sub(stack.panelSource.garbagePanelBuffer, 1, 0) .. KeyDataEncoding.idle
  end}
  local run = player.run
  player.run = function(self, playing)
    stack = playing
    self.implementation:getInput()
    run(self, playing)
  end
  local checks = checksOn(player)
  assert(checks.unseenReads.count > 0, tostring(checks.unseenReads.count))
end

local function testNothingUnseenIsCountedForACpuThatDoesNotLook()
  local player = pressingFrom(1, KeyDataEncoding.idle)
  player.implementation = {getInput = function()
    return KeyDataEncoding.idle
  end}
  local run = player.run
  player.run = function(self, playing)
    self.implementation:getInput()
    run(self, playing)
  end
  assert(checksOn(player).unseenReads.count == 0)
end

local function testAFileGivenIsPlayedOnItsOwn()
  local missions = cpuRun.loadMissionsToPlay(fakeBot({file = cpuRun.BUILT_MISSIONS}))
  assert(missions[1].name == "bridge#1", missions[1].name)
end

local function testAFileWithNoPuzzlesFailsTheCommand()
  local ok, err = pcall(cpuRun.loadMissionsToPlay, fakeBot({file = "no/such/file.json"}))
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
    local total, longest, overruns = cpuRun.getThinkingSpent(budget)
    assert(total == 2, tostring(total))
    assert(longest == 0.5, tostring(longest))
    assert(overruns == 3, tostring(overruns))
  end
end

testANumberNotGivenIsTheDefault()
testANumberGivenIsRead()
testSomethingOtherThanANumberFailsTheCommand()
testTheFirstSeedOfARunIsTheOneEveryRunnerStartsFrom()
testACpuWithItsOwnMissionsIsScoredOnTheGamesFollowedByThem()
testACpuWithoutMissionsOfItsOwnIsScoredOnTheGamesAlone()
testASetNamedForALevelIsPlayedAtIt()
testAFirstInputPastTheAllowanceIsLate()
testAFirstInputOnTheAllowancesLastFrameIsNotLate()
testAReadOfTheUnseenWhileThinkingIsCounted()
testNothingUnseenIsCountedForACpuThatDoesNotLook()
testAFileGivenIsPlayedOnItsOwn()
testAFileWithNoPuzzlesFailsTheCommand()
testThinkingIsReadFromEitherShapeOfThinkBudget()
