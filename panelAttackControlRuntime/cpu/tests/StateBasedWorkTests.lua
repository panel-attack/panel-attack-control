-- The work a decision does and what it allocates, counted by reaching into the state-based CPU: its module functions
-- wrapped to count their calls or replaced, the passes its boards are charged, and the release checks its boards are
-- built with. Dev tooling: the game's own tests keep to what each class shows from outside.
local CPU_MODULES = "common.engine.computerPlayers.StateBasedCPU."
local CpuSituations = require("common.tests.engine.CpuSituations")
local consts = require("common.engine.consts")
local Board = require(CPU_MODULES .. "Board")
local Census = require(CPU_MODULES .. "Census")
local Fall = require(CPU_MODULES .. "Fall")
local Hold = require(CPU_MODULES .. "Hold")
local Matches = require(CPU_MODULES .. "Matches")
local Move = require(CPU_MODULES .. "Move")
local MoveResolver = require(CPU_MODULES .. "MoveResolver")
local PanelRoute = require(CPU_MODULES .. "PanelRoute")
local PlanFinders = require(CPU_MODULES .. "PlanFinders")
local PotentialMatchLines = require(CPU_MODULES .. "PotentialMatchLines")
local Priority = require(CPU_MODULES .. "Priority")
local Health = require(CPU_MODULES .. "Health")
local Rise = require(CPU_MODULES .. "Rise")
local Survival = require(CPU_MODULES .. "Survival")
local Census = require(CPU_MODULES .. "Census")
local Outlook = require(CPU_MODULES .. "Outlook")
local CpuFixtures = require("common.tests.engine.StateBasedCPUFixtures")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

-- Challenge difficulty 1, stage 1, seed 20261432 at frame 468: a link of two popping on row 3 and a combo of seven
-- matched beside it. The decision read here held 154 plans to the rise in one stretch, about 4ms of a frame that ran
-- to 8.2ms.
local LINK_POPPING_BESIDE_A_COMBO = {
  level = 2, seed = 20261432, cursor = {4, 5},
  rows = {"000000", "000000", "000000", "000000", "000000", "000100", "500501", "303234", "131534", "522234", "131524", "522113"},
  rising = {"142534", "551Dd5", "a2332D", "43dD33"}, revealed = {"212514", "423425", "254312", "123534", "531315", "253123"},
  fields = {displacement = 15, rise_timer = 15.375, stop_time = 113, pre_stop_time = 68, chain_counter = 2, has_risen = true,
            manual_raise_yet = true, n_active_panels = 10, n_prev_active_panels = 10, panels_cleared = 4, rise_lock = true},
  speedUpIn = 432,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 2, col = 6, state = "matched", timer = 5, combo_index = 7, combo_size = 7},
    {row = 3, col = 2, state = "popped", timer = 18, chaining = true, combo_index = 1, combo_size = 3, stateChanged = true},
    {row = 3, col = 3, state = "popping", timer = 9, chaining = true, combo_index = 2, combo_size = 3},
    {row = 3, col = 4, state = "popping", timer = 18, chaining = true, combo_index = 3, combo_size = 3},
    {row = 3, col = 5, state = "matched", timer = 5, combo_index = 5, combo_size = 7},
    {row = 3, col = 6, state = "matched", timer = 5, combo_index = 6, combo_size = 7},
    {row = 4, col = 5, state = "matched", timer = 5, combo_index = 3, combo_size = 7},
    {row = 4, col = 6, state = "matched", timer = 5, combo_index = 4, combo_size = 7},
    {row = 5, col = 5, state = "matched", timer = 5, combo_index = 1, combo_size = 7},
    {row = 5, col = 6, state = "matched", timer = 5, combo_index = 2, combo_size = 7},
  },
  pieces = {},
  spent = {209, 189, 186, 183, 179, 94, 91, 88, 84, 81, 78, 73, 70, 65, 62},
}

