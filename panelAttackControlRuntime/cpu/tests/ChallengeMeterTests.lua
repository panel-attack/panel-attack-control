local challengeMeter = require("tools.panelAttackControlRuntime.scripts.cpu.challengeMeter")

local function ignoreSignals()
  return {connectSignal = function() end}
end

-- a stack standing as a test sets it, one coloured panel on a 1x1 board that is topped out unless told otherwise
local function fakeStack(fields)
  local stack = {pre_stop_time = 0, stop_time = 0, shake_time = 0, active = false, swap = false, toppedOut = true,
                 height = 1, width = 1, panels = {{{color = 1, state = "normal"}}}, outgoingGarbage = ignoreSignals(),
                 connectSignal = function() end}
  for key, value in pairs(fields) do
    stack[key] = value
  end
  stack.isToppedOut = function(self) return self.toppedOut end
  stack.hasActivePanels = function(self) return self.active end
  stack.swapQueued = function(self) return self.swap end

  return stack
end

local function fakeChallenger()
  return {stopWatchIsRunning = true, healthEngine = {currentLines = 0, height = 6, receiveGarbage = function() end}}
end

---@return ChallengeMeter
local function measured(...)
  local meter = challengeMeter.new(fakeStack({}), fakeChallenger(), 10)
  for _, fields in ipairs({...}) do
    meter.stack = fakeStack(fields)
    meter:measure()
  end

  return meter
end

-- stop is counted first, whatever else holds the stack up too
local function testEachFrameCountsAsTheFirstCoverThatApplies()
  local meter = measured({stop_time = 4, shake_time = 9, active = true}, {shake_time = 3, active = true},
                         {active = true, swap = true}, {swap = true}, {}, {toppedOut = false})
  assert(meter.by.stop == 1 and meter.by.shake == 1 and meter.by.active == 1 and meter.by.swap == 1 and meter.by.none == 1)
  assert(meter.toppedOut == 5, meter.toppedOut)
end

-- the health drain reads stop time alone, so pre-stop is held up by the panels it pops, but it is still cover
local function testPreStopCountsAsActiveWithCover()
  local meter = measured({pre_stop_time = 20, active = true})
  assert(meter.by.active == 1, meter.by.active)
  assert(meter.thin == 0 and meter.lowestCover == 20, tostring(meter.lowestCover))
end

-- cover is guaranteed frames: pre-stop and stop run one after the other, and shake runs beside them
local function testCoverIsTheLongerOfStopAndShake()
  local meter = measured({pre_stop_time = 30, stop_time = 40, shake_time = 66}, {stop_time = 2, shake_time = 9})
  assert(meter.lowestCover == 9, tostring(meter.lowestCover))
  assert(meter.closeCalls == 1, meter.closeCalls)
end

-- active panels and a queued swap hold the stack up with nothing to spare, and an unprotected frame is no cover at all
local function testThinFramesAreHeldOnlyByActivePanelsOrASwap()
  local meter = measured({active = true}, {swap = true}, {}, {stop_time = 50})
  assert(meter.thin == 2, meter.thin)
  assert(meter.closeCalls == 3, meter.closeCalls)
  assert(meter.lowestCover == 50, tostring(meter.lowestCover))
end

local function testTheLongestStretchEndsAtAFrameNotToppedOut()
  local meter = measured({stop_time = 9}, {stop_time = 8}, {toppedOut = false}, {stop_time = 7})
  assert(meter.longestStretch == 2, meter.longestStretch)
end

-- the snapshot of a death reads the last frames oldest first
local function testProtectionTextShowsEachFramesCover()
  local meter = measured({toppedOut = false}, {shake_time = 2}, {active = true}, {})
  assert(meter:describeProtection() == ". K2 A0 !0", meter:describeProtection())
end

testEachFrameCountsAsTheFirstCoverThatApplies()
testPreStopCountsAsActiveWithCover()
testCoverIsTheLongerOfStopAndShake()
testThinFramesAreHeldOnlyByActivePanelsOrASwap()
testTheLongestStretchEndsAtAFrameNotToppedOut()
testProtectionTextShowsEachFramesCover()
