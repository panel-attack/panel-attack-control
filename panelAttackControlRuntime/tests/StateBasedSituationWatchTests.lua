-- cpu/stateBased's Watch on situations cut from games: the state-based CPU's claims held to the game where a claim was seen
-- to go wrong, each queue's chain against the game's counter and each plan's board against the board the game has; and its
-- decisions written out as a trace prints them.
local CPU = "StateBasedCPU"
local CpuSituations = require("common.tests.engine.CpuSituations")
local ThinkBudget = require("common.engine.computerPlayers.ThinkBudget")
local Watch = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.Watch")

---The CPU seated on a situation, with the presses spent inside the window counted by the arena.
---@param situation CpuVersusSituation
---@param untimed boolean? whether the CPU may think as long as it likes each frame
---@return Match match
---@return Stack stack
---@return table player
local function seatedOn(situation, untimed)
  local match, stack, opponent = CpuSituations.encodedMatch(situation)
  local player = CpuSituations.seat(CPU, match, stack, opponent, situation)
  if untimed then
    player.thinkBudget = ThinkBudget.new(math.huge)
  end
  -- In play the standing is in hand on the cut: the frames before it read it. A cut has no frames before it, and its first
  -- decision would pay for the read on the frame it decides on.
  local cpu = player.implementation
  cpu:theOutlook():standingWith(cpu.plannedInputs, function() end)

  return match, stack, player
end

---Plays a seated situation on for some frames, until the game ends, or until what is run after each frame says to stop.
---@param match Match
---@param stack Stack
---@param frames integer
---@param afterEach (fun(): boolean?)? run after every frame, true to stop there
local function playOn(match, stack, frames, afterEach)
  local last = stack.clock + frames
  while stack.clock < last and not match:hasEnded() do
    match:run()
    if afterEach and afterEach() then
      return
    end
  end
end

---A copy of a table with some of its fields replaced.
---@param original table
---@param changes table?
---@return table
local function copied(original, changes)
  local copy = {}
  for key, value in pairs(original) do
    copy[key] = value
  end
  for key, value in pairs(changes or {}) do
    copy[key] = value
  end

  return copy
end

---The rows with every colour 1 to 6 exchanged for another, the same shapes in other colours.
---@param rows string[]?
---@param colours string the colour each of 1 to 6 becomes
---@param count integer? how many rows from the first to change, all of them when nil
---@return string[]?
local function recolouredRows(rows, colours, count)
  if not rows then
    return nil
  end
  local result = {}
  for index, row in ipairs(rows) do
    result[index] = (not count or index <= count) and string.gsub(row, "[1-6]", function(digit)
      return string.sub(colours, tonumber(digit), tonumber(digit))
    end) or row
  end

  return result
end

---The rows left to right.
---@param rows string[]?
---@param count integer? how many rows from the first to change, all of them when nil
---@return string[]?
local function mirroredRows(rows, count)
  if not rows then
    return nil
  end
  local result = {}
  for index, row in ipairs(rows) do
    result[index] = (not count or index <= count) and string.reverse(row) or row
  end

  return result
end

-- Every colour moved on one.
local NEXT_COLOURS = "234561"

---A copy of a situation in other colours: the board, the rows coming up, the rows a block turns into and the cells in
---motion alike, so every match it holds still lines up.
---@param situation CpuVersusSituation
---@param colours string the colour each of 1 to 6 becomes
---@param rising integer? how many of the rows coming up to recolour, all of them when nil
---@return CpuVersusSituation
local function recoloured(situation, colours, rising)
  local cells = {}
  for index, cell in ipairs(situation.cells or {}) do
    local color = cell.color and cell.color >= 1 and cell.color <= 6 and tonumber(string.sub(colours, cell.color, cell.color))
    cells[index] = copied(cell, {color = color or cell.color})
  end

  return copied(situation, {rows = recolouredRows(situation.rows, colours), rising = recolouredRows(situation.rising, colours, rising),
                            revealed = recolouredRows(situation.revealed, colours), cells = situation.cells and cells})
end

---A copy of a situation left to right, a block as wide as the board staying where it is.
---@param situation CpuVersusSituation
---@param rising integer? how many of the rows coming up to mirror, all of them when nil
---@return CpuVersusSituation
local function mirrored(situation, rising)
  local width = #situation.rows[1]
  local cells = {}
  for index, cell in ipairs(situation.cells or {}) do
    cells[index] = copied(cell, {col = width + 1 - cell.col})
  end

  return copied(situation, {rows = mirroredRows(situation.rows), rising = mirroredRows(situation.rising, rising),
                            revealed = mirroredRows(situation.revealed), cells = cells,
                            cursor = {situation.cursor[1], width - situation.cursor[2]}})
