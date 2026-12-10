local class = require("common.lib.class")

-- The one clock every track of the open item follows: play, pause, step, speed and scrub. While a track
-- is live the clock follows the player's frame; otherwise playing past the recorded end waits for the
-- recordings to catch up.
---@class Timeline
---@field tracks Track[]
---@field frame integer
---@field speed number -8..16, negative plays backwards
---@field paused boolean
---@field position number the frame with its fraction, for speeds that are not whole frames per update
---@overload fun(tracks: Track[]): Timeline
local Timeline = class(
  ---@param self Timeline
  ---@param tracks Track[]
  function(self, tracks)
    self.tracks = tracks
    self.frame = 0
    self.position = 0
    self.speed = 1
    self.paused = true
  end
)

Timeline.MIN_SPEED = -8
Timeline.MAX_SPEED = 16
-- seconds of recording per update, shared by the tracks still recording, so the window stays at 60fps
Timeline.RECORD_BUDGET = 0.006

function Timeline:play()
  self.paused = false
end

function Timeline:pause()
  self.paused = true
end

-- Pauses and moves by frames, backwards when negative
---@param frames integer
function Timeline:step(frames)
  self:pause()
  self:seek(self.frame + frames)
end

-- Moves every track to frame
---@param frame integer
function Timeline:seek(frame)
  self.frame = math.max(0, math.min(math.floor(frame), self:getLastFrame()))
  self.position = self.frame
  self:seekTracks()
end

-- Moves every track to the timeline's frame
function Timeline:seekTracks()
  for _, track in ipairs(self.tracks) do
    track:seek(self.frame)
  end
end

---@param speed number
function Timeline:setSpeed(speed)
  self.speed = math.max(Timeline.MIN_SPEED, math.min(Timeline.MAX_SPEED, speed))
end

-- Whether any track is still being recorded, so the end of the timeline is still moving; the player's track
-- waiting for him to start does not count
---@return boolean
function Timeline:isGrowing()
  for _, track in ipairs(self.tracks) do
    local waitsForRecording = track.status == "waiting" and track.participant ~= "player"
    if waitsForRecording or track.status == "recording" or track.status == "live" then
      return true
    end
  end
  return false
end

---@return Track?
function Timeline:findLiveTrack()
  for _, track in ipairs(self.tracks) do
    if track.status == "live" then
      return track
    end
  end
  return nil
end

-- Records a slice on every track and advances the frame while playing
---@param dt number
function Timeline:update(dt)
  local recording = 0
  for _, track in ipairs(self.tracks) do
    if track.status == "waiting" or track.status == "recording" then
      recording = recording + 1
    end
  end
  for _, track in ipairs(self.tracks) do
    track:update(Timeline.RECORD_BUDGET / math.max(1, recording))
  end

  local live = self:findLiveTrack()
  if live then
    self.paused = false
    self.frame = live.recordedFrames
    self.position = self.frame
  elseif not self.paused then
    self:advance()
  end
  self:seekTracks()
end

-- Moves the clock by one update's worth of speed, stopping at either end
function Timeline:advance()
  local last = self:getLastFrame()
  self.position = math.max(0, math.min(self.position + self.speed, last))
  self.frame = math.floor(self.position)
  if self.frame == 0 and self.speed < 0 then
    self:pause()
  elseif self.frame == last and self.speed > 0 and not self:isGrowing() then
    self:pause()
  end
end

-- The furthest frame any track can show
---@return integer
function Timeline:getLastFrame()
  local last = 0
  for _, track in ipairs(self.tracks) do
    last = math.max(last, track.recordedFrames)
  end
  return last
end

return Timeline
