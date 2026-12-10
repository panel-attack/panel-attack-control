local class = require("common.lib.class")
local input = require("client.src.inputManager")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local InputCompression = require("common.data.InputCompression")
local Recorder = require("tools.panelAttackControlRuntime.cpu.debugger.Recorder")

-- The frame's input from whatever the local player holds, encoded the way PlayerStack:send_controls does
---@return string
local function readKeyboardInput()
  local isDown, isPressed = input.isDown, input.isPressed
  return KeyDataEncoding.base64encode[
    ((isDown["Raise1"] or isDown["Raise2"] or isPressed["Raise1"] or isPressed["Raise2"]) and 32 or 0) +
    ((isDown["Swap1"] or isDown["Swap2"]) and 16 or 0) +
    ((isDown["Up"] or isPressed["Up"]) and 8 or 0) +
    ((isDown["Down"] or isPressed["Down"]) and 4 or 0) +
    ((isDown["Left"] or isPressed["Left"]) and 2 or 0) +
    ((isDown["Right"] or isPressed["Right"]) and 1 or 0) + 1
  ]
end

-- Records a person playing a track live in the debugger: their inputs drive seat 1, and the recording keeps
-- the same replay and keyframes a CPU recording does, without plans
---@class PlayerRecorder
---@field spec TrackSpec
---@field setup MatchSetup
---@field recording Recording
---@field match Match
---@field maxFrames integer
---@field started boolean
---@field done boolean
---@field readInput fun(): string the frame's input; the keyboard and pads unless a test replaces it
---@overload fun(spec: TrackSpec, setup: MatchSetup): PlayerRecorder
local PlayerRecorder = class(
  ---@param self PlayerRecorder
  ---@param spec TrackSpec
  ---@param setup MatchSetup
  function(self, spec, setup)
    self.spec = spec
    self.setup = setup
    self.match = setup.match
    self.recording = {replay = nil, keyframes = {}, plans = {}, frames = 0, inputs = {}}
    self.maxFrames = setup.maxFrames or (setup.puzzle and Recorder.PUZZLE_MAX_FRAMES) or Recorder.MAX_FRAMES
    self.started = false
    self.done = false
    self.readInput = readKeyboardInput
    self:prepare()
  end
)

-- Starts the match and takes keyframe 0 without playing a frame, so the board shows before the player starts
function PlayerRecorder:prepare()
  self.recording.replay = self.match:createNewReplay()
  for i, stack in ipairs(self.match.stacks) do
    stack:setMaxRunsPerFrame(1)
    if stack.confirmedInput then
      self.recording.inputs[i] = stack.confirmedInput
    end
  end
  self.match:start()
  self.recording.keyframes[1] = {frame = 0, state = Recorder.capture(self.match)}
end

-- Hands seat 1 to the local player's inputs from the next update
function PlayerRecorder:start()
  self.started = true
end

-- Whether the player is playing it right now
---@return boolean
function PlayerRecorder:isLive()
  return self.started and not self.done
end

-- Plays and records one live frame
---@param dt number
---@return boolean done
function PlayerRecorder:update(dt)
  if not self:isLive() then
    return self.done
  end
  local recording = self.recording
  self.match.stacks[1]:receiveConfirmedInput(self.readInput())
  Recorder.runFrame(self.match)
  recording.frames = recording.frames + 1
  if recording.frames % Recorder.KEYFRAME_INTERVAL == 0 then
    recording.keyframes[#recording.keyframes + 1] = {frame = recording.frames, state = Recorder.capture(self.match)}
  end
  if self.match.ended or recording.frames >= self.maxFrames then
    self:finish(not self.match.ended)
  end
  return self.done
end

-- Stops the run where it is, the way leaving a puzzle does
function PlayerRecorder:stop()
  if self:isLive() then
    self:finish(true)
  end
end

---@param timedOut boolean
function PlayerRecorder:finish(timedOut)
  self.done = true
  local replay = self.match:createNewReplay()
  replay:setDuration(self.recording.frames)
  self.recording.replay = replay
  if timedOut then
    self.recording.result = {outcome = "timeout", frame = self.recording.frames}
  else
    self.match:handleMatchEnd()
    local stack = self.match.stacks[1]
    local won = not self.match.aborted and stack.game_over_clock <= 0
    if not self.setup.puzzle and #self.match.stacks > 1 then
      won = #self.match.winners == 1 and self.match.winners[1] == stack
    end
    self.recording.result = {outcome = self.setup.puzzle and (won and "solved" or "lost") or (won and "won" or "lost"),
                             frame = self.recording.frames, winnerSeat = won and 1 or nil}
  end
end

-- The recorded inputs in the puzzle Solution encoding, nil before anything was played
---@return string?
function PlayerRecorder:getSolution()
  local inputs = self.match.stacks[1].confirmedInput
  if not self.started or #inputs == 0 then
    return nil
  end
  return InputCompression.compressInputTable(inputs)
end

PlayerRecorder.keyboardInput = readKeyboardInput

return PlayerRecorder
