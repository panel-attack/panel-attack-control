local KeyDataEncoding = require("common.data.KeyDataEncoding")
local Puzzle = require("common.engine.Puzzle")
local demoMatch = require("tools.panelAttackControlRuntime.scripts.glossary.demoMatch")
local filming = require("tools.panelAttackControlRuntime.scripts.lib.filming")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

-- a board one row short of the top that keeps rising, nothing on it able to match
local function risingBoard()
  return Puzzle({
    puzzleType = Puzzle.PUZZLE_TYPES.clear,
    stack = string.rep("9", 6 * 11),
    panelBuffer = string.rep("9", 6 * 20),
    startTiming = Puzzle.START_TIMINGS.immediately,
  })
end

---@return boolean ended whether the match ended within the frames
local function playFor(match, frames)
  local engine = match.stacks[1].engine
  for _ = 1, frames do
    if match.engine:hasEnded() then
      return true
    end
    engine:receiveConfirmedInput(KeyDataEncoding.idle)
    match:run()
  end
  return match.engine:hasEnded()
end

-- Just what the watcher reads off an engine: its signals, its clock and what holds its stack still.
local function stillEngine()
  local engine = {clock = 0, stop_time = 0, pre_stop_time = 0, shake_time = 0, rise_lock = false, health = 3, handlers = {}}
  function engine:connectSignal(name, _, handler)
    self.handlers[name] = handler
  end
  function engine:runFrame()
    self.clock = self.clock + 1
    if self.handlers.finishedRun then
      self.handlers.finishedRun()
    end
  end
  return engine
end

local function risesIn(watcher)
  local frames = {}
  for _, noted in ipairs(watcher.events) do
    if noted.event == "rise" then
      frames[#frames + 1] = noted.frame
    end
  end
  return frames
end

-- a clip about stop time ends once the stack moves again, so the watcher says when that is
local function testTheFrameAHeldStackStartsRisingAgainIsNoted()
  local engine = stillEngine()
  local watcher = demoMatch.watch(engine)
  engine.stop_time = 2
  engine:runFrame()
  engine.stop_time = 0
  engine:runFrame()
  engine:runFrame()

  local rises = risesIn(watcher)
  assert(#rises == 1 and rises[1] == 2, table.concat(rises, ","))
end

-- a swap or a fall locks rising while it moves, but the clip ends after stop and shake time, not
-- after the next swap
local function testASwapThatLocksRisingIsNotNotedAsTheStackRising()
  local engine = stillEngine()
  local watcher = demoMatch.watch(engine)
  engine.rise_lock = true
  engine:runFrame()
  engine.rise_lock = false
  engine:runFrame()

  assert(#risesIn(watcher) == 0, table.concat(risesIn(watcher), ","))
end

local function testStopTimeEndingWhileASwapLocksRisingIsNotedWhenTheStopEnds()
  local engine = stillEngine()
  local watcher = demoMatch.watch(engine)
  engine.stop_time = 2
  engine:runFrame()
  engine.stop_time = 0
  engine.rise_lock = true
  engine:runFrame()
  engine.rise_lock = false
  engine:runFrame()

  local rises = risesIn(watcher)
  assert(#rises == 1 and rises[1] == 2, table.concat(rises, ","))
end

local function testAStackNothingHeldIsNeverNotedRising()
  local engine = stillEngine()
  local watcher = demoMatch.watch(engine)
  engine:runFrame()
  engine:runFrame()

  assert(#risesIn(watcher) == 0)
end

-- a board that runs out of health loses the way a game's does, so a film shows its health bar
-- emptying and the stack dying rather than the bar going on shrinking below its frame
local function testADemoEndsWhenItsBoardRunsOutOfHealth()
  quietLogging.runQuietly(function()
    local match = demoMatch.start(risingBoard(), {})
    assert(playFor(match, 1200), "a demo did not end when its board ran out of health")
  end)
end

-- a match whose run ends after the given frame, filmed with the options, by the frame files written
local function filmEndingMatch(endsOn, options)
  local clock, ended = 0, false
  local engine = {clock = 0, setMaxRunsPerFrame = function() end, receiveConfirmedInput = function() end}
  local match = {stacks = {{engine = engine}}, engine = {hasEnded = function() return ended end}}
  function match:run()
    clock = clock + 1
    engine.clock = clock
    ended = clock >= endsOn
  end
  local captured = {}
  local capture = filming.captureFrame
  filming.captureFrame = function(_, path)
    captured[#captured + 1] = path
  end
  local ok, problem = pcall(filming.record, match, string.rep(KeyDataEncoding.idle, 10), "capture/test", options)
  filming.captureFrame = capture
  assert(ok, problem)
  return captured
end

-- the board the game shows once a stack has lost is the point of a film about losing
local function testAMatchThatEndsIsFilmedOnceMorePastItsEnd()
  local captured = filmEndingMatch(3, {withEndFrame = true})

  assert(#captured == 4, #captured .. " frames filmed")
  assert(captured[4] == "capture/test/00003.png", captured[4])
end

local function testAFilmNotAskingForTheEndFrameStopsAtTheLastFramePlayed()
  local captured = filmEndingMatch(3)

  assert(#captured == 3, #captured .. " frames filmed")
end

local function testAMatchEndingOnTheLastFrameAskedForIsNotFilmedPastIt()
  local captured = filmEndingMatch(3, {withEndFrame = true, to = 3})

  assert(#captured == 3, #captured .. " frames filmed")
  assert(captured[3] == "capture/test/00002.png", captured[3])
end

-- a clip about health plays where health lasts long enough to watch it drain
local function testAClipPlaysAtTheLevelItNames()
  quietLogging.runQuietly(function()
    local match = demoMatch.start(risingBoard(), {level = 5})
    local levelData = match.stacks[1].engine.levelData
    assert(levelData.maxHealth == 51, tostring(levelData.maxHealth))
  end)
end

local function testAClipNamingNoLevelPlaysAtTheDemoLevel()
  quietLogging.runQuietly(function()
    local match = demoMatch.start(risingBoard(), {})
    local levelData = match.stacks[1].engine.levelData
    assert(levelData.maxHealth == 1, tostring(levelData.maxHealth))
  end)
end

-- every clip shows its board on the left, as player 1, the attack engine's sender on the right
local function testAClipWithAttacksDrawsItsBoardOnTheLeft()
  quietLogging.runQuietly(function()
    local attacks = {delayBeforeRepeat = 100000, attackPatterns = {{chain = {20}, chainEndTime = 35}}}
    local match = demoMatch.start(risingBoard(), {attacks = attacks})
    assert(match.stacks[1].renderIndex == 1, tostring(match.stacks[1].renderIndex))
  end)
end

testTheFrameAHeldStackStartsRisingAgainIsNoted()
testAStackNothingHeldIsNeverNotedRising()
testASwapThatLocksRisingIsNotNotedAsTheStackRising()
testStopTimeEndingWhileASwapLocksRisingIsNotedWhenTheStopEnds()
testADemoEndsWhenItsBoardRunsOutOfHealth()
testAMatchThatEndsIsFilmedOnceMorePastItsEnd()
testAFilmNotAskingForTheEndFrameStopsAtTheLastFramePlayed()
testAMatchEndingOnTheLastFrameAskedForIsNotFilmedPastIt()
testAClipPlaysAtTheLevelItNames()
testAClipNamingNoLevelPlaysAtTheDemoLevel()
testAClipWithAttacksDrawsItsBoardOnTheLeft()
