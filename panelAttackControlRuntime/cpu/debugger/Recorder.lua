local class = require("common.lib.class")
local json = require("common.lib.dkjson")
local logger = require("common.lib.logger")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")
local ReplayV3 = require("common.data.ReplayV3")
local Champion = require("tools.panelAttackControlRuntime.cpu.debugger.Champion")
local PlanCapture = require("tools.panelAttackControlRuntime.cpu.debugger.PlanCapture")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- the frame cap of a puzzle, as HeadlessMission plays them
local PUZZLE_MAX_FRAMES = 4000
-- the frame cap of every other game: ten minutes
local MAX_FRAMES = 36000

-- Engine state saved during a recording, for seeking without simulating from the start
---@class Keyframe
---@field frame integer
---@field state table made by Recorder.capture, read only by Recorder.restore

-- What a recorder has recorded so far
---@class Recording
---@field replay table? the match's replay, inputs for every seat; set once the match is built or loaded
---@field keyframes Keyframe[] ascending by frame, one every Recorder.KEYFRAME_INTERVAL frames
---@field plans table<integer, PlanFrame[]> per seat, ascending by frame
---@field frames integer frames recorded so far
---@field inputs table<integer, string[]> the inputs each stack was given, by seat
---@field result TrackResult? set when the match ended
---@field failure string? set when recording raised an error

-- Records one CPU track headless, a slice of frames per update so the window stays live: the match's
-- inputs, the plan of every CPU seat on every frame, and keyframes of engine state for seeking.
-- Also indexes an online replay file the same way, with its recorded inputs instead of CPUs.
---@class Recorder
---@field spec TrackSpec
---@field setup MatchSetup?
---@field replayPath string? set for a replay file, which is loaded on the first step
---@field recording Recording
---@field match Match? the match being recorded, built or loaded on the first step
---@field cpus table<integer, ComputerPlayer> by seat
---@field maxFrames integer
---@field expectedFrames integer? the length a replay file says it has
---@field started boolean
---@field done boolean
---@field working string? the folder under common/engine/computerPlayers a "working" seat plays
---@overload fun(spec: TrackSpec, setup: MatchSetup?, replayPath: string?, working: string?): Recorder
local Recorder = class(
  ---@param self Recorder
  ---@param spec TrackSpec
  ---@param setup MatchSetup?
  ---@param replayPath string?
  ---@param working string? the folder under common/engine/computerPlayers a "working" seat plays
  function(self, spec, setup, replayPath, working)
    self.spec = spec
    self.setup = setup
    self.replayPath = replayPath
    self.working = working
    self.recording = {replay = nil, keyframes = {}, plans = {}, frames = 0, inputs = {}}
    self.match = nil
    self.cpus = {}
    self.maxFrames = (setup and setup.maxFrames) or (setup and setup.puzzle and PUZZLE_MAX_FRAMES) or MAX_FRAMES
    self.started = false
    self.done = false
  end
)

-- frames between two keyframes; a seek simulates at most this many frames forward
Recorder.KEYFRAME_INTERVAL = 60
Recorder.PUZZLE_MAX_FRAMES = PUZZLE_MAX_FRAMES
Recorder.MAX_FRAMES = MAX_FRAMES

-- A recorder that indexes a saved replay file instead of running CPUs
---@param spec TrackSpec
---@param replayPath string absolute path
---@return Recorder
function Recorder.newForReplay(spec, replayPath)
  return Recorder(spec, nil, replayPath)
end

-- Reads a replay file from anywhere on disk
---@param path string
---@return ReplayV3
function Recorder.loadReplay(path)
  local text = assert(diskFiles.readFile(path), "cannot read " .. path)
  local data = assert(json.decode(text), "not a replay: " .. path)
  return assert(ReplayV3.createFromTable(data, true), "not a replay: " .. path)
end

-- The engine state of every stack of a match, not limited to the rollback ring
---@param match Match
---@return table state
function Recorder.capture(match)
  local state = {stacks = {}}
  Recorder.captureInto(match, state)
  return state
end

-- Captures into a table captured before, reusing its tables
---@param match Match
---@param state table
function Recorder.captureInto(match, state)
  state.stacks = state.stacks or {}
  for i, stack in ipairs(match.stacks) do
    state.stacks[i] = state.stacks[i] or {}
    stack:saveIntoRollbackCopy(state.stacks[i])
  end
  state.clock = match.clock
  state.ended = match.ended
  state.aborted = match.aborted
  state.gameOverClock = match.gameOverClock
end

-- Puts a captured state back into a playback match built from the same replay
---@param match Match
---@param state table from Recorder.capture
function Recorder.restore(match, state)
  for i, stack in ipairs(match.stacks) do
    local copy = state.stacks[i]
    stack:restoreFromRollbackCopy(copy, copy.stackData.clock, true)
  end
  match.clock = state.clock
  match.ended = state.ended
  match.aborted = state.aborted
  match.gameOverClock = state.gameOverClock
  match.winners = nil
end

-- One frame of a match the way the game runs one: every stack, then the end check, which sets the
-- game over clock the next frame's stacks are held to
---@param match Match
function Recorder.runFrame(match)
  match:run()
  match:hasEnded()
