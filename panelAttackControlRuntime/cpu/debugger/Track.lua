local class = require("common.lib.class")
local logger = require("common.lib.logger")
local ClientMatch = require("client.src.ClientMatch")
local ModController = require("client.src.mods.ModController")
local Player = require("client.src.Player")
local ChallengeModePlayer = require("client.src.ChallengeModePlayer")
local GameModes = require("common.data.GameModes")
local Recorder = require("tools.panelAttackControlRuntime.cpu.debugger.Recorder")

-- Who plays a seat. player: a person, played live in the debugger; champion: the league's sealed champion; entry: a
-- league entry named by the track; working: the checkout's folder the debugger's --cpu names; recorded: a seat of a
-- replay file, whoever played it
---@alias DebuggerParticipant "player"|"champion"|"entry"|"working"|"recorded"

-- One column of the open item: who plays each stack of its match
---@class TrackSpec
---@field name string the column's header, e.g. "You", "Modem-36", "Working copy"
---@field seats DebuggerParticipant[] one per stack of the match, in seat order
---@field entries table<integer, string>? the league entry each "entry" or "recorded" seat plays as, by seat

-- live: the player is playing it; failed: recording raised an error, the track's failure says what
---@alias TrackStatus "waiting"|"recording"|"live"|"ready"|"failed"

-- How a recorded game ended
---@class TrackResult
---@field outcome "solved"|"lost"|"won"|"draw"|"timeout"
---@field frame integer the frame the result was decided on
---@field winnerSeat integer? the winning seat, for a game of more than one seat

-- One run of the open item by one participant: records while it is new, then plays its recorded inputs
-- back to any frame. Seeking restores the nearest keyframe and simulates forward, so rewind is not
-- limited to the rollback ring.
---@class Track
---@field spec TrackSpec
---@field participant DebuggerParticipant
---@field status TrackStatus
---@field frameCount integer? final length once the recording is done
---@field recordedFrames integer
---@field expectedFrames integer? how long the recording will be at most: a replay's duration, else the frame cap
---@field result TrackResult?
---@field failure string?
---@field source Recorder|PlayerRecorder
---@field frame integer the frame the playback match is on
---@field playback ClientMatch? built once the recording has its first keyframe
---@field characterUsers table[] playback stacks whose characters the track loaded, released with the playback
---@field rewind {base: integer?, states: table[], filled: integer} engine states of the frames after one keyframe,
--- filled while stepping backwards so continuous rewind restores instead of re-simulating every frame
---@field level integer
---@field playbackFailure string? why the playback match could not be built; the recording itself may be fine
---@overload fun(spec: TrackSpec, source: Recorder|PlayerRecorder|string): Track
local Track = class(
  ---@param self Track
  ---@param spec TrackSpec
  ---@param source Recorder|PlayerRecorder|string a recorder, or a replay file path
  function(self, spec, source)
    self.spec = spec
    self.participant = spec.seats[1]
    self.level = 10
    self.characterUsers = {}
    self:setSource(source)
  end
)

-- Starts the track over on a new source, the way a re-run of the working copy replaces its recording
---@param source Recorder|PlayerRecorder|string
function Track:setSource(source)
  if type(source) == "string" then
    source = Recorder.newForReplay(self.spec, source)
  end
  self:deinit()
  self.source = source
  self.level = (source.setup and source.setup.level) or 10
  self.status = "waiting"
  self.frameCount = nil
  self.recordedFrames = 0
  self.result = nil
  self.failure = nil
  self.frame = 0
  self.playback = nil
  self.playbackFailure = nil
  self.rewind = {base = nil, states = {}, filled = -1}
end

-- Releases the playback match, its canvases and its characters; the next seek builds it again
function Track:deinit()
  for _, stack in ipairs(self.characterUsers) do
    ModController:releaseModsFor(stack)
  end
  self.characterUsers = {}
  if self.playback then
    self.playback:deinit()
    self.playback = nil
  end
end

---@return Recording
function Track:getRecording()
  return self.source.recording
end

