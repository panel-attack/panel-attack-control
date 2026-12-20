local JobRunner = require("tools.panelAttackControlRuntime.JobRunner")

local function fakes()
  local f = {claims = 0, finished = {}, logs = {}, starts = 0, settled = false, jobs = {}}
  f.queue = {
    claim = function()
      f.claims = f.claims + 1
      return table.remove(f.jobs, 1)
    end,
    finish = function(_, job, result)
      f.finished[#f.finished + 1] = {job = job, result = result}
    end,
  }
  f.runner = {
    frame = 0,
    start = function(script)
      f.starts = f.starts + 1
      f.running = true
      f.script = script
    end,
    update = function()
      f.runner.frame = f.runner.frame + 1
    end,
    isRunning = function()
      return f.running == true
    end,
    releaseHeld = function()
      f.released = true
    end,
  }
  f.slate = {
    begin = function()
      f.begun = true
    end,
    update = function()
      return f.settled
    end,
  }
  f.jobRunner = JobRunner({
    queue = f.queue,
    runner = f.runner,
    slate = f.slate,
    pollFrames = 10,
    isRunOver = function()
      return f.runIsOver == true
    end,
    startOver = function()
      f.startsOver = (f.startsOver or 0) + 1
    end,
    loadScript = function(path)
      if path == "missing.lua" then
        return nil, "no such file"
      end
      return function() end
    end,
    setShots = function(dir)
      f.shots = dir
    end,
    log = function(path, message)
      f.logs[#f.logs + 1] = path .. ": " .. message
    end,
  })

  return f
end

local function job(script)
  return {id = "1", script = script or "a.lua", scriptArgs = {entry = "x"}, logPath = "/j/1/command.log", shots = "/j/1/shots"}
end

local function testTheGameStartsOverOnceTheRunIsOver()
  local f = fakes()
  f.jobRunner:update()
  assert(not f.startsOver)
  f.runIsOver = true
  for _ = 1, 10 do
    f.jobRunner:update()
  end
  assert(f.startsOver == 1)
end

local function testAScriptStillQueuedRunsBeforeTheGameStartsOver()
  local f = fakes()
  f.runIsOver = true
  f.jobs = {job()}
  f.jobRunner:update()
  assert(not f.startsOver and f.begun)
end

local function testTheQueueIsCheckedAtOnceAndThenEveryFewFrames()
  local f = fakes()
  f.jobRunner:update()
  assert(f.claims == 1)
  for _ = 1, 9 do
    f.jobRunner:update()
  end
  assert(f.claims == 1)
  f.jobRunner:update()
  assert(f.claims == 2)
end

local function testAScriptWaitsForACleanSlate()
  local f = fakes()
  f.jobs = {job()}
  f.jobRunner:update()
  f.jobRunner:update()
  assert(f.begun == true)
  assert(f.starts == 0)
end

local function testAScriptStartsWithItsJobOnceTheSlateIsClean()
  local f = fakes()
  f.jobs = {job()}
  f.jobRunner:update()
  f.settled = true
  f.jobRunner:update()
  assert(f.starts == 1)
  assert(f.runner.args.entry == "x")
  assert(f.runner.logPath == "/j/1/command.log")
  assert(f.shots == "/j/1/shots")
end

-- the tool already names the script it ran, so the log holds only what the script said
local function testStartingAScriptWritesNothingToItsLog()
  local f = fakes()
  f.jobs = {job()}
  f.settled = true
  f.jobRunner:update()
  f.jobRunner:update()
  assert(f.starts == 1)
  assert(#f.logs == 0, f.logs[1])
end

local function testAFinishedScriptWritesItsResultAndLetsGoOfInput()
  local f = fakes()
  f.jobs = {job()}
  f.settled = true
  f.jobRunner:update()
  f.jobRunner:update()
  f.running = false
  f.runner.result = {status = 0, frames = 12}
  f.jobRunner:update()
  assert(#f.finished == 1 and f.finished[1].result.status == 0)
  assert(f.released == true)
end

local function testAScriptThatCannotBeLoadedFailsItsJob()
  local f = fakes()
  f.jobs = {job("missing.lua")}
  f.settled = true
  f.jobRunner:update()
  f.jobRunner:update()
  assert(f.starts == 0)
  assert(f.finished[1].result.status == 1)
  assert(f.finished[1].result.message:find("no such file", 1, true))
end

local function testACrashFailsTheRunningJob()
  local f = fakes()
  f.jobs = {job()}
  f.settled = true
  f.jobRunner:update()
  f.jobRunner:update()
  f.jobRunner:crash("boom")
  assert(f.finished[1].result.status == 1)
  assert(f.finished[1].result.message:find("boom", 1, true))
  assert(f.logs[#f.logs]:find("FAILED crashed: boom", 1, true), f.logs[#f.logs])
end

local function testACrashWithNoJobWritesNothing()
  local f = fakes()
  f.jobRunner:update()
  f.jobRunner:crash("boom")
  assert(#f.finished == 0 and #f.logs == 0)
end

testTheQueueIsCheckedAtOnceAndThenEveryFewFrames()
testTheGameStartsOverOnceTheRunIsOver()
testAScriptStillQueuedRunsBeforeTheGameStartsOver()
testAScriptWaitsForACleanSlate()
testAScriptStartsWithItsJobOnceTheSlateIsClean()
testStartingAScriptWritesNothingToItsLog()
testAFinishedScriptWritesItsResultAndLetsGoOfInput()
testAScriptThatCannotBeLoadedFailsItsJob()
testACrashFailsTheRunningJob()
testACrashWithNoJobWritesNothing()
