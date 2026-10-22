local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local HeadlessMission = require("client.src.debug.HeadlessMission")
local InputBudget = require("common.engine.computerPlayers.InputBudget")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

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

local function testACpuWithItsOwnMissionsIsScoredOnThemInsteadOfTheBuiltOnes()
  local missions = cpuRun.allMissions(fakeBot({cpu = "StateBasedCPU"}))
  local game = HeadlessMission.all()
  local files = cpuRun.missionFiles("StateBasedCPU")
  assert(files[1] ~= cpuRun.BUILT_MISSIONS and string.find(files[1], "client/tests/StateBasedCPUMissions/", 1, true), files[1])
  assert(#missions > #game, tostring(#missions))
end

local function testACpuWithoutMissionsOfItsOwnIsScoredOnTheBuiltOnes()
  local files = cpuRun.missionFiles("DummyCpu")
  assert(#files == 1 and files[1] == cpuRun.BUILT_MISSIONS, tostring(files[1]))
end

-- A set named for a level is played at it, the rest at the level the missions were recorded at.
local function testASetNamedForALevelIsPlayedAtIt()
  for _, mission in ipairs(cpuRun.allMissions(fakeBot({cpu = "StateBasedCPU"}))) do
    local asked = string.match(mission.set, " at level (%d+)$")
    assert(mission.level == tonumber(asked), mission.name .. " " .. tostring(mission.level))
  end
end

-- A mission the CPU does not press in starts once the allowance is thought through, and the attacker waits for it.
local function testAMissionStartsOnceTheAllowanceIsThought()
  local mission = cpuRun.allMissions(fakeBot({file = cpuRun.BUILT_MISSIONS, cpu = "DummyCpu"}))[1]
  local checks = {refusedSwaps = 0, overBudget = 0, thought = 0, forced = false}
  local startedOn
  HeadlessMission.attempt(cpuRun.heldForThinking(mission.puzzle), function(match, stack)
    local idle = {run = function(_, playing)
      if playing.stopWatchIsRunning and not startedOn then
        startedOn = playing.clock
      end
      playing:receiveConfirmedInput(KeyDataEncoding.idle)
    end, statistics = function() end, inputBudget = InputBudget.standard()}
    return cpuRun.withThinkAllowance(idle, match, stack, checks)
  end, 200)
  assert(checks.forced and checks.thought == cpuRun.THINK_ALLOWANCE_FRAMES, tostring(checks.thought))
  assert(startedOn == cpuRun.THINK_ALLOWANCE_FRAMES + 2, tostring(startedOn))
end

local function testAFileGivenIsPlayedOnItsOwn()
  local missions = cpuRun.allMissions(fakeBot({file = cpuRun.BUILT_MISSIONS}))
  assert(missions[1].name == "bridge#1", missions[1].name)
end

local function testAFileWithNoPuzzlesFailsTheCommand()
  local ok, err = pcall(cpuRun.allMissions, fakeBot({file = "no/such/file.json"}))
  assert(not ok and err.failed == "no puzzles in no/such/file.json", tostring(ok and "passed" or err.failed))
end

testANumberNotGivenIsTheDefault()
testANumberGivenIsRead()
testSomethingOtherThanANumberFailsTheCommand()
testTheFirstSeedOfARunIsTheOneEveryRunnerStartsFrom()
testEveryMissionIsTheGamesFollowedByTheBuiltOnes()
testACpuWithItsOwnMissionsIsScoredOnThemInsteadOfTheBuiltOnes()
testACpuWithoutMissionsOfItsOwnIsScoredOnTheBuiltOnes()
testASetNamedForALevelIsPlayedAtIt()
testAMissionStartsOnceTheAllowanceIsThought()
testAFileGivenIsPlayedOnItsOwn()
testAFileWithNoPuzzlesFailsTheCommand()