end

-- Seats a computer player on every CPU seat of the track
function Recorder:loadCpus()
  for seat, participant in ipairs(self.spec.seats) do
    local name = Champion.prepareCpuName(participant, self.spec.entries and self.spec.entries[seat], self.working)
    local stack = self.match.stacks[seat]
    if name and stack then
      local cpu = ComputerPlayer.load(name, stack, self.match)
      -- a slow frame is a slow frame here, not an error: the recording is not timed
      cpu.strict = false
      self.match.computerPlayers[seat] = cpu
      self.cpus[seat] = cpu
      self.recording.plans[seat] = {}
      PlanCapture.attach(cpu)
    end
  end
end

-- Builds or loads the match, keeps its replay and the inputs every stack is given, and takes keyframe 0
function Recorder:start()
  if self.replayPath then
    local replay = Recorder.loadReplay(self.replayPath)
    self.match = Match.createFromReplay(replay)
    self.match:setAlwaysSaveRollbacks(false)
    self.recording.replay = replay
    self.maxFrames = (replay.metadata.duration or Recorder.MAX_FRAMES) + Recorder.KEYFRAME_INTERVAL
    self.expectedFrames = replay.metadata.duration
  else
    self.match = self.setup.match
    self.recording.replay = self.match:createNewReplay()
  end
  for i, stack in ipairs(self.match.stacks) do
    stack:setMaxRunsPerFrame(1)
    if stack.confirmedInput then
      self.recording.inputs[i] = stack.confirmedInput
    end
  end
  self.match:start()
  if not self.replayPath then
    self:loadCpus()
  end
  self.recording.keyframes[1] = {frame = 0, state = Recorder.capture(self.match)}
  self.started = true
end

-- What the finished match means for the track's own seat, or for each seat of a two-seat track
---@return TrackResult
function Recorder:getResult()
  local match = self.match
  local frame = self.recording.frames
  if self.setup and self.setup.puzzle then
    local stack = match.stacks[1]
    local solved = not match.aborted and stack.game_over_clock <= 0
    return {outcome = solved and "solved" or "lost", frame = frame}
  end
  local winners = match.winners or match:getWinners()
  local winnerSeat = nil
  if #winners == 1 then
    for i, stack in ipairs(match.stacks) do
      if stack == winners[1] then
        winnerSeat = i
      end
    end
  end
  if #self.spec.seats == 1 then
    return {outcome = winnerSeat == 1 and "won" or "lost", frame = frame, winnerSeat = winnerSeat}
  end
  return {outcome = winnerSeat and "won" or "draw", frame = frame, winnerSeat = winnerSeat}
end

-- Closes the recording: the replay gets every input, the result is read off the match
---@param timedOut boolean
function Recorder:finish(timedOut)
  self.done = true
  if not self.replayPath then
    local replay = self.match:createNewReplay()
    replay:setDuration(self.recording.frames)
    self.recording.replay = replay
  end
  if timedOut then
    self.recording.result = {outcome = "timeout", frame = self.recording.frames}
  else
    self.match:handleMatchEnd()
    self.recording.result = self:getResult()
  end
end

-- Whether no stack can run another frame of a replay's inputs
---@return boolean
function Recorder:isOutOfInputs()
  for _, stack in ipairs(self.match.stacks) do
    if stack.confirmedInput and not stack:game_ended() and #stack.confirmedInput > stack.clock then
      return false
    end
  end
  return true
end

-- Records one frame: runs it, then reads each CPU's plan and takes a keyframe on the interval
function Recorder:recordFrame()
  Recorder.runFrame(self.match)
  local recording = self.recording
  recording.frames = recording.frames + 1
  local frame = recording.frames
  for seat, cpu in pairs(self.cpus) do
    local stack = self.match.stacks[seat]
    local plan = PlanCapture.capture(cpu, stack, stack.clock, seat)
    if plan then
      local plans = recording.plans[seat]
      plans[#plans + 1] = plan
    end
  end
  if frame % Recorder.KEYFRAME_INTERVAL == 0 then
    recording.keyframes[#recording.keyframes + 1] = {frame = frame, state = Recorder.capture(self.match)}
  end
end

-- Runs frames until the budget is spent or the match ends; an error ends the recording as failed
---@param budgetSeconds number
---@return boolean done
function Recorder:step(budgetSeconds)
  if self.done then
    return true
  end
  local ok, message = pcall(self.stepUnprotected, self, budgetSeconds)
  if not ok then
    self.done = true
    self.recording.failure = tostring(message)
    logger.error("debugger recording of " .. tostring(self.spec.name) .. " failed: " .. tostring(message))
  end
  return self.done
end

---@param budgetSeconds number
function Recorder:stepUnprotected(budgetSeconds)
  local deadline = love.timer.getTime() + budgetSeconds
  if not self.started then
    self:start()
  end
  repeat
    if self.replayPath and self:isOutOfInputs() then
      self:finish(false)
      return
    end
    self:recordFrame()
    if self.match.ended then
      self:finish(false)
      return
    elseif self.recording.frames >= self.maxFrames then
      self:finish(true)
      return
    end
  until love.timer.getTime() >= deadline
end

return Recorder
