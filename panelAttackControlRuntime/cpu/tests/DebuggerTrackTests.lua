local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local logger = require("common.lib.logger")
local Recorder = require("tools.panelAttackControlRuntime.cpu.debugger.Recorder")
local Track = require("tools.panelAttackControlRuntime.cpu.debugger.Track")
local Catalog = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Catalog")

-- the working copy's CPU folder, as the debugger command's --cpu names it
local WORKING = "StateBasedCPU"

-- A recorded track seeks to any frame, forwards, backwards and far past the rollback ring, and lands
-- on exactly the state a straight re-simulation of its inputs reaches.

-- The first path at which two captured states differ, nil when they are the same
---@param a any
---@param b any
---@param path string
---@return string?
local function difference(a, b, path)
  if type(a) ~= "table" or type(b) ~= "table" then
    if a ~= b then
      return path .. ": " .. tostring(a) .. " vs " .. tostring(b)
    end
    return nil
  end
  for key, value in pairs(a) do
    local found = difference(value, b[key], path .. "." .. tostring(key))
    if found then
      return found
    end
  end
  for key, value in pairs(b) do
    if a[key] == nil then
      return path .. "." .. tostring(key) .. ": nil vs " .. tostring(value)
    end
  end
  return nil
end

-- The state at each of frames, by running the replay's inputs straight from frame 0
---@param replay ReplayV3
---@param frames integer[] ascending
---@return table<integer, table>
local function straightStates(replay, frames)
  local match = Match.createFromReplay(replay)
  match:setAlwaysSaveRollbacks(false)
  for _, stack in ipairs(match.stacks) do
    stack:setMaxRunsPerFrame(1)
  end
  match:start()
  local states = {}
  local frame = 0
  for _, target in ipairs(frames) do
    while frame < target do
      Recorder.runFrame(match)
      frame = frame + 1
    end
    states[target] = Recorder.capture(match)
  end
  return states
end