end

---The CPU's queues answered by its own checks, played on from a situation for some frames as cpu/claims plays them: each
---frame's answer read off the player and kept where it holds one.
---@param situation CpuVersusSituation
---@param frames integer
---@param read fun(watch: StateBasedCPUWatch): any the answer for a frame, nil where there is none
---@return any[]
local function answersFrom(situation, frames, read)
  local match, stack, player = seatedOn(situation, true)
  local watch = Watch.on(player.implementation, {claims = true, strict = true})
  local answered = {}
  playOn(match, stack, frames, function()
    answered[#answered + 1] = read(watch)
  end)

  return answered
end

---The chain claims the CPU's queues made from a situation and what the game's counter reached for each, with the claims
---checked the way cpu/claims checks them.
---@param situation CpuVersusSituation
---@param frames integer
---@return {claimed: integer, peak: integer, plan: string}[]
local function chainClaimsFrom(situation, frames)
  return answersFrom(situation, frames, function(watch)
    local claimed, peak, plan, dropped = watch:verifyChain()
    return claimed and not dropped and {claimed = claimed, peak = peak, plan = tostring(plan):match("^[^\n]*")} or nil
  end)
end

-- Time attack seed 20261028 at level 10, read at frame 5819. The 444 and 666 in columns 5 and 6 are a plain combo
-- popping; the 1 that has just landed at r2c2 carries the chain flag and matches the 1s beside it, x2. The plan (r6 c6->5)
-- puts a 5 over column 5 to land beside the 5 that comes down column 3 and the 5 at r3c4, and claimed x3. What the 111
-- dropped lands at 5890 with nothing to match, its flags go and the counter ends; the plain combo pops after that, and
-- the 555 it drops into at 5910 starts a chain of its own: x2.
local CHAIN_AFTER_A_LINK_HAS_ENDED = {
  game = "timeAttack", seed = 20261028, cursor = {2, 5},
  rows = {"000000", "000000", "000000", "000002", "800005", "400002", "300085", "200031", "805083", "501546", "111346", "534646"},
  rising = {"615323", "3Ef456", "d6521E", "32F5b3"}, revealed = {"263621", "435435", "616216", "542125", "415252", "343645"},
  fields = {displacement = 7, rise_timer = 0.5, speed = 38, stop_time = 34, pre_stop_time = 78, has_risen = true, manual_raise_yet = true,
            n_active_panels = 6, n_prev_active_panels = 7, panels_cleared = 184, rise_lock = true},
  speedUpIn = 481,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 1, col = 5, state = "matched", timer = 36, combo_index = 5, combo_size = 6},
    {row = 1, col = 6, state = "matched", timer = 36, combo_index = 6, combo_size = 6},
    {row = 2, col = 2, state = "landing", timer = 12, chaining = true, stateChanged = true},
    {row = 2, col = 5, state = "matched", timer = 36, combo_index = 3, combo_size = 6},
    {row = 2, col = 6, state = "matched", timer = 36, combo_index = 4, combo_size = 6},
    {row = 3, col = 5, state = "matched", timer = 36, combo_index = 1, combo_size = 6},
    {row = 3, col = 6, state = "matched", timer = 36, combo_index = 2, combo_size = 6},
  },
  pieces = {},
  spent = {595, 592, 587, 582, 579, 491, 486, 483, 479, 474, 470, 466, 463, 460, 457, 454, 449, 445, 357, 353, 350, 347, 343, 340, 335, 214,
           196, 191, 186, 182, 177, 172, 169, 166, 151, 146, 143, 138, 122, 117, 113, 109, 105, 102, 97, 94, 89, 85, 81, 37, 32, 27, 24, 20,
           17, 12, 7},
}

