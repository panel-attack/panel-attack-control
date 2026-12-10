local Timeline = require("tools.panelAttackControlRuntime.cpu.debugger.Timeline")

-- Every track follows one clock: playing, speed both ways, stepping, waiting for a recording that is
-- still growing, and following a live run.

-- A track that records `rate` frames per update until `length`, and remembers where it was sent
---@param length integer
---@param rate integer
---@return table
local function fakeTrack(length, rate)
  local track = {recordedFrames = 0, status = "recording", seeks = {}}
  function track:update()
    self.recordedFrames = math.min(length, self.recordedFrames + rate)
    if self.recordedFrames == length then
      self.status = "ready"
    end
  end
  function track:seek(frame)
    self.seeks[#self.seeks + 1] = frame
    self.frame = math.min(frame, self.recordedFrames)
  end
  return track
end

local function testPlayingMovesEveryTrackBySpeedEachUpdate()
  local a, b = fakeTrack(100, 100), fakeTrack(50, 100)
  local timeline = Timeline({a, b})
  timeline:setSpeed(4)
  timeline:play()
  timeline:update(1 / 60)
  timeline:update(1 / 60)
  assert(timeline.frame == 8, timeline.frame)
  assert(a.frame == 8 and b.frame == 8)
end

local function testThePlayheadStopsAtTheEndOnceEverythingIsRecorded()
  local a = fakeTrack(10, 100)
  local timeline = Timeline({a})
  timeline:setSpeed(16)
  timeline:play()
  timeline:update(1 / 60)
  assert(timeline.frame == 10 and timeline.paused, "stops on the last frame")
end

local function testThePlayheadWaitsForARecordingThatIsStillGrowing()
  local a = fakeTrack(100, 5)
  local timeline = Timeline({a})
  timeline:setSpeed(16)
  timeline:play()
  timeline:update(1 / 60)
  assert(timeline.frame == 5 and not timeline.paused, "follows the recording instead of stopping")
  timeline:update(1 / 60)
  assert(timeline.frame == 10)
end

local function testRewindingPlaysBackwardsAndStopsAtZero()
  local a = fakeTrack(100, 100)
  local timeline = Timeline({a})
  timeline:update(1 / 60)
  timeline:seek(10)
  timeline:setSpeed(-8)
  timeline:play()
  timeline:update(1 / 60)
  assert(timeline.frame == 2, timeline.frame)
  timeline:update(1 / 60)
  assert(timeline.frame == 0 and timeline.paused)
end

local function testSteppingPausesAndMovesByFrames()
  local a = fakeTrack(100, 100)
  local timeline = Timeline({a})
  timeline:update(1 / 60)
  timeline:play()
  timeline:step(10)
  assert(timeline.paused and timeline.frame == 10 and a.frame == 10)
  timeline:step(-3)
  assert(timeline.frame == 7 and a.frame == 7)
  timeline:step(-30)
  assert(timeline.frame == 0)
end

local function testSpeedIsKeptInItsRange()
  local timeline = Timeline({})
  timeline:setSpeed(40)
  assert(timeline.speed == Timeline.MAX_SPEED)
  timeline:setSpeed(-40)
  assert(timeline.speed == Timeline.MIN_SPEED)
end

local function testALiveRunSetsTheClock()
  local a, live = fakeTrack(100, 100), fakeTrack(1000, 1)
  live.status = "live"
  local timeline = Timeline({a, live})
  timeline:update(1 / 60)
  timeline:update(1 / 60)
  timeline:update(1 / 60)
  assert(timeline.frame == 3 and a.frame == 3, "every track shows the frame the player is on")
end

local function testYourTrackWaitingToStartDoesNotHoldThePlayheadAtTheEnd()
  local cpu = fakeTrack(10, 100)
  local yours = {recordedFrames = 0, status = "waiting", participant = "player"}
  function yours:update() end
  function yours:seek() end
  local timeline = Timeline({yours, cpu})
  timeline:setSpeed(16)
  timeline:play()
  timeline:update(1 / 60)
  assert(timeline.frame == 10 and timeline.paused, "frame " .. timeline.frame .. ", paused " .. tostring(timeline.paused))
end

testPlayingMovesEveryTrackBySpeedEachUpdate()
testYourTrackWaitingToStartDoesNotHoldThePlayheadAtTheEnd()
testThePlayheadStopsAtTheEndOnceEverythingIsRecorded()
testThePlayheadWaitsForARecordingThatIsStillGrowing()
testRewindingPlaysBackwardsAndStopsAtZero()
testSteppingPausesAndMovesByFrames()
testSpeedIsKeptInItsRange()
testALiveRunSetsTheClock()
