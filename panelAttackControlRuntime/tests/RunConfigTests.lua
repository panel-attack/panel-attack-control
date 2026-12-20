local runConfig = require("tools.panelAttackControlRuntime.runConfig")

local function failureOf(fn, ...)
  local ok, message = pcall(fn, ...)
  assert(not ok, "expected an error")

  return tostring(message)
end

local function testEveryFieldTheToolWritesIsRead()
  local run = runConfig.decode([[{"identity": "panel-attack-testing-x", "window": "640x360@10,20",
    "queue": "/tmp/panel-verify/x/queue", "jobs": "/tmp/panel-verify/x/jobs", "log": "/tmp/panel-verify/x/game.log"}]])
  assert(run.identity == "panel-attack-testing-x")
  assert(run.window == "640x360@10,20")
  assert(run.queue == "/tmp/panel-verify/x/queue")
  assert(run.jobs == "/tmp/panel-verify/x/jobs")
  assert(run.log == "/tmp/panel-verify/x/game.log")
end

-- every game takes scripts, launchers included, so a run without the folders cannot work
local function testARunWithoutAQueueIsRefused()
  local message = failureOf(runConfig.decode, [[{"identity": "x", "jobs": "/j"}]])
  assert(message:find("queue", 1, true), message)
end

local function testAQueueWithoutAJobsFolderIsRefused()
  local message = failureOf(runConfig.decode, [[{"identity": "x", "queue": "/q"}]])
  assert(message:find("jobs", 1, true), message)
end

local function testARunWithoutAnIdentityIsRefused()
  local message = failureOf(runConfig.decode, [[{"queue": "/q", "jobs": "/j"}]])
  assert(message:find("identity", 1, true), message)
end

local function testTextThatIsNotJsonIsRefused()
  local message = failureOf(runConfig.decode, "not json")
  assert(message:find("JSON", 1, true), message)
end

-- love started by hand on the runtime folder has no run file, and the error has to say how to start it instead
local function testAMissingRunFilePathNamesTheTool()
  local message = failureOf(runConfig.read, nil)
  assert(message:find("start this folder with panelAttackControl,", 1, true), message)
end

local function testARunFileThatIsNotThereNamesThePath()
  local message = failureOf(runConfig.read, "/nonexistent/control.json")
  assert(message:find("/nonexistent/control.json", 1, true), message)
end

testEveryFieldTheToolWritesIsRead()
testARunWithoutAQueueIsRefused()
testAQueueWithoutAJobsFolderIsRefused()
testARunWithoutAnIdentityIsRefused()
testTextThatIsNotJsonIsRefused()
testAMissingRunFilePathNamesTheTool()
testARunFileThatIsNotThereNamesThePath()
