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

-- The game writes files back into its own checkout by way of its source directory, and love's source
-- here is the runtime folder, which holds none of the game's files.
local function testTheGameAskingForItsSourceGetsTheCheckout()
  local filesystem = {getSource = function()
    return "/tools/panelAttackControlRuntime"
  end}
  hooks.redirectSource(filesystem, "/checkouts/panel-attack")

  assert(filesystem.getSource() == "/checkouts/panel-attack")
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
local function testLostFocusReachesTheGameAsFocused()
  local calls, record = recorder()
  local focus = hooks.wrapFocus(record("focus"))

  focus(false)

  assert(calls[1][1] == true)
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

-- A game whose CPU seat ignores the menu's saved choice while a script drives, with its own check
---@param gameCheck boolean
local function cpuSeat(gameCheck)
  return {host = {scriptIsDriving = function()
    return gameCheck
  end}}
end

---@param module table
---@return fun(name: string): table
local function loaderOf(module)
  return function(name)
    assert(name == "client.src.debug.CpuProvider")
    return module
  end
end

local function testARunningCommandCountsAsAScriptDrivingTheCpuSeat()
  local seat = cpuSeat(false)
  hooks.shareScriptDriving(loaderOf(seat), function()
    return true
  end)

  assert(seat.host.scriptIsDriving() == true)
end

local function testTheGamesOwnCheckStillCountsBetweenCommands()
  local seat = cpuSeat(true)
  hooks.shareScriptDriving(loaderOf(seat), function()
    return false
  end)

  assert(seat.host.scriptIsDriving() == true)
end

local function testNoScriptDrivesWhenNeitherIsRunning()
  local seat = cpuSeat(false)
  hooks.shareScriptDriving(loaderOf(seat), function()
    return false
  end)

  assert(seat.host.scriptIsDriving() == false)
end

local function testAGameWithoutACpuSeatIsLeftAlone()
  hooks.shareScriptDriving(function(name)
    error("module '" .. name .. "' not found")
  end, function()
    return true
  end)
end


-- the game's guides, Discord and save folder rows open the player's browser or file browser, which no run may do
local function testAGameLinkIsLoggedAndNeverOpened()
  local opened, logged = {}, {}
  local system = {openURL = function(url)
    opened[#opened + 1] = url
  end}
  hooks.blockLinks(system, function(message)
    logged[#logged + 1] = message
  end)
  assert(system.openURL("https://discord.panelattack.com") == true, "the game is told the link opened")
  assert(#opened == 0)
  assert(logged[1]:find("https://discord.panelattack.com", 1, true), logged[1])
end

-- A windowless run plays nothing out loud, whatever master volume the game sets, yet reads back the volume it set
local function testAWindowlessRunPlaysNoSound()
  local volume = 1
  local audio = {setVolume = function(value)
    volume = value
  end, getVolume = function()
    return volume
  end}
  hooks.silenceAudio(audio)
  assert(volume == 0, "silenced at once")
  audio.setVolume(0.8)
  assert(volume == 0, "the game's volume never reaches the speakers")
  assert(audio.getVolume() == 0.8, "the game reads back the volume it set")
end

-- LÖVE opens every controller on the computer when it loads its joystick module, and a game with one open delays the others
local function testAWindowlessGameLeavesTheControllersToOtherGames()
  local settings = {window = {width = 1280}, modules = {joystick = true, keyboard = true}}
  hooks.leaveWindowAndControllersClosed(settings)
  assert(settings.window == false, "no window is opened")
  assert(settings.modules.joystick == false, "LÖVE's joystick module is not loaded")
  assert(settings.modules.keyboard == true, "the other modules are kept")
end

testARunningCommandCountsAsAScriptDrivingTheCpuSeat()
testTheGamesOwnCheckStillCountsBetweenCommands()
testNoScriptDrivesWhenNeitherIsRunning()
testAGameWithoutACpuSeatIsLeftAlone()
testTheGameNamingAnIdentityGetsTheRunsIdentity()
testTheGameAskingForItsSourceGetsTheCheckout()
testUpdateRunsTheScriptBeforeTheGame()
testUpdateRunsTheScriptWhenTheMainFileHasNoUpdate()
testLostFocusReachesTheGameAsFocused()
testLoadRunsBeforeTheGameLoadsAndAfterIt()
testACrashEndsTheProcessWithAFailureStatus()
testACrashIsLoggedAsAFailureTheToolReads()
testTheGameHandlerStillWritesItsCrashLog()
testACrashNeverOpensAUrl()
testAGameHandlerThatErrorsStillEndsTheProcess()
testAGameLinkIsLoggedAndNeverOpened()
testAWindowlessRunPlaysNoSound()
testAWindowlessGameLeavesTheControllersToOtherGames()
