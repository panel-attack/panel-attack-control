-- The CPU folder under common/engine/computerPlayers whose plans these tests capture.
local CPU = "StateBasedCPU"
local PlanCapture = require("tools.panelAttackControlRuntime.debugger.PlanCapture")
local PlanOverlay = require("tools.panelAttackControlRuntime.debugger.PlanOverlay")
local PuzzleSet = require("client.src.PuzzleSet")
local Match = require("common.engine.Match")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local Priority = require("common.engine.computerPlayers." .. CPU .. ".Priority")

local BUILT_MISSIONS = "tools/panelAttackControlRuntime/useCases/BuiltMissions.json"

-- bridge#1 of the CPU missions: a clear under a block that takes the CPU a few decisions and four swaps
local function seatCpuOnAClearPuzzle()
  local bridge = PuzzleSet.loadFromFile(BUILT_MISSIONS)[1]
  assert(bridge.setName == "bridge", "the first CPU mission set is bridge")
  local puzzle = bridge.puzzles[1]
  local gameMode = puzzle:toGameMode()
  local match = Match(puzzle:toPanelSource(false), gameMode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
  match:start()
  local cpu = ComputerPlayer.load(CPU, stack, match)
  match.computerPlayers[1] = cpu
  cpu.strict = false

  return match, stack, cpu
end

local function describeSwaps(swaps)
  local out = {}
  for index, swap in ipairs(swaps) do
    out[index] = string.format("r%d c%d +%d", swap.row, swap.col, swap.at)
  end

  return table.concat(out, ", ")
end

-- Plays the puzzle out with a capture after every frame, holding each swap the route claims to where the cursor is when it goes out
local function recordsEveryDecisionAndItsRoute()
  local match, stack, cpu = seatCpuOnAClearPuzzle()
  PlanCapture.attach(cpu)
  assert(type(cpu.implementation.alternativesListener) == "function", "attach sets the CPU's alternatives listener")
  local plans, latest = {}, nil
  local swapsChecked, swapsMissed, frames, missed = 0, 0, 0, {}
  for _ = 1, 1500 do
    local swapsBefore = stack.swapCount or 0
    match:run()
    frames = frames + 1
    local plan = PlanCapture.capture(cpu, stack, stack.clock, 1)
    if plan then
      plans[#plans + 1] = plan
      latest = plan
    end
    if latest and (stack.swapCount or 0) > swapsBefore then
      local routed = false
      for _, swap in ipairs(latest.route.swaps) do
        if latest.frame + swap.at == stack.clock and swap.row == stack.cur_row and swap.col == stack.cur_col then
          routed = true
        end
      end
      if routed then
        swapsChecked = swapsChecked + 1
      else
        swapsMissed = swapsMissed + 1
        missed[#missed + 1] = string.format("swap at %d cursor r%d c%d, plan of %d decided %s swaps %s", stack.clock, stack.cur_row,
                                            stack.cur_col, latest.frame, tostring(latest.decided), describeSwaps(latest.route.swaps))
      end
    end
    if stack:game_ended() then
      break
    end
  end
  assert(stack:checkGameWin() == true, string.format("the CPU clears bridge#1: ended %s at frame %d after %d swaps",
                                                    tostring(stack:game_ended()), stack.clock, stack.swapCount or 0))
  assert(#plans > 0 and #plans < frames, "a plan is captured when it changes, not every frame: " .. #plans .. " of " .. frames)

  local decided, withSwaps, passedOver = 0, 0, 0
  for _, plan in ipairs(plans) do
    assert(plan.seat == 1 and type(plan.mode) == "string" and type(plan.stopTime) == "number")
    if plan.decided then
      decided = decided + 1
      local picks = 0
      for _, alternative in ipairs(plan.alternatives) do
        assert(type(alternative.name) == "string" and alternative.moves >= 0 and alternative.garbage >= 0)
        picks = picks + (alternative.picked and 1 or 0)
      end
      assert(picks <= 1, "at most one ranked plan is the pick")
      for _, alternative in ipairs(plan.alternatives) do
        if alternative.picked then
          break
        end
        if picks == 1 then
          assert(alternative.reason and alternative.reason:find("^passed over: %a"), "a plan above the pick says why it was passed over: "
                 .. tostring(alternative.reason))
          passedOver = passedOver + 1
        end
      end
    end
    for _, swap in ipairs(plan.route.swaps) do
      assert(swap.row >= 1 and swap.row <= stack.height and swap.col >= 1 and swap.col < stack.width, "a swap is on the board")
      withSwaps = withSwaps + 1
    end
    if plan.expectedBoard then
      local rows = PlanOverlay.rowsOf(plan.expectedBoard)
      assert(#rows >= 12 and #rows[1].colors == 6 and #rows[1].clearing == 6, "the expected board is a whole snapshot")
    end
  end
  assert(decided > 0, "decisions are captured through the listener")
  assert(withSwaps > 0, "routes carry swaps")
  assert(swapsChecked > 0 and swapsMissed == 0, string.format("every swap made was routed on its frame and cell: %d made as routed, %d not",
                                                               swapsChecked, swapsMissed) .. "\n" .. table.concat(missed, "\n"))
  local lines = PlanOverlay.linesOf(plans[1])
  assert(#lines >= 5 and string.find(lines[2], "Mode", 1, true), "the panel names the mode")

  return string.format("bridge#1 won at frame %d: %d plans captured over %d frames, %d decided, %d swaps made as routed, "
                       .. "%d plans above a pick with their reason", stack.clock, #plans, frames, decided, swapsChecked, passedOver)
end

-- A capture that changes nothing returns nil, and a CPU that is not the state-based one still gets its route read
local function degradesForAPlainCpu()
  local stack = {cur_row = 5, cur_col = 2, top_cur_row = 11, height = 12, width = 6, stop_time = 0, pre_stop_time = 0}
  local cpu = {plannedInputs = {KeyDataEncoding.right, KeyDataEncoding.up, KeyDataEncoding.swap}}
  local plan = PlanCapture.capture(cpu, stack, 100, 2)
  assert(plan and #plan.route.swaps == 1, "a queue of presses is read as a route")
  local swap = plan.route.swaps[1]
  assert(swap.row == 6 and swap.col == 3 and swap.at == 3, "the swap is where the walk leaves the cursor, three frames on")
  assert(#plan.route.cursorPath == 3 and #plan.alternatives == 0 and plan.expectedBoard == nil and not plan.decided)

  table.remove(cpu.plannedInputs, 1)
  stack.cur_col = 3
  assert(PlanCapture.capture(cpu, stack, 101, 2) == nil, "a press walking off the head as routed is no change")
  stack.cur_row = 6
  assert(PlanCapture.capture(cpu, stack, 102, 2) ~= nil, "the cursor moving off the route, as a rising row moves it, is a change")
end

-- The shortlist names why it passed over each plan it looked at: no route, too many swaps, too many presses
local function shortlistSaysWhyAPlanWasPassedOver()
  local noRoute = {name = "noRoute", moves = {{}}, swaps = 1}
  local tooManySwaps = {name = "tooManySwaps", moves = {{}, {}, {}}, swaps = 3}
  local tooManyPresses = {name = "tooManyPresses", moves = {{}}, swaps = 1}
  local standStill = {name = "standStill", moves = {}, swaps = 0}
  local presses = {[tooManyPresses] = {KeyDataEncoding.swap, KeyDataEncoding.up, KeyDataEncoding.swap}}
  local function route(answer)
    return presses[answer], {}, presses[answer] and {1, 3}
  end
  -- The allowance has one press left and no wait brings more: a plan of more presses is never affordable.
  local function affords(_, inputs)
    return #inputs <= 1 and 0 or nil
  end
  local passedOver = {}
  local kept = Priority.shortlist({noRoute, tooManySwaps, tooManyPresses, standStill}, route,
                                  {swapsLeft = 2, affords = affords, passedOver = passedOver})
  assert(kept[1] and kept[1].answer == standStill, "standing still is kept after every move was passed over")
  assert(passedOver[noRoute] == "no route the board allows", tostring(passedOver[noRoute]))
  assert(passedOver[tooManySwaps] == "more swaps than the puzzle has left", tostring(passedOver[tooManySwaps]))
  assert(passedOver[tooManyPresses] == "more presses than the allowance has left", tostring(passedOver[tooManyPresses]))
  assert(passedOver[standStill] == nil, "the plan kept has no reason")
end

local function snapshotsAPooledBoard()
  local board = {height = 2, width = 2, cells = {{{color = 1}, {color = 2, matching = true}}, {{color = 0}, {isGarbage = true, color = 9}}}}
  assert(PlanCapture.snapshotOf(board) == "0#/12|../.c", "rows top first, then the clearing marks")
end

local function outlinesEachGarbageBlock()
  local garbage = function(block, metal)
    return {isGarbage = true, color = 9, block = block, metal = metal}
  end
  local board = {height = 3, width = 3, cells = {
    {garbage("a"), garbage("a"), garbage("a")},
    {garbage("a"), garbage("a"), garbage("a")},
    {{color = 1}, garbage("m", true), garbage("m", true)},
  }}
  local blocks = PlanCapture.blocksOf(board)
  table.sort(blocks, function(a, b) return a.top < b.top end)
  assert(#blocks == 2, "one outline per block, got " .. #blocks)
  local metal, wide = blocks[1], blocks[2]
  assert(metal.top == 1 and metal.left == 2 and metal.width == 2 and metal.height == 1 and metal.metal, "the metal block on the top row")
  assert(wide.top == 2 and wide.left == 1 and wide.width == 3 and wide.height == 2 and not wide.metal, "the two-row block under it")
end

local function containsLine(lines, text)
  for _, line in ipairs(lines) do
    if string.find(line, text, 1, true) then
      return true
    end
  end
  return false
end

local function carriedOverPlanListsTheRankingItCameFrom()
  local decision = {frame = 189, seat = 1, decided = true, readAt = 189, mode = "attack", alternatives = {
    {name = "chain plan", moves = 5, garbage = 12, chain = 2, combo = 0, picked = true},
    {name = "matches plan", moves = 2, garbage = 0, chain = 1, combo = 3, reason = "less garbage"},
  }}
  local carried = {frame = 219, seat = 1, decided = false, mode = "attack", alternatives = {}, route = {}}
  local lines = PlanOverlay.linesOf(carried, decision)
  assert(containsLine(lines, "Ranked at frame 189"), "names the decision the plan came from")
  assert(containsLine(lines, "*1. chain plan"), "stars the plan picked then")
  assert(containsLine(lines, "less garbage"), "keeps why the others were passed over")
end

local function aCpuThatNeverRanksSaysSo()
  local carried = {frame = 219, seat = 1, decided = false, mode = "attack", alternatives = {}, route = {}}
  assert(containsLine(PlanOverlay.linesOf(carried, nil), "does not report its ranking"), "says the CPU gives no ranking")
end

local function eachRankedPlanCarriesItsSwapsAndBoard()
  local stack = {cur_row = 5, cur_col = 2, top_cur_row = 11, height = 12, width = 6, stop_time = 0, pre_stop_time = 0}
  local cpu = {plannedInputs = {}}
  PlanCapture.attach(cpu)
  local board = {height = 2, width = 3, cells = {{{color = 1}, {color = 2}, {color = 3}}, {{color = 0}, {color = 0}, {color = 0}}}}
  local slide = {name = "slide", moves = {{row = 1, fromCol = 1, toCol = 3}, {row = 2, fromCol = 3, toCol = 2}}, board = board,
                 worth = {garbage = 0, chain = 1, combo = 3}}
  local wait = {name = "wait", moves = {}}
  cpu.alternativesListener({slide, wait}, {answer = slide}, {rankMode = "attack"}, {})
  local plan = PlanCapture.capture(cpu, stack, 100, 1)
  local swaps = plan.alternatives[1].swaps
  assert(#swaps == 3, "a slide over two columns is two swaps, then the move back is one, got " .. #swaps)
  assert(swaps[1].row == 1 and swaps[1].col == 1 and swaps[2].col == 2, "the slide right swaps at columns 1 and 2")
  assert(swaps[3].row == 2 and swaps[3].col == 2, "the move left from 3 to 2 swaps at column 2")
  assert(plan.alternatives[1].expectedBoard == "000/123|.../...", tostring(plan.alternatives[1].expectedBoard))
  assert(#plan.alternatives[2].swaps == 0 and plan.alternatives[2].expectedBoard == nil, "a plan with no board has no ghost")
end

local function previewingARankedPlanShowsItsSwapsAndBoard()
  local alternative = {name = "slide", swaps = {{row = 1, col = 1}}, expectedBoard = "1|.", expectedBlocks = {}}
  local preview = PlanOverlay.previewOf(alternative, {frame = 189, seat = 1})
  assert(preview.frame == 189 and preview.route.swaps[1].col == 1, "arrows of the previewed plan, from its decision's frame")
  assert(preview.expectedBoard == "1|." and preview.expectedBlocks == alternative.expectedBlocks, "the previewed plan's board")
end

local function rankedLinesSayWhichPlanTheyBelongTo()
  local decision = {frame = 189, seat = 1, decided = true, alternatives = {
    {name = "chain plan", moves = 5, garbage = 12, chain = 2, combo = 0, picked = true},
    {name = "matches plan", moves = 2, garbage = 0, chain = 1, combo = 3, reason = "less garbage"},
  }}
  local lines, owners = PlanOverlay.linesOf({frame = 219, decided = false, route = {}}, decision)
  for index, line in ipairs(lines) do
    if string.find(line, "chain plan", 1, true) then
      assert(owners[index] == 1, "the first plan's line")
    elseif string.find(line, "less garbage", 1, true) then
      assert(owners[index] == 2, "the second plan's reason")
    elseif string.find(line, "Mode", 1, true) then
      assert(owners[index] == nil, "a line about the situation belongs to no plan")
    end
  end
end

local function aDecisionThatPicksNothingHasNoPlanOrBoard()
  local stack = {cur_row = 5, cur_col = 2, top_cur_row = 11, height = 12, width = 6, stop_time = 0, pre_stop_time = 0}
  local stale = {height = 1, width = 2, cells = {{{color = 1}, {color = 2}}}}
  local cpu = {plannedInputs = {}, plannedBoard = stale, mode = "attack"}
  PlanCapture.attach(cpu)
  cpu.alternativesListener({}, nil, {rankMode = "defendConserveNoTime"}, {})
  local plan = PlanCapture.capture(cpu, stack, 100, 1)
  assert(plan.noPlan and plan.expectedBoard == nil and plan.expectedBlocks == nil, "the last plan's board is not this decision's")
  cpu.mode = "defendConserve"
  local later = PlanCapture.capture(cpu, stack, 101, 1)
  assert(later.noPlan and later.expectedBoard == nil, "still no plan while the board is the stale one")
  assert(string.find(table.concat(PlanOverlay.linesOf(plan), "\n"), "No plan", 1, true), "the panel says there is no plan")
end

local function aPlanDecidedWhileTheQueueIsPressingKeepsItsBoard()
  local stack = {cur_row = 5, cur_col = 2, top_cur_row = 11, height = 12, width = 6, stop_time = 0, pre_stop_time = 0}
  local queued = {height = 1, width = 2, cells = {{{color = 1}, {color = 2}}}}
  local cpu = {plannedInputs = {KeyDataEncoding.swap}, plannedBoard = queued}
  PlanCapture.attach(cpu)
  cpu.alternativesListener({}, nil, {}, {})
  local plan = PlanCapture.capture(cpu, stack, 100, 1)
  assert(not plan.noPlan and plan.expectedBoard == "12|..", "the queue still pressing leads to its board")
end

local function revealedPanelsKeepTheirColours()
  local board = {height = 1, width = 3, cells = {{{isGarbage = true, color = 3, block = "a"}, {isGarbage = true, color = 9, block = "a"},
                                                   {isGarbage = true, color = 5, block = "a"}}}}
  assert(PlanCapture.snapshotOf(board) == "3#5|...", tostring(PlanCapture.snapshotOf(board)))
  assert(#PlanCapture.blocksOf(board) == 1 and PlanCapture.blocksOf(board)[1].width == 3, "the revealed cells are still the block's")
end

-- a queued plan's length counts its waits as well as its presses, and is the length on the plan's own frame
local function aQueuedPlanSaysTheFramesItHadLeftOnItsFrame()
  local plan = {frame = 15, decided = true, route = {}, queued = {{description = "matches plan (r1 c2->1)", left = 104}}}

  local lines = PlanOverlay.linesOf(plan)

  assert(containsLine(lines, "queued (104 frames left at frame 15): matches plan (r1 c2->1)"), table.concat(lines, "\n"))
end

-- A key held down moves the cursor once, then again only once the engine's repeat delay has run out
local function aHeldKeyMovesTheCursorAsTheEngineRepeatsIt()
  local match, stack = seatCpuOnAClearPuzzle()
  match.computerPlayers[1] = nil
  stack.cur_row, stack.cur_col = 2, 1
  local inputs = {}
  for _ = 1, 13 do
    inputs[#inputs + 1] = KeyDataEncoding.up
  end
  for _, input in ipairs({KeyDataEncoding.idle, KeyDataEncoding.right, KeyDataEncoding.right, KeyDataEncoding.idle, KeyDataEncoding.right,
                          KeyDataEncoding.swap, KeyDataEncoding.idle}) do
    inputs[#inputs + 1] = input
  end
  local _, cursorAt = PlanCapture.routeOf(stack, inputs, #inputs + 1)
  local mismatches = {}
  for index, input in ipairs(inputs) do
    stack:receiveConfirmedInput(input)
    match:run()
    local expected = cursorAt[index + 1]
    if expected.row ~= stack.cur_row or expected.col ~= stack.cur_col then
      mismatches[#mismatches + 1] = string.format("press %d: routed r%d c%d, engine r%d c%d", index, expected.row, expected.col,
                                                  stack.cur_row, stack.cur_col)
    end
  end
  assert(#mismatches == 0, "the route walks the cursor as the engine does:\n" .. table.concat(mismatches, "\n"))
end

local summary = recordsEveryDecisionAndItsRoute()
degradesForAPlainCpu()
shortlistSaysWhyAPlanWasPassedOver()
snapshotsAPooledBoard()
outlinesEachGarbageBlock()
carriedOverPlanListsTheRankingItCameFrom()
aCpuThatNeverRanksSaysSo()
eachRankedPlanCarriesItsSwapsAndBoard()
previewingARankedPlanShowsItsSwapsAndBoard()
rankedLinesSayWhichPlanTheyBelongTo()
aDecisionThatPicksNothingHasNoPlanOrBoard()
aPlanDecidedWhileTheQueueIsPressingKeepsItsBoard()
revealedPanelsKeepTheirColours()
aHeldKeyMovesTheCursorAsTheEngineRepeatsIt()
aQueuedPlanSaysTheFramesItHadLeftOnItsFrame()

return summary
