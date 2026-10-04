local Transport = require("tools.panelAttackControlRuntime.debugger.Transport")

-- a timeline with the interface's behaviour over a fixed recorded length
local function fakeTimeline(recorded, frameCount)
  local timeline = {frame = 0, speed = 1, paused = true, tracks = {{recordedFrames = recorded, frameCount = frameCount}}}
  function timeline:play() self.paused = false end
  function timeline:pause() self.paused = true end
  function timeline:lastFrame() return recorded end
  function timeline:seek(frame) self.frame = math.max(0, math.min(frame, recorded)) end
  function timeline:step(frames)
    self:pause()
    self:seek(self.frame + frames)
  end
  function timeline:setSpeed(speed) self.speed = math.max(-8, math.min(16, speed)) end
  return timeline
end

local function newTransport(timeline)
  local calls = {}
  local transport = Transport({
    x = 300, y = 610, width = 980, height = 110, timeline = timeline,
    onRerun = function() calls[#calls + 1] = "rerun" end,
    onCut = function() calls[#calls + 1] = "cut" end,
    onSaveSolution = function() calls[#calls + 1] = "save" end,
  })
  return transport, calls
end

local function testSpacePlaysAndPauses()
  local timeline = fakeTimeline(100)
  local transport = newTransport(timeline)
  assert(transport:handleKey("space", false))
  assert(not timeline.paused)
  transport:handleKey("space", false)
  assert(timeline.paused)
end

local function testArrowsStepOneFrameAndTenWithShift()
  local timeline = fakeTimeline(100)
  local transport = newTransport(timeline)
  transport:handleKey("right", false)
  assert(timeline.frame == 1, timeline.frame)
  transport:handleKey("right", true)
  assert(timeline.frame == 11, timeline.frame)
  transport:handleKey("left", true)
  transport:handleKey("left", false)
  assert(timeline.frame == 0, timeline.frame)
end

local function testHomeAndEndJumpToTheEnds()
  local timeline = fakeTimeline(250)
  local transport = newTransport(timeline)
  transport:handleKey("end", false)
  assert(timeline.frame == 250, timeline.frame)
  transport:handleKey("home", false)
  assert(timeline.frame == 0)
end

local function testBracketsWalkTheSpeedLadderAndStopAtItsEnds()
  local timeline = fakeTimeline(100)
  local transport = newTransport(timeline)
  transport:handleKey("]", false)
  assert(timeline.speed == 2, timeline.speed)
  for _ = 1, 10 do
    transport:handleKey("]", false)
  end
  assert(timeline.speed == 16, timeline.speed)
  for _ = 1, 30 do
    transport:handleKey("[", false)
  end
  assert(timeline.speed == -8, timeline.speed)
  assert(Transport.nextSpeed(1, -1) == 0.5)
  assert(Transport.nextSpeed(0.25, -1) == -0.25, "slowing past the slowest forward speed plays backwards")
  assert(Transport.nextSpeed(3, 1) == 4, "a speed off the ladder moves to the next one on it")
end

local function testNoKeyIsUsedWithNothingOpen()
  local transport = newTransport(nil)
  assert(not transport:handleKey("space", false))
  assert(not transport:handleKey("right", false))
  assert(transport:readout() == "nothing open")
end

local function testKeysTheTransportDoesNotUseAreLeftForOthers()
  local transport = newTransport(fakeTimeline(100))
  assert(not transport:handleKey("up", false))
  assert(not transport:handleKey("return", false))
end

local function testTheScrubberSpansTheLongestFinishedTrack()
  local timeline = fakeTimeline(300, 600)
  local transport = newTransport(timeline)
  assert(transport:totalFrames() == 600, transport:totalFrames())
  assert(string.find(transport:readout(), "frame 0 / 600", 1, true), transport:readout())
  assert(string.find(transport:readout(), "recorded to 300", 1, true), transport:readout())
end

local function testClickingTheScrubberSeeksAndDraggingFollows()
  local timeline = fakeTimeline(1000, 1000)
  local transport = newTransport(timeline)
  timeline:play()
  local scrubber = transport.scrubber
  local left = scrubber:getScreenPos()
  scrubber:onTouch(left + scrubber.width / 2, 0)
  assert(timeline.paused, "scrubbing pauses")
  assert(timeline.frame == 500, timeline.frame)
  scrubber:onDrag(left + scrubber.width / 4, 0)
  assert(timeline.frame == 250, timeline.frame)
  scrubber:onRelease(left - 50, 0)
  assert(timeline.frame == 0, "past the left end is frame 0, got " .. timeline.frame)
  assert(not timeline.paused, "playback resumes after a scrub that started while playing")
end

local function testTheActionButtonsCallTheirCallbacks()
  local transport, calls = newTransport(fakeTimeline(10))
  local labels = {}
  for _, child in ipairs(transport.children) do
    if child.label then
      labels[child.label.text] = child
    end
  end
  labels["Re-run working copy"]:onClick()
  labels["Cut puzzle"]:onClick()
  labels["Save my run as solution"]:onClick()
  assert(table.concat(calls, ",") == "rerun,cut,save", table.concat(calls, ","))
  labels[">|"]:onClick()
  assert(transport.timeline.frame == 10)
end

testSpacePlaysAndPauses()
testArrowsStepOneFrameAndTenWithShift()
testHomeAndEndJumpToTheEnds()
testBracketsWalkTheSpeedLadderAndStopAtItsEnds()
testNoKeyIsUsedWithNothingOpen()
testKeysTheTransportDoesNotUseAreLeftForOthers()
testTheScrubberSpansTheLongestFinishedTrack()
testClickingTheScrubberSeeksAndDraggingFollows()
testTheActionButtonsCallTheirCallbacks()