local function testAChainIsClaimedAsTheCounterReachesIt()
  local recolours = "341265"
  local forms = {
    original = CHAIN_AFTER_A_LINK_HAS_ENDED,
    recoloured = recoloured(CHAIN_AFTER_A_LINK_HAS_ENDED, recolours),
    mirrored = mirrored(CHAIN_AFTER_A_LINK_HAS_ENDED),
    ["mirrored and recoloured"] = recoloured(mirrored(CHAIN_AFTER_A_LINK_HAS_ENDED), recolours),
  }
  local failed = {}
  for name, situation in pairs(forms) do
    -- A claim is answered once its queue and any plan queued behind it are out and the board is still: a 100 frame chain
    -- queued behind this one answers it about 440 frames on, and the plans the CPU makes through the pops that hold the
    -- rise, rather than waiting them out, put it later still.
    local answered = chainClaimsFrom(situation, 900)
    if #answered == 0 then
      failed[#failed + 1] = name .. ": no chain plan is queued and answered"
    end
    for _, answer in ipairs(answered) do
      if answer.claimed ~= answer.peak then
        failed[#failed + 1] = string.format("%s: %s claimed x%d, the game's counter reached x%d", name, answer.plan,
                                            answer.claimed, answer.peak)
      end
    end
  end
  assert(#failed == 0, table.concat(failed, "\n"))
end

-- Time attack seed 20260927 at level 10, cut at frame 3124 with x2 running: the 444 in row 1 is a link flashing. The chain
-- plan (r5 c5->4) read at 3125 claims x4, and its swap is out by 3146, when a plan queued behind it is let go of. The
-- claim is the game's to answer all the same: what is let go of is the later plan, not the one that claimed.
local A_CHAIN_PRESSED_OUT_BEFORE_THE_QUEUE_IS_LET_GO_OF = {
  game = "timeAttack", seed = 20260927, cursor = {2, 4},
  rows = {"000000", "000000", "000000", "000000", "000000", "000000", "800000", "600040", "300030", "504020", "443310", "344432"},
  rising = {"135131", "54Be65", "4134Bc", "3e6C61"}, revealed = {"435625", "241436", "653642", "342526", "624141", "213453"},
  fields = {displacement = 9, rise_timer = 3.5, speed = 35, stop_time = 60, pre_stop_time = 44, chain_counter = 2, cur_timer = 15,
            has_risen = true, manual_raise_yet = true, metalPanelsQueued = 1, n_active_panels = 3, n_prev_active_panels = 5,
            panels_cleared = 89, rise_lock = true},
  speedUpIn = 476,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 1, col = 2, state = "matched", timer = 23, chaining = true, combo_index = 1, combo_size = 3},
    {row = 1, col = 3, state = "matched", timer = 23, chaining = true, combo_index = 2, combo_size = 3},
    {row = 1, col = 4, state = "matched", timer = 23, chaining = true, combo_index = 3, combo_size = 3},
    {row = 2, col = 4, stateChanged = true},
    {row = 2, col = 5, stateChanged = true},
  },
  pieces = {},
  spent = {597, 594, 591, 587, 582, 579, 574, 570, 566, 562, 559, 554, 550, 547, 544, 541, 538, 533, 529, 404, 400, 397, 390, 385, 381, 377,
           373, 368, 365, 362, 359, 355, 352, 346, 342, 339, 334, 318, 265, 249, 246, 243, 239, 236, 231, 228, 223, 219, 215, 210, 205, 202,
           198, 193, 188, 138, 133, 130, 125, 122, 118, 113, 110, 107, 104, 99, 94, 89, 41, 37, 32, 12, 8, 4},
}

