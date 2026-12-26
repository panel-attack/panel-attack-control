local ScriptRunner = require("tools.panelAttackControlRuntime.ScriptRunner")

-- What the script that ended reported
---@return {status: integer, frames: integer, message: string?}
local function getResult()
  return assert(ScriptRunner.result, "the script has not ended")
end

-- Why the script that ended failed
---@return string
local function getFailure()
  return assert(ScriptRunner.failure, "the script did not fail")
end

-- collects what the runner would have sent to love and what it was told about the game,
-- so a test can drive a script without a window, a scene stack or an event queue
local function fakeHost(scene)
  local host = {
    events = {},
    logs = {},
    scene = scene or "MainMenuScene",
  }
  host.pushEvent = function(...)
    host.events[#host.events + 1] = {...}
  end
  host.getSceneName = function()
    return host.scene
  end
  host.log = function(message)
    host.logs[#host.logs + 1] = message
  end
  host.hasMatchEnded = function()
    return host.ended == true
  end
  host.getSelectedEntryLabel = function()
    return host.menu and host.menu[host.selected or 1]
  end
  host.getState = function()
    return host.gameState or {scene = host.scene}
  end
  host.pad = {name = "fake pad"}
  -- which raw button the player's own configuration binds an action to, which is not the same as
  -- the button love's gamepad mapping calls it
  host.findActionButton = function(keyName)
    local bound = {Swap1 = 2, Start = 7}
    if not bound[keyName] then
      return nil, nil
    end

    return host.pad, bound[keyName]
  end
  -- the keyboard key the player's own configuration binds an action to
  host.findActionKey = function(keyName)
    return (host.boundKeys or {Swap1 = "z", Swap2 = "x"})[keyName]
  end
  host.findPadButton = function(gamepadButton)
    -- a real pad resolves the gamepad name to the raw button index the events carry
    local indices = {a = 1, b = 2, start = 7, dpup = 12}
    if not indices[gamepadButton] then
      return nil, nil
    end

    return host.pad, indices[gamepadButton]
  end

  return host
end

-- runs the runner for at most maxFrames, stopping as soon as the script finished
---@param maxFrames integer
---@return integer frames how many frames were actually run
local function runFrames(maxFrames)
  for frame = 1, maxFrames do
    if not ScriptRunner.isRunning() then
      return frame - 1
    end
    ScriptRunner.update()
  end

  return maxFrames
end

local function testAScriptThatDoesNothingFinishesImmediately()
  ScriptRunner.start(function() end, fakeHost())

  assert(ScriptRunner.isRunning() == true)
  ScriptRunner.update()
  assert(ScriptRunner.isRunning() == false)
  assert(ScriptRunner.failure == nil)
end

local function testWaitSuspendsForTheRequestedNumberOfFrames()
  local resumed = 0
  ScriptRunner.start(function(bot)
    bot:wait(5)
    resumed = resumed + 1
  end, fakeHost())

  runFrames(20)
  assert(resumed == 1)
  -- the frame that starts the script plus five waited frames
  assert(ScriptRunner.frame == 6)
end

local function testPressSendsAKeypressedThenAKeyreleased()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:press("return", 3)
  end, host)

  runFrames(20)
  assert(#host.events == 2)
  assert(host.events[1][1] == "keypressed")
  assert(host.events[1][2] == "return")
  -- The game's love.keypressed handler ignores events without a scancode.
  assert(host.events[1][3] == "return")
  assert(host.events[2][1] == "keyreleased")
  assert(host.events[2][2] == "return")
end

local function testPressHoldsTheKeyForTheRequestedFrames()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:press("z", 4)
  end, host)

  -- the press lands on the first frame and the release four frames later
  ScriptRunner.update()
  assert(#host.events == 1)
  runFrames(3)
  assert(#host.events == 1)
  ScriptRunner.update()
  assert(#host.events == 2)
end

local function testWaitForSceneReturnsOnceTheSceneIsOnTop()
  local host = fakeHost("MainMenuScene")
  local arrived = false
  ScriptRunner.start(function(bot)
    bot:waitForScene("MatchSetupScene", 600)
    arrived = true
  end, host)

  runFrames(10)
  assert(arrived == false)
  host.scene = "MatchSetupScene"
  runFrames(3)
  assert(arrived == true)
end

local function testWaitForSceneFailsTheScriptWhenItNeverArrives()
  local host = fakeHost("MainMenuScene")
  ScriptRunner.start(function(bot)
    bot:waitForScene("MatchSetupScene", 5)
  end, host)

  runFrames(30)
  assert(ScriptRunner.isRunning() == false)
  assert(ScriptRunner.failure ~= nil)
  assert(string.find(ScriptRunner.failure, "MatchSetupScene", 1, true) ~= nil)
end

local function testWaitForMatchEndReturnsOnceTheMatchIsOver()
  local host = fakeHost("VsSelfGameScene")
  local over = false
  ScriptRunner.start(function(bot)
    bot:waitForMatchEnd(600)
    over = true
  end, host)

  runFrames(10)
  assert(over == false)
  host.ended = true
  runFrames(3)
  assert(over == true)
end

local function testWaitForMatchEndFailsWhenTheMatchNeverEnds()
  local host = fakeHost("VsSelfGameScene")
  ScriptRunner.start(function(bot)
    bot:waitForMatchEnd(5)
  end, host)

  runFrames(30)
  assert(ScriptRunner.isRunning() == false)
  assert(string.find(ScriptRunner.failure, "match", 1, true) ~= nil)
end

local function testTheScriptCanAskWhetherTheMatchEnded()
  local host = fakeHost("VsSelfGameScene")
  local seenWhileRunning, seenAfter
  ScriptRunner.start(function(bot)
    seenWhileRunning = bot:hasMatchEnded()
    bot:wait(2)
    seenAfter = bot:hasMatchEnded()
  end, host)

  ScriptRunner.update()
  host.ended = true
  runFrames(5)
  assert(seenWhileRunning == false)
  assert(seenAfter == true)
end

local function testNavigateToStopsOnTheNamedEntry()
  local host = fakeHost("LobbyScene")
  host.menu = {"alice", "JamBoxTest2", "carol"}
  host.selected = 1
  -- moving down is what the game does with the key, mirrored here so the bot drives a real list
  host.pushEvent = function(...)
    local event = {...}
    if event[1] == "keypressed" and event[2] == "down" then
      host.selected = math.min(#host.menu, host.selected + 1)
    end
  end

  local found
  ScriptRunner.start(function(bot)
    found = bot:selectEntry("JamBoxTest2", {maxSteps = 10})
  end, host)

  runFrames(200)
  assert(found == true)
  assert(host.selected == 2)
end

local function testNavigateToGivesUpAfterTheStepLimit()
  local host = fakeHost("LobbyScene")
  host.menu = {"alice"}
  host.selected = 1

  local found
  ScriptRunner.start(function(bot)
    found = bot:selectEntry("nobody", {maxSteps = 3})
  end, host)

  runFrames(200)
  assert(found == false)
end

local function testNavigateToLeavesTheLastCheckedEntryHighlightedWhenItGivesUp()
  local host = fakeHost("Lobby")
  host.menu = {"alice", "bob", "carol", "dave"}
  host.selected = 1
  host.pushEvent = function(...)
    local event = {...}
    if event[1] == "keypressed" and event[2] == "down" then
      host.selected = math.min(#host.menu, host.selected + 1)
    end
  end

  local found
  ScriptRunner.start(function(bot)
    found = bot:selectEntry("dave", {maxSteps = 2})
  end, host)

  runFrames(200)
  assert(found == false)
  assert(host.selected == 3, "the highlight moved past the last entry checked to " .. host.menu[host.selected])
end

local function testPadPressSendsJoystickEventsWithTheResolvedButtonIndex()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:pressPadButton("a", 3)
  end, host)

  runFrames(20)
  assert(#host.events == 2)
  assert(host.events[1][1] == "joystickpressed")
  assert(host.events[1][2] == host.pad)
  assert(host.events[1][3] == 1)
  assert(host.events[2][1] == "joystickreleased")
  assert(host.events[2][3] == 1)
end

local function testPadPressFailsLoudlyWhenNoPadMapsTheButton()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:pressPadButton("nonsense", 2)
  end, host)

  runFrames(10)
  assert(ScriptRunner.isRunning() == false)
  assert(string.find(ScriptRunner.failure, "nonsense", 1, true) ~= nil)
end

local function testTheScriptCanReadTheGameState()
  local host = fakeHost("MatchSetupScene")
  host.gameState = {scene = "MatchSetupScene", wantsReady = true, hasDevice = false, overlayActive = true}

  local seen, summary
  ScriptRunner.start(function(bot)
    seen = bot:getState()
    summary = bot:summarizeState()
  end, host)

  runFrames(5)
  assert(seen.wantsReady == true)
  assert(seen.overlayActive == true)
  -- the summary is what gets logged, so every field has to survive into it
  assert(string.find(summary, "scene=MatchSetupScene", 1, true) ~= nil)
  assert(string.find(summary, "wantsReady=true", 1, true) ~= nil)
  assert(string.find(summary, "hasDevice=false", 1, true) ~= nil)
  assert(string.find(summary, "overlayActive=true", 1, true) ~= nil)
end

local function testTheStateReportsWhereTheCursorIsSitting()
  local host = fakeHost("MatchSetupScene")
  -- what the cursor is on decides whether a press readies up or walks out of the room
  host.gameState = {scene = "MatchSetupScene", cursorX = 9, cursorY = 6, cursorElement = "leaveButton"}

  local summary
  ScriptRunner.start(function(bot)
    summary = bot:summarizeState()
  end, host)

  runFrames(5)
  assert(string.find(summary, "cursorElement=leaveButton", 1, true) ~= nil)
  assert(string.find(summary, "cursorX=9", 1, true) ~= nil)
  assert(string.find(summary, "cursorY=6", 1, true) ~= nil)
end

local function testAScriptThatErrorsStopsAndKeepsTheMessage()
  ScriptRunner.start(function()
    error("boom")
  end, fakeHost())

  runFrames(5)
  assert(ScriptRunner.isRunning() == false)
  assert(string.find(ScriptRunner.failure, "boom", 1, true) ~= nil)
end

local function testUpdateIsHarmlessWhenNoScriptIsLoaded()
  ScriptRunner.stop()

  assert(ScriptRunner.isRunning() == false)
  ScriptRunner.update()
  assert(ScriptRunner.isRunning() == false)
end

local function testTheScriptCanReadTheCurrentSceneAndLog()
  local host = fakeHost("LobbyScene")
  local seen
  ScriptRunner.start(function(bot)
    seen = bot:getSceneName()
    bot:log("at " .. seen)
  end, host)

  runFrames(5)
  assert(seen == "LobbyScene")
  assert(host.logs[1] == "at LobbyScene")
end

-- a script's own files go in its results folder, which is where its log is
local function testResultsPathIsBesideTheLog()
  local inFolder, withoutJob
  ScriptRunner.start(function(bot)
    ScriptRunner.logPath = "/j/1/command.log"
    inFolder = bot:getResultsPath("games.json")
    ScriptRunner.logPath = nil
    withoutJob = bot:getResultsPath("games.json")
  end, fakeHost())

  runFrames(2)
  assert(inFolder == "/j/1/games.json", tostring(inFolder))
  assert(withoutJob == nil, tostring(withoutJob))
end

-- the game stays open for the next script, so quitting ends the script rather than the process
local function testQuitEndsTheScriptAndLeavesTheGameOpen()
  local host = fakeHost()
  local after = false
  ScriptRunner.start(function(bot)
    bot:quit()
    after = true
  end, host)

  runFrames(5)
  assert(#host.events == 0)
  assert(after == false)
  assert(ScriptRunner.isRunning() == false)
  assert(getResult().status == 0)
end

-- the tool reports a passed script on its own line, so the log holds only what the script said
local function testAScriptThatPassesAddsNothingToItsLog()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:log("checked")
    bot:quit()
  end, host)

  runFrames(5)
  assert(#host.logs == 1 and host.logs[1] == "checked", table.concat(host.logs, " | "))
end

-- a timeout is the game not doing what the command expected, so the reason reads without the runner's file and line
local function testAWaitThatTimesOutFailsWithOnlyTheReason()
  ScriptRunner.start(function(bot)
    bot:waitForScene("PuzzleMenuScene", 2)
  end, fakeHost("MainMenuScene"))

  runFrames(10)
  assert(getFailure():find("^timed out after 2 frames waiting for scene PuzzleMenuScene"), getFailure())
end

local function testAMissingControllerFailsWithOnlyTheReason()
  ScriptRunner.start(function(bot)
    bot:pressPadAction("Raise1")
  end, fakeHost())

  runFrames(10)
  assert(getFailure():find("^no controller configuration binds Raise1"), getFailure())
end

local function testAScriptThatReturnsReportsSuccess()
  ScriptRunner.start(function(bot)
    bot:wait(2)
  end, fakeHost())

  runFrames(10)
  assert(getResult().status == 0)
  assert(getResult().frames == 3, getResult().frames)
end

local function testAScriptThatErrorsReportsFailure()
  ScriptRunner.start(function()
    error("boom")
  end, fakeHost())

  runFrames(5)
  assert(getResult().status == 1)
  assert(tostring(getResult().message):find("boom", 1, true))
end

-- the next script starts from a clean slate, which a key the last one left down would not be
local function testAKeyLeftDownIsReleasedAfterTheScript()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:sendKeyDown("z")
  end, host)

  runFrames(5)
  ScriptRunner.releaseHeld()
  assert(#host.events == 2)
  assert(host.events[2][1] == "keyreleased" and host.events[2][2] == "z")
end

local function testAKeyLetUpIsNotReleasedAgain()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:sendKeyDown("z")
    bot:sendKeyUp("z")
  end, host)

  runFrames(5)
  ScriptRunner.releaseHeld()
  assert(#host.events == 2)
end

local function testAPressCutOffMidHoldIsReleased()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:press("x", 60)
  end, host)

  runFrames(3)
  ScriptRunner.stop()
  ScriptRunner.releaseHeld()
  assert(host.events[#host.events][1] == "keyreleased" and host.events[#host.events][2] == "x")
end

local function testTapSelectPressesTheKeyTheKeyboardBindsToSwap1()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:tapSelect(1)
  end, host)

  runFrames(10)
  assert(host.events[1][1] == "keypressed" and host.events[1][2] == "z", tostring(host.events[1][2]))
  assert(host.events[2][1] == "keyreleased" and host.events[2][2] == "z")
end

local function testTapBackPressesTheKeyTheKeyboardBindsToSwap2()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:tapBack(1)
  end, host)

  runFrames(10)
  assert(host.events[1][1] == "keypressed" and host.events[1][2] == "x", tostring(host.events[1][2]))
end

-- the keys the game's any-player source reads for select and back while no keyboard binds them
local function testSelectAndBackFallBackToReturnAndEscapeWhenNoKeyboardBindsThem()
  local host = fakeHost()
  host.boundKeys = {}
  ScriptRunner.start(function(bot)
    bot:tapSelect(1)
    bot:tapBack(1)
  end, host)

  runFrames(20)
  assert(host.events[1][2] == "return", tostring(host.events[1][2]))
  assert(host.events[3][2] == "escape", tostring(host.events[3][2]))
end

local function testAPadButtonLeftDownIsReleased()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:sendPadDown("Swap1")
  end, host)

  runFrames(5)
  ScriptRunner.releaseHeld()
  assert(host.events[2][1] == "joystickreleased" and host.events[2][2] == host.pad and host.events[2][3] == 2)
end

local function testWaitForStateReturnsOnceThePredicateHolds()
  local host = fakeHost("MatchSetupScene")
  host.gameState = {scene = "MatchSetupScene", wantsReady = false}

  local ready
  ScriptRunner.start(function(bot)
    ready = bot:waitForState(function(state)
      return state.wantsReady == true
    end, 600)
  end, host)

  runFrames(10)
  assert(ready == nil)
  host.gameState = {scene = "MatchSetupScene", wantsReady = true}
  runFrames(5)
  assert(ready == true)
end

local function testWaitForStateGivesUpAfterTheTimeout()
  local host = fakeHost("MatchSetupScene")
  host.gameState = {scene = "MatchSetupScene", wantsReady = false}

  local ready
  ScriptRunner.start(function(bot)
    ready = bot:waitForState(function(state)
      return state.wantsReady == true
    end, 5)
  end, host)

  runFrames(20)
  assert(ready == false)
  -- a state that never arrives is not fatal the way a scene that never arrives is, because the
  -- script is expected to log what it saw and try something else
  assert(ScriptRunner.failure == nil)
end

local function testRepeatUntilStopsAsSoonAsThePredicateHolds()
  local host = fakeHost("MatchSetupScene")
  host.gameState = {scene = "MatchSetupScene", wantsReady = false}

  local attempts = 0
  local succeeded
  ScriptRunner.start(function(bot)
    succeeded = bot:repeatUntil(function()
      attempts = attempts + 1
      if attempts == 3 then
        host.gameState = {scene = "MatchSetupScene", wantsReady = true}
      end
    end, function(state)
      return state.wantsReady == true
    end, 10, 1)
  end, host)

  runFrames(100)
  assert(attempts == 3)
  assert(succeeded == true)
end

local function testRepeatUntilGivesUpAfterTheAttemptLimit()
  local host = fakeHost("MatchSetupScene")
  host.gameState = {scene = "MatchSetupScene", wantsReady = false}

  local attempts = 0
  local succeeded
  ScriptRunner.start(function(bot)
    succeeded = bot:repeatUntil(function()
      attempts = attempts + 1
    end, function(state)
      return state.wantsReady == true
    end, 4, 1)
  end, host)

  runFrames(100)
  assert(attempts == 4)
  assert(succeeded == false)
end

local function testPadActionPressesTheButtonTheConfigurationBindsTheActionTo()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:pressPadAction("Swap1", 3)
  end, host)

  runFrames(20)
  assert(#host.events == 2)
  assert(host.events[1][1] == "joystickpressed")
  assert(host.events[1][2] == host.pad)
  -- the gamepad mapping calls this button a, but the saved configuration swapped it, and the game
  -- only ever looks at the configuration
  assert(host.events[1][3] == 2)
  assert(host.events[2][1] == "joystickreleased")
  assert(host.events[2][3] == 2)
end

local function testPadActionFailsLoudlyWhenNothingBindsTheAction()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:pressPadAction("Raise1")
  end, host)

  runFrames(5)
  assert(ScriptRunner.isRunning() == false)
  assert(string.find(ScriptRunner.failure, "Raise1", 1, true) ~= nil)
end

local function testAWatcherRunsOncePerFrameWhileTheScriptIsRunning()
  local host = fakeHost()
  local frames = 0
  ScriptRunner.start(function(bot)
    bot:watch(function()
      frames = frames + 1
    end)
    bot:wait(4)
  end, host)

  runFrames(20)
  -- the watcher is registered partway through the first frame and runs at the top of every frame
  -- after it, which is the four frames the script spends waiting
  assert(frames == 4)
end

local function testWatchersStopWhenTheScriptDoes()
  local host = fakeHost()
  local frames = 0
  ScriptRunner.start(function(bot)
    bot:watch(function()
      frames = frames + 1
    end)
  end, host)

  runFrames(20)
  local afterTheScriptFinished = frames
  ScriptRunner.update()
  assert(frames == afterTheScriptFinished)
end

local function testABrokenWatcherIsDroppedRatherThanKillingTheRun()
  -- a watcher exists to measure the run, so it must never be the reason the run ends
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:watch(function()
      error("watcher boom")
    end)
    bot:wait(4)
  end, host)

  runFrames(20)
  assert(ScriptRunner.failure == nil)
  assert(#host.logs == 1, table.concat(host.logs, " | "))
  assert(string.find(host.logs[1], "watcher boom", 1, true) ~= nil)
end

local function testWatchersAreClearedWhenANewScriptStarts()
  local host = fakeHost()
  local frames = 0
  ScriptRunner.start(function(bot)
    bot:watch(function()
      frames = frames + 1
    end)
    bot:wait(60)
  end, host)

  runFrames(3)
  ScriptRunner.start(function(bot)
    bot:wait(5)
  end, host)
  local before = frames
  runFrames(5)
  assert(frames == before)
end

local function testWaitForChangeReturnsOnceTheValueMoves()
  local host = fakeHost("GameBaseScene")
  host.gameState = {scene = "GameBaseScene", matchClock = 100}

  local moved
  ScriptRunner.start(function(bot)
    moved = bot:waitForChange(function(state)
      return state.matchClock
    end, 600)
  end, host)

  runFrames(10)
  assert(moved == nil)
  host.gameState = {scene = "GameBaseScene", matchClock = 101}
  runFrames(5)
  assert(moved == true)
end

local function testWaitForChangeReportsAStalledValue()
  -- A stalled match can keep rendering while its simulation clock stays unchanged.
  local host = fakeHost("GameBaseScene")
  host.gameState = {scene = "GameBaseScene", matchClock = 100}

  local moved
  ScriptRunner.start(function(bot)
    moved = bot:waitForChange(function(state)
      return state.matchClock
    end, 5)
  end, host)

  runFrames(20)
  assert(moved == false)
  assert(ScriptRunner.failure == nil)
end

local function testWaitForChangeTreatsAMissingValueAsStalled()
  local host = fakeHost("LobbyScene")
  host.gameState = {scene = "LobbyScene"}

  local moved
  ScriptRunner.start(function(bot)
    moved = bot:waitForChange(function(state)
      return state.matchClock
    end, 5)
  end, host)

  runFrames(20)
  assert(moved == false)
end

-- a menu row that changes a setting reads it with get, and has no control child holding the value
local function testEntryValueReadsASettingRowsSetting()
  local row = {children = {{}, {}}, get = function() return "fixed" end}
  assert(ScriptRunner.getEntryValue(row) == "fixed")
end

-- an older entry keeps its value on the control beside its label
local function testEntryValueReadsAnOlderEntrysControl()
  local entry = {children = {{value = 3}, {text = "op_vol"}}}
  assert(ScriptRunner.getEntryValue(entry) == 3)
end

-- a name field only sees typed text, never key presses
local function testTypeSendsOneTextInputPerCharacter()
  local host = fakeHost("SetNameMenuScene")
  ScriptRunner.start(function(bot)
    bot:enterText("JB 2")
  end, host)

  runFrames(20)
  assert(#host.events == 4, #host.events)
  assert(host.events[1][1] == "textinput" and host.events[1][2] == "J")
  assert(host.events[3][2] == " ")
  assert(host.events[4][2] == "2")
end

-- a device is only claimed by a key held for a quarter of a second, which a tap never is
local function testHoldKeepsTheKeyDownForTheSeconds()
  local host = fakeHost("MatchSetupScene")
  ScriptRunner.start(function(bot)
    bot:hold("j", 0.5)
  end, host)

  runFrames(30)
  assert(#host.events == 1)
  runFrames(2)
  assert(#host.events == 2 and host.events[2][1] == "keyreleased" and host.events[2][2] == "j")
end

local function menuHost(entries)
  local host = fakeHost("OptionsMenuScene")
  host.menu = entries
  host.selected = 1
  host.pushEvent = function(...)
    local event = {...}
    if event[1] == "keypressed" and event[2] == "down" then
      host.selected = host.selected % #host.menu + 1
    end
  end

  return host
end

-- "back" is contained in more entries than the one that goes back
local function testSelectEntryCanInsistOnTheWholeLabel()
  local host = menuHost({"op_backgrounds", "back"})
  local found
  ScriptRunner.start(function(bot)
    found = bot:selectEntry("back", {exact = true})
  end, host)

  runFrames(200)
  assert(found == true)
  assert(host.selected == 2)
end

local function testSelectEntryMatchesPartOfTheLabelByDefault()
  local host = menuHost({"mm_1_endless", "mm_1_vs"})
  local found
  ScriptRunner.start(function(bot)
    found = bot:selectEntry("vs")
  end, host)

  runFrames(200)
  assert(found == true and host.selected == 2)
end

-- a pause menu without the entry would otherwise be walked round and round until the step limit
local function testSelectEntryGivesUpAfterOneLapOfTheMenu()
  local host = menuHost({"continue", "restart", "back"})
  host.getSelectedEntryIndex = function()
    return host.selected
  end
  local downPresses = 0
  local pushEvent = host.pushEvent
  host.pushEvent = function(...)
    local event = {...}
    if event[1] == "keypressed" and event[2] == "down" then
      downPresses = downPresses + 1
    end
    pushEvent(...)
  end
  local found
  ScriptRunner.start(function(bot)
    found = bot:selectEntry("leave", {exact = true})
  end, host)

  runFrames(400)
  assert(found == false)
  assert(downPresses == 3, "one lap of 3 entries is 3 presses, got " .. downPresses)
  assert(host.selected == 1, "the walk ends on the entry it started on")
end

local function testEntryValueReadsTheHighlightedControl()
  local host = fakeHost("OptionsMenuScene")
  host.getSelectedEntryValue = function()
    return 75
  end
  local value
  ScriptRunner.start(function(bot)
    value = bot:getSelectedEntryValue()
  end, host)

  runFrames(5)
  assert(value == 75)
end

local function testConfigReadsTheLiveSetting()
  local host = fakeHost()
  host.getConfig = function(key)
    return ({name = "JamBoxTest"})[key]
  end
  local name
  ScriptRunner.start(function(bot)
    name = bot:getConfig("name")
  end, host)

  runFrames(5)
  assert(name == "JamBoxTest")
end

local function label(text)
  return {text = text}
end

-- a control entry is {control, label}, so the first text found would be the control's value
local function testAnEntryIsNamedByItsLabelNotItsControl()
  local stepper = {value = "EN", children = {label("English")}}
  assert(ScriptRunner.getEntryLabel({children = {stepper, label("op_language")}}) == "op_language")
end

local function testAButtonEntryIsNamedByItsButton()
  local button = {label = label("mm_options"), children = {}}
  assert(ScriptRunner.getEntryLabel({textButton = button, children = {button}}) == "mm_options")
end

local function testAnEntryValueIsItsControlsValue()
  local slider = {value = 40}
  assert(ScriptRunner.getEntryValue({children = {slider, label("op_vol")}}) == 40)
  assert(ScriptRunner.getEntryValue({children = {label("back")}}) == nil)
end

-- the input configuration menu builds its slider entry label first, control second
local function testAnEntryValueIsFoundAfterItsLabel()
  local slider = {value = 2}
  assert(ScriptRunner.getEntryValue({children = {label("configuration"), slider}}) == 2)
end

-- a toggle that is off still has a value, which is false rather than missing
local function testAnEntryValueCanBeFalse()
  assert(ScriptRunner.getEntryValue({children = {{value = false}, label("op_fps")}}) == false)
end

-- the options menu keeps one menu per page and only the active one takes input
local function testTheActiveMenuOfAnOptionsPageIsThatPage()
  local audio = {selectedIndex = 1}
  assert(ScriptRunner.getActiveMenu({menus = {baseMenu = {}, audioMenu = audio}, activeMenuName = "audioMenu"}) == audio)
end

local function testTheSoundTestMenuIsTheActiveMenu()
  local menu = {selectedIndex = 1}
  assert(ScriptRunner.getActiveMenu({soundTestMenu = menu}) == menu)
end

local function testASubMenuWinsOverTheMenuBelowIt()
  local sub = {selectedIndex = 1}
  assert(ScriptRunner.getActiveMenu({menu = {selectedIndex = 1}, playerSubMenu = sub}) == sub)
end

-- the card of a player's challenges covers the lobby's tabs while it shows
local function testTheOpenChallengesWinOverTheLobbysTab()
  local tabRows, modes = {selectedIndex = 1}, {selectedIndex = 1}
  local isShowing = true
  local lobby = {page = {menu = tabRows}, playersTab = {challengeOverlay = {menu = modes}, hasChallengesShowing = function()
    return isShowing
  end}}
  assert(ScriptRunner.getActiveMenu(lobby) == modes)
  isShowing = false
  assert(ScriptRunner.getActiveMenu(lobby) == tabRows)
end

-- the main menu's list of rows sits inside its menu screen, which also holds the top bar and preview
local function testAMenuScreensListIsTheActiveMenu()
  local list = {selectedIndex = 1}
  assert(ScriptRunner.getActiveMenu({menuScreen = {listWithPreview = {menu = list}}}) == list)
end

-- a menu screen of one column holds its rows itself
local function testAOneColumnMenuScreensRowsAreTheActiveMenu()
  local rows = {selectedIndex = 1}
  assert(ScriptRunner.getActiveMenu({menuScreen = {menu = rows}}) == rows)
end

-- a scene showing a page of rows, such as a menu on a scene of its own, takes input in the page's rows
local function testAPagesRowsAreTheActiveMenu()
  local rows = {selectedIndex = 1}
  assert(ScriptRunner.getActiveMenu({page = {menu = rows}}) == rows)
end

-- the puzzle sets a player opened are menus on scenes of their own above the puzzle menu, one per set
local function testThePuzzleDepthCountsTheMenusAboveThePuzzleMenu()
  local puzzles = {name = "PuzzleMenuScene", page = {}, getOwner = function(self) return self end}
  local classic = {name = "MenuScene", owner = puzzles, page = {}, getOwner = function(self) return self.owner end}
  local stack = {scenes = {{name = "MainMenuScene"}, puzzles, classic}}
  assert(ScriptRunner.getPuzzleDepth(puzzles, stack) == 0, "the puzzle menu's own page is its list of sets")
  assert(ScriptRunner.getPuzzleDepth(classic, stack) == 1, "a set opened from the list is one deep, read "
         .. tostring(ScriptRunner.getPuzzleDepth(classic, stack)))
  assert(ScriptRunner.getPuzzleDepth({name = "MenuScene", page = {}, getOwner = function(self) return self end}, stack) == nil,
         "another menu has no puzzle depth")
end

-- a menu row draws its texts with a layout, which keeps the localization key of each
local function testAMenuRowIsNamedByItsTitle()
  local layout = {keys = {title = "menu_settings", subtitle = "menu_settings_sub"}}
  assert(ScriptRunner.getEntryLabel({layout = layout, children = {}}) == "menu_settings")
end

-- the pause menu is built with the game scene but only takes input while it is shown
local function testAShownPauseMenuIsTheActiveMenu()
  local pause = {selectedIndex = 1, isVisible = true}
  assert(ScriptRunner.getActiveMenu({pauseMenu = pause}) == pause)
  pause.isVisible = false
  assert(ScriptRunner.getActiveMenu({pauseMenu = pause}) == nil)
  pause.isVisible = true
  assert(ScriptRunner.getActiveMenu({pauseMenu = pause, pauseScreen = {isVisible = false}}) == nil)
  assert(ScriptRunner.getActiveMenu({pauseMenu = pause, pauseScreen = {isVisible = true}}) == pause)
end

local function testTheMatchStateReportsTheResultAndTheStacks()
  local engine = {clock = 400, timeLimit = 7200, winners = {{}}, aborted = false}
  local stack = {engine = {score = 120, chain_counter = 2, stopWatch = 200, game_over_clock = 350, swapCount = 7}}
  local scene = {text = "Game Over", match = {engine = engine, stacks = {stack}, players = {{wins = 3}}}}

  local state = ScriptRunner.getMatchState(scene)
  assert(state.resultText == "Game Over")
  assert(state.score == 120 and state.chains == 2 and state.swaps == 7)
  assert(state.timeLeft == 7000)
  assert(state.toppedOut == true)
  assert(state.winners == 1)
  assert(state.p1Wins == 3)
end

-- a swap over empty rows is not a swap, so a script has to know which row its cursor is on
local function testTheMatchStateReportsTheStackCursor()
  local stack = {engine = {cur_row = 7, cur_col = 3}}
  local scene = {match = {engine = {}, stacks = {stack}, players = {}}}
  local state = ScriptRunner.getMatchState(scene)
  assert(state.cursorRow == 7 and state.cursorColumn == 3)
end

local function testThePuzzleStateSaysWhetherItWasSolved()
  local stack = {engine = {game_over_clock = 0}}
  local scene = {text = "You Win!", match = {engine = {clock = 90, aborted = false, winners = {}}, stacks = {stack}, players = {}}}
  scene.puzzleSetIterator = {}

  assert(ScriptRunner.getMatchState(scene).puzzleSolved == true)
end

-- a replay has no player to read, only the speed it is played back at
local function testAReplayReportsItsPlaybackSpeed()
  local scene = {playbackSpeeds = {-1, 0, 0.5, 1, 2}, playbackSpeedIndex = 5, match = {engine = {}, stacks = {}, players = {}}}
  assert(ScriptRunner.getMatchState(scene).playbackSpeed == 2)
end

local function testTheChallengeStateComesFromTheBattleRoom()
  local state = ScriptRunner.getRoomState({stageIndex = 2, continues = 1, challengeComplete = false, players = {}})
  assert(state.challengeStage == 2 and state.continues == 1 and state.challengeComplete == false)
end

-- a game that saves challenge runs keeps their progress on the run
local function testTheChallengeStateComesFromTheRunWhenTheRoomHasOne()
  local state = ScriptRunner.getRoomState({stageIndex = 3, run = {continues = 4, complete = true}, players = {}})
  assert(state.challengeStage == 3 and state.continues == 4 and state.challengeComplete == true)
end

-- a run that counts its continues from its attempts keeps its own stage too
local function testTheChallengeStateIsCountedByARunThatCountsItsContinues()
  local run = {stageIndex = 5, complete = false, getContinues = function() return 2 end}
  local state = ScriptRunner.getRoomState({run = run, players = {}})
  assert(state.challengeStage == 5 and state.continues == 2 and state.challengeComplete == false)
end

testTypeSendsOneTextInputPerCharacter()
testHoldKeepsTheKeyDownForTheSeconds()
testSelectEntryCanInsistOnTheWholeLabel()
testSelectEntryMatchesPartOfTheLabelByDefault()
testSelectEntryGivesUpAfterOneLapOfTheMenu()
testEntryValueReadsTheHighlightedControl()
testConfigReadsTheLiveSetting()
testAnEntryIsNamedByItsLabelNotItsControl()
testAButtonEntryIsNamedByItsButton()
testAnEntryValueIsItsControlsValue()
testAnEntryValueIsFoundAfterItsLabel()
testAnEntryValueCanBeFalse()
testTheActiveMenuOfAnOptionsPageIsThatPage()
testTheSoundTestMenuIsTheActiveMenu()
testASubMenuWinsOverTheMenuBelowIt()
testTheOpenChallengesWinOverTheLobbysTab()
testAShownPauseMenuIsTheActiveMenu()
testAMenuScreensListIsTheActiveMenu()
testAOneColumnMenuScreensRowsAreTheActiveMenu()
testAPagesRowsAreTheActiveMenu()
testThePuzzleDepthCountsTheMenusAboveThePuzzleMenu()
testAMenuRowIsNamedByItsTitle()
testTheMatchStateReportsTheResultAndTheStacks()
testTheMatchStateReportsTheStackCursor()
testThePuzzleStateSaysWhetherItWasSolved()
testAReplayReportsItsPlaybackSpeed()
testTheChallengeStateComesFromTheBattleRoom()
testTheChallengeStateComesFromTheRunWhenTheRoomHasOne()
testTheChallengeStateIsCountedByARunThatCountsItsContinues()
testAScriptThatDoesNothingFinishesImmediately()
testWaitSuspendsForTheRequestedNumberOfFrames()
testPressSendsAKeypressedThenAKeyreleased()
testPressHoldsTheKeyForTheRequestedFrames()
local function testQuitWithAStatusReportsIt()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:quit(3)
  end, host)

  runFrames(5)
  assert(#host.events == 0)
  assert(getResult().status == 3)
  assert(host.logs[#host.logs]:find("FAILED", 1, true), host.logs[#host.logs])
end

local function testShotAsksTheHostForAScreenshotAndReturnsWhereItWent()
  local host = fakeHost()
  host.takeShot = function(name)
    host.shotName = name
    return "/evidence/" .. name .. ".png"
  end
  local path
  ScriptRunner.start(function(bot)
    path = bot:takeShot("title")
  end, host)

  runFrames(5)
  assert(host.shotName == "title")
  assert(path == "/evidence/title.png")
end

local function testFailLogsTheReasonAndQuitsWithAFailureStatus()
  local host = fakeHost()
  ScriptRunner.start(function(bot)
    bot:fail("the menu never appeared")
    bot:log("unreachable")
  end, host)

  runFrames(5)
  assert(#host.events == 0)
  assert(getResult().status == 1)
  assert(#host.logs == 1, #host.logs)
  assert(host.logs[1]:find("FAILED", 1, true), host.logs[1])
  assert(host.logs[1]:find("the menu never appeared", 1, true))
end

testWaitForSceneReturnsOnceTheSceneIsOnTop()
testWaitForSceneFailsTheScriptWhenItNeverArrives()
testWaitForMatchEndReturnsOnceTheMatchIsOver()
testWaitForMatchEndFailsWhenTheMatchNeverEnds()
testTheScriptCanAskWhetherTheMatchEnded()
testNavigateToStopsOnTheNamedEntry()
testNavigateToGivesUpAfterTheStepLimit()
testNavigateToLeavesTheLastCheckedEntryHighlightedWhenItGivesUp()
testPadPressSendsJoystickEventsWithTheResolvedButtonIndex()
testPadPressFailsLoudlyWhenNoPadMapsTheButton()
testTheScriptCanReadTheGameState()
testTheStateReportsWhereTheCursorIsSitting()
testAScriptThatErrorsStopsAndKeepsTheMessage()
testUpdateIsHarmlessWhenNoScriptIsLoaded()
testTheScriptCanReadTheCurrentSceneAndLog()
testResultsPathIsBesideTheLog()
testQuitEndsTheScriptAndLeavesTheGameOpen()
testAScriptThatPassesAddsNothingToItsLog()
testAWaitThatTimesOutFailsWithOnlyTheReason()
testAMissingControllerFailsWithOnlyTheReason()
testQuitWithAStatusReportsIt()
testAScriptThatReturnsReportsSuccess()
testAScriptThatErrorsReportsFailure()
testAKeyLeftDownIsReleasedAfterTheScript()
testAKeyLetUpIsNotReleasedAgain()
testAPressCutOffMidHoldIsReleased()
testTapSelectPressesTheKeyTheKeyboardBindsToSwap1()
testTapBackPressesTheKeyTheKeyboardBindsToSwap2()
testSelectAndBackFallBackToReturnAndEscapeWhenNoKeyboardBindsThem()
testAPadButtonLeftDownIsReleased()
testShotAsksTheHostForAScreenshotAndReturnsWhereItWent()
testFailLogsTheReasonAndQuitsWithAFailureStatus()
testWaitForStateReturnsOnceThePredicateHolds()
testWaitForStateGivesUpAfterTheTimeout()
testRepeatUntilStopsAsSoonAsThePredicateHolds()
testRepeatUntilGivesUpAfterTheAttemptLimit()
testPadActionPressesTheButtonTheConfigurationBindsTheActionTo()
testPadActionFailsLoudlyWhenNothingBindsTheAction()
testAWatcherRunsOncePerFrameWhileTheScriptIsRunning()
testWatchersStopWhenTheScriptDoes()
testABrokenWatcherIsDroppedRatherThanKillingTheRun()
testWatchersAreClearedWhenANewScriptStarts()
testWaitForChangeReturnsOnceTheValueMoves()
testWaitForChangeReportsAStalledValue()
testWaitForChangeTreatsAMissingValueAsStalled()
testEntryValueReadsASettingRowsSetting()
testEntryValueReadsAnOlderEntrysControl()

ScriptRunner.stop()