-- Copies what the source has recorded so far into the track's own fields
function Track:readSource()
  local source = self.source
  local recording = source.recording
  self.recordedFrames = recording.frames
  self.expectedFrames = source.expectedFrames or source.maxFrames
  self.result = recording.result
  self.failure = recording.failure or (self.playbackFailure and "playback: " .. self.playbackFailure)
  if self.failure then
    self.status = "failed"
  elseif source.done then
    self.status = "ready"
    self.frameCount = recording.frames
  elseif source.isLive then
    self.status = source:isLive() and "live" or "waiting"
  elseif source.started then
    self.status = "recording"
  end
end

-- Advances the recording by one slice; nothing once it is ready. A live track plays one frame of the player's input.
---@param budgetSeconds number
function Track:update(budgetSeconds)
  local source = self.source
  if source.done then
    self:readSource()
    return
  end
  if source.isLive then
    source:update()
  else
    source:step(budgetSeconds)
  end
  self:readSource()
end

-- Hands seat 1 to the player, for a track whose source is a PlayerRecorder
function Track:startLive()
  if self.source.isLive then
    self.source:start()
    self:readSource()
  end
end

-- A player for every stack of the playback match, named after the track's seats
---@param replay ReplayV3
---@return table players
function Track:createPlayers(replay)
  local players = {}
  local named = {}
  for _, metadata in ipairs(replay.metadata.stacks or {}) do
    named[metadata.stackIndex] = true
  end
  for i, replayStack in ipairs(replay.stacks) do
    if not named[i] then
      local player
      if replayStack.stackType == 1 then
        player = Player.createLocalPlayerFromConfig()
        player.isLocal = false
        player.name = self.spec.seats[i] or player.name
        player:setStyle(GameModes.Styles.MODERN)
        player:setLevel(self.level)
        player:setLevelData(replayStack.levelData)
      else
        player = ChallengeModePlayer(i)
        player.settings.attackEngineSettings = replayStack.attackSettings
        player.settings.healthSettings = replayStack.healthSettings
        player:setCharacterForStage(i)
      end
      player.playerNumber = i
      players[i] = player
    end
  end
  return players
end