---@param count integer
---@param last integer
---@return integer[] random frames, then a stretch played backwards frame by frame across a keyframe
local function seekOrder(count, last)
  local frames = {}
  for _ = 1, count do
    frames[#frames + 1] = math.random(0, last)
  end
  local from = math.min(last, 3 * Recorder.KEYFRAME_INTERVAL + 10)
  for frame = from, math.max(0, from - Recorder.KEYFRAME_INTERVAL - 20), -1 do
    frames[#frames + 1] = frame
  end
  frames[#frames + 1] = last
  frames[#frames + 1] = 0
  return frames
end

-- The last frame the engine alone decides: once a stack has died, the playback's PlayerStack marks its
-- panels dead the way a watched replay shows them, which a bare engine run does not
---@param track Track
---@return integer
local function lastEngineOnlyFrame(track)
  local last = track.recordedFrames
  for _, stack in ipairs(track.source.match.stacks) do
    if stack.game_over_clock and stack.game_over_clock > 0 then
      last = math.min(last, stack.game_over_clock)
    end
  end
  return last
end

---@param track Track
---@param label string
---@param count integer
local function assertSeeksMatchStraightRuns(track, label, count)
  local last = lastEngineOnlyFrame(track)
  local order = seekOrder(count, last)
  local unique, seen = {}, {}
  for _, frame in ipairs(order) do
    if not seen[frame] then
      seen[frame] = true
      unique[#unique + 1] = frame
    end
  end
  table.sort(unique)
  local expected = straightStates(track:getRecording().replay, unique)
  assert(difference(expected[0], expected[last], "state"), label .. ": the first and last frames differ, so a match means something")
  local started = love.timer.getTime()
  for _, frame in ipairs(order) do
    track:seek(frame)
    assert(track.frame == frame, label .. ": the track is on frame " .. track.frame .. " after seeking " .. frame)
    local found = difference(Recorder.capture(track:getClientMatch().engine), expected[frame], "state")
    assert(not found, label .. ": frame " .. frame .. " differs from a straight run at " .. tostring(found))
  end
  logger.info(string.format("%s: %d seeks over %d frames match straight runs, %.2fms a seek", label, #order, last,
                            (love.timer.getTime() - started) * 1000 / #order))
end

local function testARecordedMissionSeeksToAnyFrame()
  local puzzle = HeadlessMission.loadGameMissions()[1].puzzle
  local match = Match(puzzle:toPanelSource(false), puzzle:toGameMode().matchRules)
  match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
  local spec = {name = "Working copy", seats = {"working"}}
  local track = Track(spec, Recorder(spec, {match = match, puzzle = puzzle, level = 10}, nil, WORKING))
  track:update(math.huge)
  assert(track.status == "ready", "the mission recording is " .. track.status .. ": " .. tostring(track.failure))
  assert(track.result and (track.result.outcome == "solved" or track.result.outcome == "lost"), "a puzzle is solved or lost")
  assert(track.frameCount == track.recordedFrames and track.recordedFrames > 0)
  assert(#track:getRecording().keyframes == math.floor(track.recordedFrames / Recorder.KEYFRAME_INTERVAL) + 1,
         "a keyframe every " .. Recorder.KEYFRAME_INTERVAL .. " frames")
  assertSeeksMatchStraightRuns(track, "mission", 40)
end

local function testA3000FrameVersusGameSeeksToAnyFrame()
  local mode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS)
  local match = Match(GeneratorSource(20260927, true), mode.matchRules)
  local left = match:createStackWithSettings(LevelPresets.getModern(10), false, "controller")
  local right = match:createStackWithSettings(LevelPresets.getModern(10), false, "controller")
  match:addTarget(left, right)
  match:addTarget(right, left)
  local spec = {name = "Working copy vs champion", seats = {"working", "champion"}}
  local track = Track(spec, Recorder(spec, {match = match, seed = 20260927, level = 10, maxFrames = 3000}, nil, WORKING))
  local started = love.timer.getTime()
  track:update(math.huge)
  assert(track.status == "ready", "the versus recording is " .. track.status .. ": " .. tostring(track.failure))
  logger.info(string.format("versus recorded %d frames in %.1fs, result %s", track.recordedFrames,
                            love.timer.getTime() - started, track.result.outcome))
  assert(track.recordedFrames > 2 * 246, "long enough to seek past the rollback ring, got " .. track.recordedFrames)
  assertSeeksMatchStraightRuns(track, "versus", 40)
end

-- The first league replay on disk, nil when this machine has none
---@return string?
local function aLeagueReplay()
  local root = love.filesystem.getSaveDirectory() .. "/../panel-attack-league-left/replays"
  local pipe = io.popen("find '" .. root .. "' -name '*P?wins.json' 2>/dev/null | sort | head -1")
  local path = pipe and pipe:read("*l")
  if pipe then
    pipe:close()
  end
  return path ~= "" and path or nil
end

local function testAnOnlineReplayPlaysToItsRecordedWinnerAndSeeks()
  local path = aLeagueReplay()
  if not path then
    logger.info("no league replay on this machine; the replay test is skipped")
    return
  end
  local spec = {name = "recorded", seats = {"recorded", "recorded"}}
  local track = Track(spec, path)
  track:update(math.huge)
  assert(track.status == "ready", "the replay is " .. track.status .. ": " .. tostring(track.failure))
  local winner = tonumber(string.match(path, "P(%d)wins%.json$"))
  assert(track.result.outcome == "won" and track.result.winnerSeat == winner,
         string.format("%s: seat %s won, the file says P%d", path, tostring(track.result.winnerSeat), winner))
  assertSeeksMatchStraightRuns(track, "replay", 30)
end

local function testSeekingClampsToWhatIsRecorded()
  local puzzle = HeadlessMission.loadGameMissions()[2].puzzle
  local match = Match(puzzle:toPanelSource(false), puzzle:toGameMode().matchRules)
  match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
  local spec = {name = "Working copy", seats = {"working"}}
  local track = Track(spec, Recorder(spec, {match = match, puzzle = puzzle, level = 10}, nil, WORKING))
  track:update(0)
  assert(track.status == "recording" or track.status == "ready", track.status)
  track:seek(100000)
  assert(track.frame == track.recordedFrames, "a seek past the end stops on the last recorded frame")
  track:seek(-5)
  assert(track.frame == 0)
end

local function testAChallengeStageWithItsChallengerPlaysBack()
  local item = Catalog.find("challenge/1/1/1").item
  local spec = item.tracks[#item.tracks]
  local track = Track(spec, Recorder(spec, item.buildMatch(spec), nil, WORKING))
  track:update(0)
  track:seek(1)
  assert(track:getClientMatch(), "no playback: " .. tostring(track.playbackFailure))
  assert(#track:getClientMatch().stacks == 2, "the stage plays with its challenger")
end

local function testAPlanIsTheLatestAtOrBeforeTheFrame()
  local spec, setup, plans = {name = "t", seats = {"working"}}, {match = {}}, {{frame = 3}, {frame = 10}, {frame = 40}}
  local track = Track(spec, Recorder(spec, setup --[[@as MatchSetup]], nil, WORKING))
  track.source.recording.plans[1] = plans --[[@as PlanFrame[] ]]
  assert(track:findPlanAt(2, 1) == nil)
  assert(track:findPlanAt(3, 1).frame == 3)
  assert(track:findPlanAt(39, 1).frame == 10)
  assert(track:findPlanAt(4000, 1).frame == 40)
  assert(track:findPlanAt(10, 2) == nil)
end

testAPlanIsTheLatestAtOrBeforeTheFrame()
testSeekingClampsToWhatIsRecorded()
testAChallengeStageWithItsChallengerPlaysBack()
testARecordedMissionSeeksToAnyFrame()
testA3000FrameVersusGameSeeksToAnyFrame()
testAnOnlineReplayPlaysToItsRecordedWinnerAndSeeks()