-- Challenge difficulty 7, stage 12, seed 20263250 at frame 2010: a block of four rows clearing over the stack and a
-- link of three matched under it. The decision read here weighed 83 matches fired on the board the clear leaves, and
-- searching how long each could wait before routing any was most of a frame that ran to 12.7ms at 2035. A clear on offer
-- here cannot wait that long, so the matches are no longer searched at all. Cut with the game's displacement of 7, the
-- engine's copy finds 102 frames before the health, past the 90 a lookahead needs; with a displacement of 1 the rise tops
-- the stack out sooner, and the 78 frames left keep the decision in the hurry it was in.
local BLOCK_CLEARING_OVER_A_LINK = {
  seed = 20263250, cursor = {3, 3},
  rows = {"000000", "000000", "aaaaaa", "aaaaaa", "aaaaaa", "aaaaaa", "000040", "304040", "505015", "303056", "163313", "614445"},
  rising = {"546513", "a51F25", "6B54a6", "d6234A"}, revealed = {"645236", "312163", "634542", "425216", "543643", "631216"},
  fields = {displacement = 1, rise_timer = 4.5, speed = 34, stop_time = 64, pre_stop_time = 32, chain_counter = 2, has_risen = true,
            highestGarbageIdMatched = 1, manual_raise_yet = true, metalPanelsQueued = 1, n_active_panels = 27,
            n_prev_active_panels = 27, panels_cleared = 48, rise_lock = true},
  speedUpIn = 690,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 1, col = 3, state = "matched", timer = 11, chaining = true, combo_index = 1, combo_size = 3},
    {row = 1, col = 4, state = "matched", timer = 11, chaining = true, combo_index = 2, combo_size = 3},
    {row = 1, col = 5, state = "matched", timer = 11, chaining = true, combo_index = 3, combo_size = 3},
    {row = 7, col = 1, state = "matched", timer = 10, color = 1, height = 3, initial_time = 227, pop_index = 6, pop_time = 126,
     y_offset = -1},
    {row = 7, col = 2, state = "matched", timer = 10, color = 5, height = 3, initial_time = 227, pop_index = 5, pop_time = 133,
     y_offset = -1},
    {row = 7, col = 3, state = "matched", timer = 10, color = 2, height = 3, initial_time = 227, pop_index = 4, pop_time = 140,
     y_offset = -1},
    {row = 7, col = 4, state = "matched", timer = 10, color = 5, height = 3, initial_time = 227, pop_index = 3, pop_time = 147,
     y_offset = -1},
    {row = 7, col = 5, state = "matched", timer = 10, color = 1, height = 3, initial_time = 227, pop_index = 2, pop_time = 154,
     y_offset = -1},
    {row = 7, col = 6, state = "matched", timer = 10, color = 4, height = 3, initial_time = 227, pop_index = 1, pop_time = 161,
     y_offset = -1},
    {row = 8, col = 1, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 84, y_offset = 0},
    {row = 8, col = 2, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 91, y_offset = 0},
    {row = 8, col = 3, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 98, y_offset = 0},
    {row = 8, col = 4, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 9, pop_time = 105, y_offset = 0},
    {row = 8, col = 5, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 8, pop_time = 112, y_offset = 0},
    {row = 8, col = 6, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 7, pop_time = 119, y_offset = 0},
    {row = 9, col = 1, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 42, y_offset = 1},
    {row = 9, col = 2, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 49, y_offset = 1},
    {row = 9, col = 3, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 56, y_offset = 1},
    {row = 9, col = 4, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 63, y_offset = 1},
    {row = 9, col = 5, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 70, y_offset = 1},
    {row = 9, col = 6, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 77, y_offset = 1},
    {row = 10, col = 1, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 0, y_offset = 2},
    {row = 10, col = 2, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 7, y_offset = 2},
    {row = 10, col = 3, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 14, y_offset = 2},
    {row = 10, col = 4, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 21, y_offset = 2},
    {row = 10, col = 5, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 28, y_offset = 2},
    {row = 10, col = 6, state = "matched", timer = 10, height = 3, initial_time = 227, pop_index = 10, pop_time = 35, y_offset = 2},
  },
  pieces = {{width = 6, height = 2, isChain = true, growing = true, earned = -134}, {width = 5, height = 1, waiting = true},
            {width = 3, height = 1, waiting = true}, {width = 3, height = 1, waiting = true}},
  spent = {529, 524, 520, 511, 507, 502, 497, 493, 488, 483, 480, 475, 252, 248, 245, 242, 239, 235, 230, 227, 222, 186, 181, 158,
           140, 137, 132, 129, 124, 120, 117, 114, 111, 106, 101},
}