-- Builds the client match the scene draws from the recording's replay, run by its inputs and nothing else
function Track:buildPlayback()
  local replay = self:getRecording().replay
  local playback = ClientMatch.createFromReplay(replay, self:createPlayers(replay))
  local engine = playback.engine
  engine.debug.vsFramesBehind = 0
  engine:setAlwaysSaveRollbacks(false)
  playback:start()
  for _, stack in ipairs(playback.stacks) do
    -- the stack's analytics keep their own rollback ring, which a jump past it would fail to find
    stack.engine:disconnectSignal("rollbackPerformed", stack)
    stack.engine:setMaxRunsPerFrame(1)
    stack.engine.play_to_end = nil
    -- a match built outside a battle room has not loaded its characters, whose images a chain's card already needs
    if stack.character and not stack.character.fullyLoaded then
      ModController:loadModFor(stack.character, stack, true)
      self.characterUsers[#self.characterUsers + 1] = stack
    end
  end
  self.playback = playback
  self.frame = 0
  self:restoreState(self:getRecording().keyframes[1].state)
end

-- Gives the playback stacks every input recorded since the last call
function Track:syncInputs()
  for i, inputs in pairs(self:getRecording().inputs) do
    local stack = self.playback.engine.stacks[i]
    local have = #stack.confirmedInput
    for frame = have + 1, #inputs do
      stack.confirmedInput[frame] = inputs[frame]
    end
  end
end

---@param state table
function Track:restoreState(state)
  local engine = self.playback.engine
  Recorder.restore(engine, state)
  for _, stack in ipairs(self.playback.stacks) do
    stack.clock = stack.engine.clock
  end
end

-- Runs the playback match frames forward, quiet unless it is the one frame of normal play
---@param frames integer
---@param keep boolean? store each frame's state in the rewind cache
function Track:simulate(frames, keep)
  local engine = self.playback.engine
  local quiet = frames > 1
  for _ = 1, frames do
    for _, stack in ipairs(engine.stacks) do
      stack.play_to_end = quiet or nil
    end
    Recorder.runFrame(engine)
    self.frame = self.frame + 1
    if keep then
      self:keepRewindState()
    end
  end
  for _, stack in ipairs(engine.stacks) do
    stack.play_to_end = nil
  end
end

-- The latest keyframe at or before frame
---@param frame integer
---@return Keyframe
function Track:getKeyframeAt(frame)
  local keyframes = self:getRecording().keyframes
  local low, high = 1, #keyframes
  while low < high do
    local middle = math.floor((low + high + 1) / 2)
    if keyframes[middle].frame <= frame then
      low = middle
    else
      high = middle - 1
    end
  end
  return keyframes[low]
end

function Track:keepRewindState()
  local rewind = self.rewind
  local offset = self.frame - rewind.base
  rewind.states[offset] = rewind.states[offset] or {stacks = {}}
  Recorder.captureInto(self.playback.engine, rewind.states[offset])
  rewind.filled = offset
end

-- Moves back to frame through the rewind cache, refilling it from the keyframe when frame is outside it
---@param frame integer
function Track:seekBack(frame)
  local keyframe = self:getKeyframeAt(frame)
  local rewind = self.rewind
  if rewind.base ~= keyframe.frame or frame - rewind.base > rewind.filled then
    rewind.base = keyframe.frame
    rewind.filled = -1
    self:restoreState(keyframe.state)
    self.frame = keyframe.frame
    self:keepRewindState()
    self:simulate(frame - self.frame, true)
  else
    self:restoreState(rewind.states[frame - rewind.base])
    self.frame = frame
  end
end

-- Moves the playback match to frame, clamped to what has been recorded
---@param frame integer
function Track:seek(frame)
  if self.playbackFailure or #self:getRecording().keyframes == 0 then
    return
  end
  if not self.playback then
    local ok, message = pcall(self.buildPlayback, self)
    if not ok then
      self.playbackFailure = tostring(message)
      logger.error("debugger playback of " .. tostring(self.spec.name) .. " failed: " .. tostring(message))
      return
    end
  end
  self:syncInputs()
  frame = math.max(0, math.min(frame, self.recordedFrames))
  if frame == self.frame then
    return
  elseif frame < self.frame then
    self:seekBack(frame)
    return
  end
  local keyframe = self:getKeyframeAt(frame)
  if keyframe.frame > self.frame then
    self:restoreState(keyframe.state)
    self.frame = keyframe.frame
  end
  self:simulate(frame - self.frame)
end

-- The latest plan at or before frame for a CPU seat
---@param frame integer
---@param seat integer
---@return PlanFrame?
function Track:findPlanAt(frame, seat)
  local plans = self:getRecording().plans[seat]
  if not plans or #plans == 0 or plans[1].frame > frame then
    return nil
  end
  local low, high = 1, #plans
  while low < high do
    local middle = math.floor((low + high + 1) / 2)
    if plans[middle].frame <= frame then
      low = middle
    else
      high = middle - 1
    end
  end
  return plans[low]
end

-- The last plan at or before frame that the CPU decided, so a carried-over plan can show the ranking it came from
---@param frame integer
---@param seat integer
---@return PlanFrame? decision
---@return boolean ranks whether this CPU recorded a decision anywhere in the track
function Track:findDecisionAt(frame, seat)
  local plans = self:getRecording().plans[seat] or {}
  for index = #plans, 1, -1 do
    if plans[index].frame <= frame and plans[index].decided then
      return plans[index], true
    end
  end
  for _, plan in ipairs(plans) do
    if plan.decided then
      return nil, true
    end
  end
  return nil, false
end

-- The client match the scene draws, its PlayerStacks in seat order
---@return ClientMatch?
function Track:getClientMatch()
  return self.playback
end

-- The engine match the playback is at, so a cut can read the garbage the other seats are sending
---@return Match?
function Track:getEngineMatch()
  return self.playback and self.playback.engine
end

-- The engine stacks at the current playback frame
---@return table[]
function Track:getStacks()
  if not self.playback then
    return {}
  end
  return self.playback.engine.stacks
end

return Track