local function testAChainPressedOutIsAnsweredWhenTheQueueBehindItIsLetGoOf()
  local recolours = "341265"
  local forms = {
    {"original", A_CHAIN_PRESSED_OUT_BEFORE_THE_QUEUE_IS_LET_GO_OF},
    {"recoloured", recoloured(A_CHAIN_PRESSED_OUT_BEFORE_THE_QUEUE_IS_LET_GO_OF, recolours)},
    {"mirrored", mirrored(A_CHAIN_PRESSED_OUT_BEFORE_THE_QUEUE_IS_LET_GO_OF)},
    {"mirrored and recoloured", recoloured(mirrored(A_CHAIN_PRESSED_OUT_BEFORE_THE_QUEUE_IS_LET_GO_OF), recolours)},
  }
  local failed = {}
  for _, form in ipairs(forms) do
    local answered = chainClaimsFrom(form[2], 300)
    if #answered == 0 then
      failed[#failed + 1] = form[1] .. ": no chain claim is answered"
    end
    for _, answer in ipairs(answered) do
      if answer.claimed ~= answer.peak then
        failed[#failed + 1] = string.format("%s: %s claimed x%d, the game's counter reached x%d", form[1], answer.plan, answer.claimed,
                                            answer.peak)
      end
    end
  end
  assert(#failed == 0, table.concat(failed, "\n"))
end

---The board claims the CPU's plans made from a situation that the game disagreed with, checked the way cpu/claims checks
---them, each as its plan, the board claimed and the board the game had.
---@param situation CpuVersusSituation
---@param frames integer
---@return string[]
local function boardClaimsDisagreedFrom(situation, frames)
  return answersFrom(situation, frames, function(watch)
    local differences, claimed, actual, plan = watch:verify()
    return differences and #differences > 0 and string.format("%s\n  claimed %s\n  game    %s", tostring(plan):match("^[^\n]*"),
                                                              tostring(claimed), tostring(actual)) or nil
  end)
end

-- Versus seed 20261331 at level 10, left stack, read at frame 458. A combo's block six wide and a row tall is handed over
-- in 54 frames while the 444 in column 1 clears; the chain plan (r2 c5->2) (r2 c4->3) makes 555 in row 1 off what that
-- clear drops, and claimed the block lying on row 7 beside the 555 clearing. The engine holds a one-row combo block while
-- any panel is active: the stack was busy from the read until 588, and the block came down then, after the 555 had gone.
local A_ROW_HELD_WHILE_THE_STACK_IS_BUSY = {
  seed = 20261331, cursor = {2, 1},
  rows = {"000000", "000000", "000000", "000000", "000000", "100000", "600004", "100326", "501144", "406363", "425152", "455615"},
  rising = {"462323", "F3516e", "3A63d6", "e6562C"}, revealed = {"526514", "243635", "656264", "525125", "243652", "521431"},
  fields = {rise_timer = 2.5, stop_time = 33, pre_stop_time = 53, n_active_panels = 3, n_prev_active_panels = 4, panels_cleared = 7,
            rise_lock = true, top_cur_row = 12},
  speedUpIn = 442,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 1, col = 1, state = "matched", timer = 32, combo_index = 3, combo_size = 3},
    {row = 2, col = 1, state = "matched", timer = 32, combo_index = 2, combo_size = 3},
    {row = 3, col = 1, state = "matched", timer = 32, combo_index = 1, combo_size = 3},
    {row = 4, col = 3, state = "landing", timer = 12, chaining = true, stateChanged = true},
  },
  pieces = {{width = 6, height = 1, arrives = 54}},
  sends = {{at = 64, link = true}, {at = 131, chainEnds = true}},
  spent = {205, 190, 187, 184, 179, 176, 173, 169, 166, 162, 157, 141, 138, 133, 128, 120, 116, 113, 108, 104, 101, 72, 69, 66, 63,
           59, 54, 51, 48, 44, 40, 37, 33, 28, 23, 18, 15, 11},
}

