local windowReuse = require("tools.panelAttackControlRuntime.windowReuse")

local function fakeThread()
  return {
    running = false,
    isRunning = function(self)
      return self.running
    end,
  }
end

local function testAGameWhoseThreadStillRunsCannotStartOver()
  local thread = fakeThread()
  local threadModule = {
    newThread = function(_)
      return thread
    end,
  }
  local config = {renderer = "metal"}
  windowReuse.trackThreads(threadModule)
  windowReuse.rememberRenderer(config)
  assert(threadModule.newThread("a.lua") == thread)
  assert(windowReuse.findObstacle(config) == nil)
  thread.running = true
  assert(assert(windowReuse.findObstacle(config)):find("thread", 1, true))
  thread.running = false
end

local function testAGameWhoseRendererSettingChangedCannotStartOver()
  windowReuse.rememberRenderer({renderer = "metal"})
  assert(assert(windowReuse.findObstacle({renderer = "opengl"})):find("renderer", 1, true))
end

testAGameWhoseThreadStillRunsCannotStartOver()
testAGameWhoseRendererSettingChangedCannotStartOver()
