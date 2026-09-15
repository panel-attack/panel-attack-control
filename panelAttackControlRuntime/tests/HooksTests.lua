local hooks = require("tools.panelAttackControlRuntime.hooks")

local function recorder()
  local calls = {}
  local function record(name)
    return function(...)
      calls[#calls + 1] = {name = name, ...}
    end
  end

  return calls, record
end

-- conf.lua hard codes the player's profile, and whatever it names has to become the run's identity
local function testTheGameNamingAnIdentityGetsTheRunsIdentity()
  local calls, record = recorder()
  local filesystem = {setIdentity = record("setIdentity")}
  hooks.redirectIdentity(filesystem, "panel-attack-testing-x")

  filesystem.setIdentity("Panel Attack", true)

  assert(#calls == 1)
  assert(calls[1][1] == "panel-attack-testing-x")
  assert(calls[1][2] == true)
end

local function testUpdateRunsTheScriptBeforeTheGame()
  local calls, record = recorder()
  local update = hooks.wrapUpdate(record("game"), record("script"))

  update(0.016)

  assert(#calls == 2)
  assert(calls[1].name == "script")
  assert(calls[2].name == "game" and calls[2][1] == 0.016)
end

local function testUpdateRunsTheScriptWhenTheMainFileHasNoUpdate()
  local calls, record = recorder()
  local update = hooks.wrapUpdate(nil, record("script"))

  update(0.016)

  assert(#calls == 1 and calls[1].name == "script")
end

-- the game pauses a match on lost focus, and nobody at the keyboard is going to click back in
local function testARunningScriptKeepsFocus()
  local calls, record = recorder()
  local focus = hooks.wrapFocus(record("focus"), function() return true end)

  focus(false)

  assert(calls[1][1] == true)
end

local function testFocusIsPassedOnWithoutAScript()
  local calls, record = recorder()
  local focus = hooks.wrapFocus(record("focus"), function() return false end)

  focus(false)

  assert(calls[1][1] == false)
end

local function testLoadRunsBeforeTheGameLoadsAndAfterIt()
  local calls, record = recorder()
  local load = hooks.wrapLoad(record("game"), record("before"), record("after"))

  load({"StackTests"}, {"raw"})

  assert(#calls == 3)
  assert(calls[1].name == "before")
  assert(calls[2].name == "game" and calls[2][1][1] == "StackTests" and calls[2][2][1] == "raw")
  assert(calls[3].name == "after")
end

local function crashOptions()
  local seen = {logs = {}, urls = {}, errors = {}}
  seen.options = {
    log = function(message)
      seen.logs[#seen.logs + 1] = message
    end,
    exit = function(status)
      seen.status = status
    end,
    system = {openURL = function(url)
      seen.urls[#seen.urls + 1] = url
    end},
    stderr = {write = function(_, text)
      seen.errors[#seen.errors + 1] = text
    end},
  }

  return seen
end

-- love's own handler waits on the window for a person, which looks the same as a run still working
local function testACrashEndsTheProcessWithAFailureStatus()
  local seen = crashOptions()
  hooks.wrapCrash(nil, seen.options)("boom")

  assert(seen.status == 1)
end

local function testACrashIsLoggedAsAFailureTheToolReads()
  local seen = crashOptions()
  hooks.wrapCrash(nil, seen.options)("boom")

  assert(seen.logs[1]:find("^FAILED crashed: boom"), seen.logs[1])
end

local function testTheGameHandlerStillWritesItsCrashLog()
  local seen = crashOptions()
  local handled
  hooks.wrapCrash(function(message)
    handled = message
    return function() end
  end, seen.options)("boom")

  assert(handled == "boom")
end

-- testLauncher's handler opens the crash log in a file browser, which an unattended run must not do
local function testACrashNeverOpensAUrl()
  local seen = crashOptions()
  hooks.wrapCrash(function()
    seen.options.system.openURL("file:///test-crash.log")
  end, seen.options)("boom")

  assert(#seen.urls == 0)
end

local function testAGameHandlerThatErrorsStillEndsTheProcess()
  local seen = crashOptions()
  hooks.wrapCrash(function()
    error("handler boom")
  end, seen.options)("boom")

  assert(seen.status == 1)
end

testTheGameNamingAnIdentityGetsTheRunsIdentity()
testUpdateRunsTheScriptBeforeTheGame()
testUpdateRunsTheScriptWhenTheMainFileHasNoUpdate()
testARunningScriptKeepsFocus()
testFocusIsPassedOnWithoutAScript()
testLoadRunsBeforeTheGameLoadsAndAfterIt()
testACrashEndsTheProcessWithAFailureStatus()
testACrashIsLoggedAsAFailureTheToolReads()
testTheGameHandlerStillWritesItsCrashLog()
testACrashNeverOpensAUrl()
testAGameHandlerThatErrorsStillEndsTheProcess()