-- Time enough in hand that most plans can wait as long as a search looks.
local LONG_IN_HAND = 300

---The board of LINK_POPPING_BESIDE_A_COMBO with the rise read onto it, the plans its fresh matches offer, and the stack.
---@return SbBoard board
---@return SbMoveSequence[] plans
---@return table stack
local function offeredPlans()
  local _, stack = CpuSituations.encodedMatch(LINK_POPPING_BESIDE_A_COMBO)
  local board = Board.fromStack(stack)
  Rise.read(board, stack, consts.SPEED_TO_RISE_TIME[stack.speed])
  local plans = Matches.find(board, Board.noPause)
  assert(#plans >= 10 and board.risesIn, string.format("the board offers %d fresh matches, rising in %s, where it offers a score"
                                                       .. " held to the rise", #plans, tostring(board.risesIn)))

  return board, plans, stack
end

---A reading of the board for the finders at the start of its decision, with nothing falling.
---@param board SbBoard
---@param stack table
---@return SbDecisionReading
local function readingOf(board, stack)
  return {board = board, falling = {}, cursor = {row = stack.cur_row, col = stack.cur_col}, pause = Board.noPause,
          pacing = {seed = PanelRoute.pacing().seed}, elapsed = function()
            return 0
          end}
end

---The calls a module's function gets while `run` runs; where `key` is given, only the calls it gives a key for, each key
---once. The function is put back after.
---@param module table
---@param name string
---@param run fun()
---@param key (fun(...): any)?
---@return integer calls
local function callsTo(module, name, run, key)
  local original, calls, seen = module[name], 0, {}
  module[name] = function(...)
    local counted = not key or key(...)
    if counted ~= nil and not seen[counted] then
      calls = calls + 1
      if key then
        seen[counted] = true
      end
    end
    return original(...)
  end
  local ok, err = pcall(run)
  module[name] = original
  assert(ok, err)

  return calls
end

local function testAPlanWithNoSwapInTheTwoLowestRowsIsHeldToTheRiseWithoutWalkingItsSwaps()
  local board, plans = offeredPlans()
  local low = 0
  for _, plan in ipairs(plans) do
    for _, move in ipairs(plan.moves) do
      if move.row <= 2 and move.fromCol ~= move.toCol then
        low = low + 1
        break
      end
    end
  end
  local walked = callsTo(Move, "nextSwap", function()
    Rise.hold(plans, board)
  end, function(moves, index)
    return index == 0 and moves or nil
  end)
  assert(low < #plans and walked <= low, string.format("holding %d plans to the rise walked the swaps of %d, where only the %d"
                                                       .. " with a swap in the two lowest rows can line up a match the rise's"
                                                       .. " columns do not show", #plans, walked, low))
end

local function testTheMatchesFiredAfterThePopAreNotTimedBesideAClearThatCannotWait()
  local situation = BLOCK_CLEARING_OVER_A_LINK
  local match, stack, opponent = CpuSituations.encodedMatch(situation)
  CpuSituations.seat("StateBasedCPU", match, stack, opponent, situation)
  local latestToFire, asked = PlanFinders.latestToFire, nil
  PlanFinders.latestToFire = function(reading, plans, time, since)
    asked = asked or #plans
    return latestToFire(reading, plans, time, since)
  end
  local cutAt = stack.clock
  local ok, err = pcall(function()
    while stack.clock < cutAt + 60 and not match:hasEnded() do
      match:run()
    end
  end)
  PlanFinders.latestToFire = latestToFire
  assert(ok, err)
  assert(not asked, string.format("challenge 7 stage 12 seed 20263250 frame 2010: beside a clear on offer that cannot wait,"
                                  .. " how long each of %s matches fired on the board the pop leaves could wait was searched",
                                  tostring(asked)))
end

local function testALongestWaitMarksItsPlansMatchOnce()
  local board, plans, stack = offeredPlans()
  local time = Health.timeWith(LONG_IN_HAND, stack)
  local searches = 0
  local marked = callsTo(Priority, "withItsMatch", function()
    searches = callsTo(PlanFinders, "heldUntilItStands", function()
      PlanFinders.latestToFire(readingOf(board, stack), plans, time, 0)
    end, function(_, _, pressedAt)
      return pressedAt
    end)
  end)
  assert(marked <= searches, string.format("%d frames in hand: the latest of %d fired matches marked a match %d times over %d"
                                           .. " searches, where holding the presses moves when they are pressed, not which",
                                           LONG_IN_HAND, #plans, marked, searches))
end

local function testTheLastFrameAMatchWaitsWalksOnlyThePlansThatCouldComeOutLater()
  local board, plans, stack = offeredPlans()
  local time = Health.timeWith(LONG_IN_HAND, stack)
  local alone = 0
  for _, plan in ipairs(plans) do
    alone = alone + callsTo(Survival, "diesAt", function()
      PlanFinders.lastFrameAMatchWaits(readingOf(board, stack), time, 0, {plan})
    end)
  end
  local together = callsTo(Survival, "diesAt", function()
    PlanFinders.lastFrameAMatchWaits(readingOf(board, stack), time, 0, plans)
  end)
  assert(together < alone, string.format("%d frames in hand: the last frame any of %d matches waits until walked %d waits, as"
                                         .. " many as walking each alone (%d), where a plan that cannot come out later than"
                                         .. " one walked already is not walked", LONG_IN_HAND, #plans, together, alone))
end

local function testPlansHeldToTheFallAgainOnTheSameBoardResolveNoBoard()
  local board, plans = offeredPlans()
  local clearing = Fall.clearingCells(board)
  assert(board.fallsIn, "the board has a fall to hold its plans to")
  Hold.beforeFall(plans, board, clearing)
  local resolved = callsTo(MoveResolver, "resolve", function()
    Hold.beforeFall(plans, board, clearing)
  end)
  assert(resolved == 0, string.format("challenge 1 stage 1 seed 20261432 frame 468: holding %d plans to the fall a second time on"
                                      .. " the board they were held on resolved %d boards, where a hold only lowers what it held",
                                      #plans, resolved))
end

local function testPlansHeldToTheFallAgainAreChargedAsTheFirstHoldWas()
  local board, plans = offeredPlans()
  local clearing = Fall.clearingCells(board)
  local before = Board.passes
  Hold.beforeFall(plans, board, clearing)
  local first = Board.passes - before
  before = Board.passes
  Hold.beforeFall(plans, board, clearing)
  local again = Board.passes - before
  assert(first > 0 and again == first, string.format("challenge 1 stage 1 seed 20261432 frame 468: holding %d plans to the fall"
                                                     .. " charged %d passes and %d the second time, where the decision yields"
                                                     .. " on the passes and has to yield where it did", #plans, first, again))
end

-- Three 1s a swap from matching, under a stack of rows that never match: the swap at row 1 column 3 makes them.
local ROWS = {"000000", "000000", "000000", "000000", "000000", "000000", "000000", "343434", "121212", "343434",
              "565656", "112145"}

---A one-player match past its countdown with ROWS on the board, the cursor at row 1 column 1.
---@return Match match
---@return Stack stack
local function matchOnTheRows()
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
  local match = Match(GeneratorSource(1, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(CpuSituations.LEVEL), false, "controller")
  stack:setMaxRunsPerFrame(1)
  match:start()
  for _ = 1, consts.COUNTDOWN_START + consts.COUNTDOWN_LENGTH + 1 do
    stack:receiveConfirmedInput(KeyDataEncoding.idle)
    stack:run()
  end
  CpuSituations.setBoard(stack, ROWS)
  stack.cur_row, stack.cur_col = 1, 1
  stack.stop_time = 600

  return match, stack
end

---The presses that walk to the swap and make it.
---@return string[]
local function theSwap()
  return CpuSituations.swapInputs({1, 1}, {1, 3}, 2)
end

local function testEachFrameOfTheCopyIsChargedAsPasses()
  local match, stack = matchOnTheRows()
  local passes, frames = Board.passes, 0
  Outlook.new(match, stack):afterTheQueue(theSwap(), function()
    frames = frames + 1
  end)
  assert(frames > 0 and Board.passes - passes == Outlook.FRAME_PASSES * frames,
         string.format("%d passes for %d frames", Board.passes - passes, frames))
end

-- What a decision asks of every board it looks at is asked tens of thousands of times a game. Asked a thousand times
-- with the collector stopped, each leaves nothing behind but what it hands back. The release checks keep a record of each
-- board handed out, so they are off while it is measured.
---@param ask fun()
---@return number kilobytes
local function allocatedByAThousand(ask)
  ask()
  -- LuaJIT's compiler allocates as it records a trace; what is measured is what the code itself leaves behind.
  if jit then
    jit.off()
  end
  collectgarbage()
  collectgarbage("stop")
  local before = collectgarbage("count")
  for _ = 1, 1000 do
    ask()
  end
  local kilobytes = collectgarbage("count") - before
  collectgarbage("restart")
  if jit then
    jit.on()
  end

  return kilobytes
end

-- A fall is projected for every candidate a chain is looked for under, on a board out of the pool: where each cell
-- stood before the fall was a grid made new on it every time, and the board counted a second time beside it.
local function testProjectingAFallAndCountingABoardAllocateNothing()
  local board = CpuFixtures.parse({"######", "040602", "064303", "444504"})
  local matched = MoveResolver.resolve(board, {})
  local clearing = Fall.clearingCells(matched)
  local sum = 0
  Board.CHECKS_RELEASED = false
  local projecting = allocatedByAThousand(function() Board.release(Fall.project(matched, clearing)) end)
  local counting = allocatedByAThousand(function() sum = sum + #Census.of(board).colors end)
  Board.CHECKS_RELEASED = true
  assert(projecting < 64, string.format("projecting a fall allocates nothing but the pool's own list, not %.0fKB a thousand", projecting))
  assert(counting < 64, string.format("counting a board again allocates nothing, not %.0fKB a thousand", counting))
end

-- The actions a board's lines offer are built a candidate at a time - a way to fill each cell, the walks that set a
-- line up, the repairs behind each walk - and most candidates are passed over or are an action already held. Every one
-- was lists and moves made new. What is left is what is handed back: the actions, their moves, and the index.
local function testBuildingTheActionsOfAnOpeningAllocatesWhatItHandsBack()
  local opening = CpuFixtures.parse({
    "000000", "000000", "000000", "000000", "000000",
    "040602", "064303", "632504", "323451", "261434", "315453", "652345",
  })
  local openingCount = Census.of(opening)
  local carried = Matches.selectLines(opening, openingCount, Matches.potentialLines(opening, openingCount))
  Board.CHECKS_RELEASED = false
  local building = allocatedByAThousand(function()
    for _, action in ipairs(Matches.actionsFrom(opening, openingCount, carried)) do
      Board.release(action.board)
    end
  end)
  Board.CHECKS_RELEASED = true
  PotentialMatchLines.giveBackAll(carried)
  assert(building < 40000,
         string.format("building the actions of an opening allocates what it hands back, not %.0fKB a thousand", building))
end

testAPlanWithNoSwapInTheTwoLowestRowsIsHeldToTheRiseWithoutWalkingItsSwaps()
testTheMatchesFiredAfterThePopAreNotTimedBesideAClearThatCannotWait()
testALongestWaitMarksItsPlansMatchOnce()
testTheLastFrameAMatchWaitsWalksOnlyThePlansThatCouldComeOutLater()
testPlansHeldToTheFallAgainOnTheSameBoardResolveNoBoard()
testPlansHeldToTheFallAgainAreChargedAsTheFirstHoldWas()
testEachFrameOfTheCopyIsChargedAsPasses()
testProjectingAFallAndCountingABoardAllocateNothing()
testBuildingTheActionsOfAnOpeningAllocatesWhatItHandsBack()