local function testABlockHeldWhileTheStackIsBusyIsNotClaimedDown()
  local situation = A_ROW_HELD_WHILE_THE_STACK_IS_BUSY
  -- The stack is busy for 130 frames from the cut; the block is held wherever in that it is handed over.
  local forms = {
    situation,
    copied(situation, {rows = recolouredRows(situation.rows, NEXT_COLOURS)}),
    copied(situation, {pieces = {{width = 6, height = 1, arrives = 30}}}),
    copied(situation, {pieces = {{width = 6, height = 1, arrives = 70}}}),
  }
  for index, form in ipairs(forms) do
    local wrong = boardClaimsDisagreedFrom(form, 160)
    assert(#wrong == 0, "form " .. index .. ": the game disagreed with " .. table.concat(wrong, "\n"))
  end
end

-- Vs self seed 20261129 at level 10, left stack. A chain's block six wide and a row tall is handed over at 1435; the setup
-- plan (r2 c6->4) read at 1418 off the board the queue leads to, which the engine settled before the block came, presses
-- on a still stack, and the game dropped the block at 1436. The claim left it out. Cut at 1370, and at 1340 where the
-- chain sending it is still running.
local A_ROW_DROPPED_ON_A_STILL_STACK = {
  game = "vsSelf", seed = 20261129, cursor = {1, 3},
  rows = {"000000", "000000", "000000", "000000", "000000", "000000", "aaaaaa", "340401", "422103", "535325", "346563", "465211"},
  rising = {"252121", "eB5264", "4526Ce", "Ab4151"}, revealed = {"462526", "545342", "351415", "414131", "253254", "416516"},
  fields = {displacement = 8, rise_timer = 4, speed = 33, stop_time = 34, shake_time = 33, has_risen = true, manual_raise_yet = true,
            panels_cleared = 38, peak_shake_time = 42, rise_lock = true},
  speedUpIn = 430,
  dropColumns = {1, 1, 1, 1, 2, 1},
  pieces = {{width = 6, height = 1, isChain = true, earned = -86}},
  spent = {591, 588, 583, 566, 561, 557, 552, 547, 544, 502, 499, 496, 492, 488, 485, 480, 477, 472, 469, 464, 369, 366, 363, 333,
           329, 326, 322, 318, 315, 312, 308, 304, 299, 294, 291, 287, 283, 193, 188, 184, 179, 176, 171, 167, 162, 159, 156, 151,
           147, 144, 139, 135, 132, 128},
}

local A_ROW_DROPPED_ON_A_STILL_STACK_WHILE_ITS_CHAIN_RUNS = {
  game = "vsSelf", seed = 20261129, cursor = {1, 3},
  rows = {"000000", "000000", "000000", "000000", "000000", "000000", "000401", "340103", "422325", "535563", "346211", "465333"},
  rising = {"252121", "eB5264", "4526Ce", "Ab4151"}, revealed = {"462526", "545342", "351415", "414131", "253254", "416516"},
  fields = {displacement = 8, rise_timer = 4, speed = 33, stop_time = 60, pre_stop_time = 4, chain_counter = 2, has_risen = true,
            manual_raise_yet = true, n_active_panels = 3, n_prev_active_panels = 3, panels_cleared = 37, rise_lock = true},
  speedUpIn = 460,
  dropColumns = {1, 1, 1, 1, 2, 1},
  cells = {
    {row = 1, col = 4, state = "popped", timer = 4, chaining = true, combo_index = 1, combo_size = 3},
    {row = 1, col = 5, state = "popped", timer = 4, chaining = true, combo_index = 2, combo_size = 3},
    {row = 1, col = 6, state = "popping", timer = 4, chaining = true, combo_index = 3, combo_size = 3},
  },
  pieces = {{width = 6, height = 1, isChain = true, growing = true, earned = -56}, {width = 6, height = 1, isChain = true, waiting = true}},
  spent = {598, 561, 558, 553, 536, 531, 527, 522, 517, 514, 472, 469, 466, 462, 458, 455, 450, 447, 442, 439, 434, 339, 336, 333,
           303, 299, 296, 292, 288, 285, 282, 278, 274, 269, 264, 261, 257, 253, 163, 158, 154, 149, 146, 141, 137, 132, 129, 126,
           121, 117, 114, 109, 105, 102, 98},
}

local function testABlockDroppedOnAStillStackIsClaimedDown()
  for _, situation in ipairs({A_ROW_DROPPED_ON_A_STILL_STACK, A_ROW_DROPPED_ON_A_STILL_STACK_WHILE_ITS_CHAIN_RUNS}) do
    local wrong = boardClaimsDisagreedFrom(situation, 200)
    assert(#wrong == 0, "the game disagreed with " .. table.concat(wrong, "\n"))
  end
end


testAChainIsClaimedAsTheCounterReachesIt()
testAChainPressedOutIsAnsweredWhenTheQueueBehindItIsLetGoOf()
testABlockHeldWhileTheStackIsBusyIsNotClaimedDown()
testABlockDroppedOnAStillStackIsClaimedDown()

;(function()
  -- Challenge stage 12 seed 20261028 at difficulty 5, frame 3145: topped out with 24 frames of stop time, and the 222 along
  -- the bottom row a swap away from the cursor's walk. Played at level 10: at its own level 8 the decision ends a frame
  -- later, and no match fits the time left. What is held here is the trace.
  local MATCH_AS_THE_STOP_RUNS_OUT = {
    level = 10, seed = 20261028, cursor = {3, 5},
    rows = {"0ggggg", "000fff", "eeeddd", "cccccc", "bbbbbb", "aaaaaa", "aaaaaa", "400000", "200000", "500041",
            "504054", "322022"},
    rising = {"451854", "2Ae132", "321eA3", "De2124"}, revealed = {"313524", "252353", "534214", "323421", "514154",
              "421421"},
    fields = {displacement = 10, rise_timer = 7.375, speed = 32, stop_time = 24, has_risen = true,
              highestGarbageIdMatched = 1, manual_raise_yet = true, metalPanelsQueued = 1, n_prev_active_panels = 3,
              panels_cleared = 90, rise_lock = true},
    speedUpIn = 455,
    dropColumns = {1, 1, 1, 1, 1, 1},
    cells = {
      {row = 1, col = 4, propagatesChaining = true, stateChanged = true},
      {row = 2, col = 4, propagatesChaining = true, stateChanged = true},
      {row = 3, col = 4, propagatesChaining = true, stateChanged = true},
      {row = 6, col = 1, initial_time = 191, pop_index = 10, pop_time = 42},
      {row = 6, col = 2, initial_time = 191, pop_index = 10, pop_time = 49},
      {row = 6, col = 3, initial_time = 191, pop_index = 10, pop_time = 56},
      {row = 6, col = 4, initial_time = 191, pop_index = 9, pop_time = 63},
      {row = 6, col = 5, initial_time = 191, pop_index = 8, pop_time = 70},
      {row = 6, col = 6, initial_time = 191, pop_index = 7, pop_time = 77},
      {row = 7, col = 1, initial_time = 191, pop_index = 10, pop_time = 0},
      {row = 7, col = 2, initial_time = 191, pop_index = 10, pop_time = 7},
      {row = 7, col = 3, initial_time = 191, pop_index = 10, pop_time = 14},
      {row = 7, col = 4, initial_time = 191, pop_index = 10, pop_time = 21},
      {row = 7, col = 5, initial_time = 191, pop_index = 10, pop_time = 28},
      {row = 7, col = 6, initial_time = 191, pop_index = 10, pop_time = 35},
    },
    pieces = {{width = 6, height = 2, isChain = true, growing = true, earned = -52}},
    spent = {596, 593, 590, 587, 583, 578, 575, 570, 543, 540, 536, 531, 526, 521, 517, 513, 508, 476, 473, 469, 466,
             462, 459, 456, 452, 449, 444, 441, 438, 410, 405, 400, 396, 391, 386, 381, 378, 375, 372, 367, 364, 230,
             225, 222, 204, 201, 184, 152, 147, 143, 140, 117, 114, 109, 106, 102, 97, 93, 88, 83, 79, 74, 70, 66, 63},
  }

  -- The decision picks a match of the 2s whose pop starts as the stop time runs out and the swap's exchange ends, which the
  -- engine takes no health over: in the game the swap of r1 c3, popping on frame 26. The trace walks the pick with its
  -- match and says it survives.
  local function testTheTraceWalksThePickWithItsMatch()
    local match, stack, player = seatedOn(MATCH_AS_THE_STOP_RUNS_OUT, true)
    local watch = Watch.on(player.implementation, {tracing = true})
    playOn(match, stack, 10, function()
      return watch.lastDecision ~= nil
    end)
    local decision = watch.lastDecision or ""
    assert(decision:find("\n  %*matches"), "challenge stage 12 seed 20261028: a match is picked:\n" .. decision)
    local dies = decision:match("frames dies (%S+)")
    assert(dies == "nil", "challenge stage 12 seed 20261028: the trace says the pick dies on frame " .. tostring(dies))
  end

  testTheTraceWalksThePickWithItsMatch()
end)()

;(function()
  -- A row with no colour three times on it under a block, on stop time so it does not rise: nothing is on offer. The trace
  -- says so each time, so a stretch of decisions that find nothing reads as that and not as a gap in the trace.
  local NOTHING_ON_OFFER = {
    seed = 1, cursor = {1, 3},
    rows = {"000000", "000000", "000000", "000000", "000000", "000000", "000000", "000000", "000000", "000000", "aaaaaa", "123123"},
    fields = {stop_time = 300, rise_lock = true},
  }

  local function testADecisionThatFindsNothingIsTraced()
    local match, stack, player = seatedOn(NOTHING_ON_OFFER, true)
    local watch = Watch.on(player.implementation, {tracing = true})
    playOn(match, stack, 30, function()
      return watch.lastDecision ~= nil
    end)
    assert(watch.nothingFound > 0, "the board offers nothing")
    local decision = watch.lastDecision or ""
    assert(decision:find("^DECISION read %d+ ended %d+ live order %S+, 0 ranked, nothing found"),
           "the decision that found nothing is traced:\n" .. decision)
  end

  testADecisionThatFindsNothingIsTraced()
end)()
