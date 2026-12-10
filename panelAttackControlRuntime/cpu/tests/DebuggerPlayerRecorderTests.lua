local InputCompression = require("common.data.InputCompression")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local PlayerRecorder = require("tools.panelAttackControlRuntime.cpu.debugger.PlayerRecorder")
local Recorder = require("tools.panelAttackControlRuntime.cpu.debugger.Recorder")
local Track = require("tools.panelAttackControlRuntime.cpu.debugger.Track")

-- The player's run is recorded frame by frame from what they press, plays back like a CPU track, and comes
-- out as the puzzle's Solution string. Here the presses are a mission's own recorded solution.

---@param puzzle Puzzle
---@return PlayerRecorder
---@return string inputs the decompressed solution it is fed
local function recorderPlaying(puzzle)
  local match = Match(puzzle:toPanelSource(false), puzzle:toGameMode().matchRules)
  match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
  local recorder = PlayerRecorder({name = "You", seats = {"player"}}, {match = match, puzzle = puzzle, level = 10})
  local inputs = InputCompression.decompressInputString2(puzzle.solution)
  local frame = 0
  recorder.readInput = function()
    frame = frame + 1
    local input = string.sub(inputs, frame, frame)
    return input ~= "" and input or KeyDataEncoding.idle
  end
  return recorder, inputs
end

local function testNothingIsRecordedBeforeTheStart()
  local recorder = recorderPlaying(HeadlessMission.loadGameMissions()[1].puzzle)
  local track = Track(recorder.spec, recorder)
  track:update(0)
  assert(track.status == "waiting", track.status)
  assert(recorder:getSolution() == nil)
end

local function testAPlayedSolutionSolvesAndComesBackAsTheSolution()
  local puzzle = HeadlessMission.loadGameMissions()[1].puzzle
  local recorder, inputs = recorderPlaying(puzzle)
  local track = Track(recorder.spec, recorder)
  track:startLive()
  assert(track.status == "live", track.status)
  local updates = 0
  while track.status == "live" and updates < Recorder.PUZZLE_MAX_FRAMES do
    track:update(0)
    track:seek(track.recordedFrames)
    updates = updates + 1
  end
  assert(track.status == "ready", track.status)
  assert(track.result.outcome == "solved", "the mission's own solution solves it, got " .. track.result.outcome)
  local played = InputCompression.decompressInputString2(recorder:getSolution())
  assert(#played == track.recordedFrames, "one input per frame played")
  local pressed = string.sub(inputs .. string.rep(KeyDataEncoding.idle, #played), 1, #played)
  assert(pressed == played, "the solution is what was pressed")
  assert(track.frame == track.recordedFrames, "playback followed the live run")
  track:seek(0)
  track:seek(track.recordedFrames)
  assert(track:getClientMatch().engine.stacks[1].game_over_clock <= 0, "playing it back reaches the same end")
  local saved = puzzle.solution
  puzzle.solution = recorder:getSolution()
  local attempt = HeadlessMission.attempt(puzzle, function(_, stack) return HeadlessMission.newSolutionPlayer(puzzle, stack) end)
  puzzle.solution = saved
  assert(attempt.solved, "the run played back as cpu/missions plays solutions does not solve: " .. tostring(attempt.reason))
end

local function testStoppingEndsTheRunWithoutAResultOfItsOwn()
  local recorder = recorderPlaying(HeadlessMission.loadGameMissions()[1].puzzle)
  recorder:start()
  recorder:update()
  recorder:stop()
  assert(recorder.done and recorder.recording.result.outcome == "timeout")
  assert(recorder:update() == true, "nothing more is recorded once stopped")
  assert(recorder.recording.frames == 1)
end

local function testTheBoardShowsBeforeTheStart()
  local recorder = recorderPlaying(HeadlessMission.loadGameMissions()[1].puzzle)
  local track = Track(recorder.spec, recorder)
  track:update(0)
  track:seek(0)
  assert(track.status == "waiting", track.status)
  assert(track:getClientMatch(), "nothing to draw until the player starts")
  assert(recorder.recording.frames == 0, "showing the board played a frame")
end

local function testTheBoardShowsBeforeTheStart()
  local recorder = recorderPlaying(HeadlessMission.loadGameMissions()[1].puzzle)
  local track = Track(recorder.spec, recorder)
  track:update(0)
  track:seek(0)
  assert(track.status == "waiting", track.status)
  assert(track:getClientMatch(), "nothing to draw until the player starts")
  assert(recorder.recording.frames == 0, "showing the board played a frame")
end

testNothingIsRecordedBeforeTheStart()
testTheBoardShowsBeforeTheStart()
testTheBoardShowsBeforeTheStart()
testAPlayedSolutionSolvesAndComesBackAsTheSolution()
testStoppingEndsTheRunWithoutAResultOfItsOwn()
