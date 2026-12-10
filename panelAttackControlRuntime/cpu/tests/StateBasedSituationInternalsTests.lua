-- Situations cut from games that reach into the state-based CPU's private state to set a game up or read what it did: the
-- queue it keeps, the boards it lends its searches, the lookahead it pauses, the time it gives a block's drop, the
-- standing it reads against the arena and the mode of its stance. Dev tooling: the game's own situation tests keep to
-- what a player shows from outside.
-- The CPU folder under common/engine/computerPlayers these situations are played by.
local CPU = "StateBasedCPU"

local CPU_MODULES = "common.engine.computerPlayers." .. CPU .. "."

local CpuSituations = require("common.tests.engine.CpuSituations")

local KeyDataEncoding = require("common.data.KeyDataEncoding")

local consts = require("common.engine.consts")

local Raise = require(CPU_MODULES .. "Raise")

local PanelRoute = require(CPU_MODULES .. "PanelRoute")

local Health = require(CPU_MODULES .. "Health")

local Rise = require(CPU_MODULES .. "Rise")

local InputBudget = require("common.engine.computerPlayers.InputBudget")

local Outlook = require(CPU_MODULES .. "Outlook")

local ThinkBudget = require("common.engine.computerPlayers.ThinkBudget")

local Think = require(CPU_MODULES .. "Think")

-- The key each PanelRoute step presses.
local STEP_KEYS = {
  [PanelRoute.IDLE] = KeyDataEncoding.idle,
  [PanelRoute.UP] = KeyDataEncoding.up,
  [PanelRoute.DOWN] = KeyDataEncoding.down,
  [PanelRoute.LEFT] = KeyDataEncoding.left,
  [PanelRoute.RIGHT] = KeyDataEncoding.right,
  [PanelRoute.SWAP] = KeyDataEncoding.swap,
  [PanelRoute.RAISE] = KeyDataEncoding.raise,
}

---What the live stack has before its health with nothing pressed, as the CPU reads it on a live board.
---@param match Match
---@param stack Stack
---@return SbStanding?
local function standingOf(match, stack)
  return Outlook.new(match, stack):standingWith({}, function() end)
end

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
  cpu:theOutlook():standingWith({}, function() end)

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

---The rows with every color 1 to 6 exchanged for another, the same shapes in other colors.
---@param rows string[]?
---@param colors string the color each of 1 to 6 becomes
---@param count integer? how many rows from the first to change, all of them when nil
---@return string[]?
local function recoloredRows(rows, colors, count)
  if not rows then
    return nil
  end
  local result = {}
  for index, row in ipairs(rows) do
    result[index] = (not count or index <= count) and string.gsub(row, "[1-6]", function(digit)
      return string.sub(colors, tonumber(digit), tonumber(digit))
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

---A copy of a situation in other colors: the board, the rows coming up, the rows a block turns into and the cells in
---motion alike, so every match it holds still lines up.
---@param situation CpuVersusSituation
---@param colors string the color each of 1 to 6 becomes
---@param rising integer? how many of the rows coming up to recolor, all of them when nil
---@return CpuVersusSituation
local function recolored(situation, colors, rising)
  local cells = {}
  for index, cell in ipairs(situation.cells or {}) do
    local color = cell.color and cell.color >= 1 and cell.color <= 6 and tonumber(string.sub(colors, cell.color, cell.color))
    cells[index] = copied(cell, {color = color or cell.color})
  end

  return copied(situation, {rows = recoloredRows(situation.rows, colors), rising = recoloredRows(situation.rising, colors, rising),
                            revealed = recoloredRows(situation.revealed, colors), cells = situation.cells and cells})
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

---A copy of a situation with every press still inside the input window made some frames earlier, those that leave the
---window by then gone; negative for later.
---@param situation CpuVersusSituation
---@param frames integer
---@return CpuVersusSituation
local function aged(situation, frames)
  local spent = {}
  for _, age in ipairs(situation.spent or {}) do
    if age + frames < InputBudget.STANDARD_WINDOW_FRAMES then
      spent[#spent + 1] = math.max(1, age + frames)
    end
  end

  return copied(situation, {spent = spent})
end

-- Time attack seed 20261028 at level 10, frame 5514: a 333 clearing down column 5 under a 5 at r8c5, which lands on r5
-- between the 5s at r5c4 and r5c6 and makes 555. A matches plan read here timed moving r5c4 against column 4's later fall
-- instead, and its swap went out on the panel the landing had matched. A swap is due before a landing that matches the
-- panel it moves.
local LANDING_MATCHES_THE_PANEL = {
  game = "timeAttack", seed = 20261028, cursor = {4, 3},
  rows = {"000000", "000000", "000000", "000082", "000053", "560634", "858432", "123535", "258621", "115634", "524646", "213431"},
  rising = {"534646", "F153b3", "3Ef456", "d6521E", "32F5b3", "4e465D", "21fB32", "fD5463"},
  revealed = {"263621", "435435", "616216", "542125", "415252", "343645", "462523", "134134", "412651", "126142", "641523", "125341"},
  fields = {displacement = 13, rise_timer = 3.5, speed = 38, pre_stop_time = 12, cur_timer = 17, has_risen = true, manual_raise_yet = true,
            n_active_panels = 3, n_prev_active_panels = 5, panels_cleared = 166, rise_lock = true},
  speedUpIn = 786,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 4, col = 3, stateChanged = true},
    {row = 4, col = 4, stateChanged = true},
    {row = 5, col = 5, state = "popping", timer = 12, combo_index = 3, combo_size = 3},
    {row = 6, col = 5, state = "popping", timer = 5, combo_index = 2, combo_size = 3},
    {row = 7, col = 5, state = "popped", timer = 12, combo_index = 1, combo_size = 3},
  },
  pieces = {},
  spent = {588, 585, 582, 578, 573, 568, 510, 505, 465, 462, 459, 455, 450, 367, 363, 360, 357, 353, 349, 345, 340, 336, 331, 327, 324, 320,
           308, 300, 116, 113, 110, 106, 103, 98, 95, 90, 87, 84, 79, 75, 70, 67, 62, 59, 55, 52, 46, 30, 27, 22, 17, 13, 9, 4},
}

-- A plan whose cells are not on the live board yet is held, and every press behind it goes out a frame later for each
-- frame it waits. The frame a column lands on is the same frame after the queue's end however long the head is held:
-- held and kept as a frame of the clock instead, it came out short by the hold, and the next plan's swap into the column
-- went out under a panel still in the air.
local function testALandingKeepsItsPlaceInTheQueueWhileTheHeadIsHeld()
  local _, stack, player = seatedOn(LANDING_MATCHES_THE_PANEL)
  local implementation = player.implementation
  implementation:forgetTheQueue()
  for _ = 1, 10 do
    implementation.plannedInputs[#implementation.plannedInputs + 1] = KeyDataEncoding.idle
  end
  local color = stack.panels[1][1].color
  local notThere = {row = 1, col = 1, color = color % 5 + 1, isGarbage = false, overAClear = false}
  implementation.queuedPlans[1] = {left = 10, readAt = stack.clock, reliesOn = {notThere}}
  implementation.landings[3] = stack.clock + 10 + 20
  for _ = 1, 5 do
    assert(implementation:headOfTheQueueIsHeld(), "the head waits for a color the live board does not have")
    stack.clock = stack.clock + 1
  end
  local landsIn = implementation:landingsAfterTheQueue()
  assert(landsIn and landsIn[3] == 20,
         string.format("column 3 lands 20 frames after the queue, held or not: %s", tostring(landsIn and landsIn[3])))
end

-- How many boards 300 frames of play may make new. A board is given back where its use ends and the next is made on it,
-- so a stretch of play makes no more than one decision has out at once; and a decision has more out at once the more
-- passes a frame gives the searches its frames bound. Here 146 at 60 passes a frame and 218 at 180, all of them in the
-- first 100 frames and none more in the 1100 after.
local BOARDS_IN_PLAY = 250

local function testBoardsAreGivenBackAndUsedAgain()
  local match, stack, player = seatedOn(LANDING_MATCHES_THE_PANEL)
  playOn(match, stack, 300)
  local implementation = player.implementation
  local made, enough = implementation.boards.made, BOARDS_IN_PLAY
  assert(made <= enough, string.format("time attack seed 20261028 frame 5514: %d boards were made new in 300 frames, where %d "
                                       .. "are enough", made, enough))
end

-- How much the heap may grow, after a full collection, per frame of a game once the CPU has its boards. Vs self seed
-- 20260927 at level 10 grows about 0.7 KB a frame, most of it the match's own record of the game; one board a decision
-- kept and never given back grows it by 7 KB a frame. On 2026-10-09 a probe that kept its boards grew a game to 189 GB.
local GROWTH_PER_FRAME_KB = 2

local WARMED_UP_AT = 1200

local LONGEST_GAME = 6000

-- What a second game may leave held beyond the first once both are dropped. The first fills the board pool and loads
-- the code, about 29 MB that stays; the second left 0.1 MB more.
local LEFT_BY_A_SECOND_GAME_KB = 1024

---The heap's size in KB after a full collection.
---@return number
local function heapAfterCollecting()
  collectgarbage("collect")
  collectgarbage("collect")

  return collectgarbage("count")
end

---Plays vs self seed 20260927 to its end or LONGEST_GAME frames, reading the heap every three hundred frames once the CPU
---has warmed up, and returns how much it grew over the stretches the board pool did not grow in and how many frames
---those were. The pool grows with the biggest decision so far, which can come late in a game, and what it then holds is
---not what a decision keeps.
---@return number grown KB
---@return integer frames
local function heapOverAGame()
  local match, stack = CpuSituations.vsSelfMatch(CPU, 20260927)
  local pool = match.computerPlayers[1].implementation.boards
  local heap, boards, grown, frames = nil, nil, 0, 0
  while not match:hasEnded() and stack.clock < LONGEST_GAME do
    match:run()
    if stack.clock >= WARMED_UP_AT and (stack.clock - WARMED_UP_AT) % 300 == 0 then
      local read = heapAfterCollecting()
      if heap and pool.made == boards then
        grown, frames = grown + read - heap, frames + 300
      end
      heap, boards = read, pool.made
    end
  end
  assert(heap, "vs self seed 20260927 ended before the CPU had warmed up")

  return grown, math.max(1, frames)
end

-- A CPU that keeps a little of every decision grows a long game until the machine runs out, and a collection never
-- gives it back. The heap a game holds rises no faster than its record does, and a dropped game leaves nothing behind
-- that the next one adds to.
local function testTheMemoryAGameHoldsLevelsOff()
  local grown, frames = heapOverAGame()
  local perFrame = grown / frames
  assert(perFrame <= GROWTH_PER_FRAME_KB, string.format("vs self seed 20260927: the heap grew %.1f KB a frame over the %d frames "
                                                        .. "the board pool did not grow in (%.0f KB), where %d is enough", perFrame,
                                                        frames, grown, GROWTH_PER_FRAME_KB))
  local afterFirst = heapAfterCollecting()
  heapOverAGame()
  local left = heapAfterCollecting() - afterFirst
  assert(left <= LEFT_BY_A_SECOND_GAME_KB, string.format("vs self seed 20260927: a second game left %.0f KB more held once "
                                                         .. "dropped, where %d is enough", left, LEFT_BY_A_SECOND_GAME_KB))
end

---Whether a CPU's decision is paused inside a lookahead that a hurry can abandon.
---@param implementation table
---@return boolean
local function pausedInALookahead(implementation)
  local planning = implementation.planning
  if planning == nil or coroutine.status(planning) ~= "suspended" then
    return false
  end
  -- Found by the function rather than by its name in a traceback: the player tail-calls Think.hurried, and a tail call
  -- leaves the frame named after its caller's call site.
  local level = 0
  local info = debug.getinfo(planning, level, "f")
  while info do
    if info.func == Think.hurried then
      return true
    end
    level = level + 1
    info = debug.getinfo(planning, level, "f")
  end

  return false
end

-- A game can end while the CPU is paused in a lookahead, and whoever played it drops it without telling the CPU. On
-- 2026-10-09 every challenge game that ended so was kept, about 70 MB of process memory a game.
---Plays vs self seed 20260927 until its CPU is paused in a lookahead and hands back that CPU held weakly, the game
---dropped with this function's locals.
---@return table held the CPU at [1] until it is collected
local function aCpuPausedInALookahead()
  local match, stack, player = CpuSituations.vsSelfMatch(CPU, 20260927)
  while not pausedInALookahead(player.implementation) and not match:hasEnded() and stack.clock < LONGEST_GAME do
    match:run()
  end
  assert(pausedInALookahead(player.implementation), "vs self seed 20260927 never paused in a lookahead")

  return setmetatable({player.implementation}, {__mode = "v"})
end

local function testAGameDroppedMidLookaheadIsCollected()
  local held = aCpuPausedInALookahead()
  heapAfterCollecting()

  assert(held[1] == nil, "a CPU dropped while paused in a lookahead is still held")
end

-- Challenge 8 stage 10 seed 20264563 frame 4267: after a refill that sets off the conversion of a block, the decision on
-- the board the queue leaves read 245 frames in hand and searched the shoguns its clears shape the fall into, while the
-- live stack had 84, too few for any lookahead. The search ran 150 frames, the stop time ran out under four blocks
-- landing on the stack, and it died at 4420 having pressed nothing since 4282. The ranking's own lookahead is given up
-- the moment the live stack's time in hand no longer covers it; this one was asked once, off the projected time.
do
  -- The vs self games played until one pauses shaping the falls of shoguns. Which game first pauses there moves with
  -- every change to what a decision sees, and the question is only what the pause runs under.
  local SHAPING_SEEDS = {20260927, 20261028, 20261129, 20261230, 20261331}

  ---Plays a vs self game until its CPU is paused shaping the falls of shoguns, and hands back that CPU's planning stack
  ---then, nil where the game never pauses there.
  ---@param seed integer
  ---@return string?
  local function pausedShapingShoguns(seed)
    local match, stack, player = CpuSituations.vsSelfMatch(CPU, seed)
    local implementation = player.implementation
    while not match:hasEnded() and stack.clock < LONGEST_GAME do
      match:run()
      local planning = implementation.planning
      if planning and coroutine.status(planning) == "suspended" then
        local traceback = debug.traceback(planning)
        if traceback:find("shapedFalls") then
          return traceback
        end
      end
    end

    return nil
  end

  local function testShapingTheFallsOfShogunsIsGivenUpWithTheLookahead()
    local traceback = nil
    for _, seed in ipairs(SHAPING_SEEDS) do
      traceback = traceback or pausedShapingShoguns(seed)
    end
    assert(traceback, "no vs self game paused shaping the falls of shoguns")
    assert(traceback:find("whileAffordable"), "shaping the falls of shoguns runs with nothing to give it up once the "
           .. "live stack's time in hand no longer covers a lookahead:\n" .. traceback)
  end

  testShapingTheFallsOfShogunsIsGivenUpWithTheLookahead()
end

-- Vs self seed 20261331 at level 10, frame 1739: a block converting under the stack, a block four wide held until the
-- stack stands still, and 19 presses left in the window. The decision read on frame 1740 saw the four wide block drop in 4
-- frames, ran until frame 1757, and queued a plan that waited 4 more frames for the allowance: its presses began on frame
-- 1762, 18 frames after the drop, on the board read before it. The wait was capped at the 4 frames the read gave, not at
-- what was left of them when the plan was chosen.
local A_BLOCK_DROPPING_AS_THE_DECISION_RUNS = {
  game = "vsSelf", seed = 20261331, cursor = {5, 3},
  rows = {"000000", "000000", "000000", "aaaaaa", "500000", "600000", "405000", "103000", "206000", "321105", "545124", "420001"},
  rising = {"635165", "3A63d6", "e6562C", "4Ab156"}, revealed = {"243652", "521431", "453146", "215451", "142536", "314325"},
  fields = {displacement = 10, rise_timer = 0.5, speed = 33, stop_time = 61, chain_counter = 3, has_risen = true,
            highestGarbageIdMatched = 1, manual_raise_yet = true, metalPanelsQueued = 1, n_active_panels = 8, n_prev_active_panels = 8,
            panels_cleared = 44, rise_lock = true},
  speedUpIn = 61,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 2, col = 3, state = "hovering", timer = 5, chaining = true},
    {row = 2, col = 4, state = "hovering", timer = 5, chaining = true},
    {row = 2, col = 5, state = "hovering", timer = 5, chaining = true},
    {row = 3, col = 3, state = "hovering", timer = 5, chaining = true},
    {row = 3, col = 4, state = "hovering", timer = 5, chaining = true},
    {row = 4, col = 3, state = "hovering", timer = 5, chaining = true},
    {row = 5, col = 3, state = "hovering", timer = 5, chaining = true},
    {row = 6, col = 3, state = "hovering", timer = 5, chaining = true},
    {row = 9, col = 1, initial_time = 157, pop_index = 10, pop_time = 0},
    {row = 9, col = 2, initial_time = 157, pop_index = 10, pop_time = 7},
    {row = 9, col = 3, initial_time = 157, pop_index = 10, pop_time = 14},
    {row = 9, col = 4, initial_time = 157, pop_index = 9, pop_time = 21},
    {row = 9, col = 5, initial_time = 157, pop_index = 8, pop_time = 28},
    {row = 9, col = 6, initial_time = 157, pop_index = 7, pop_time = 35},
  },
  pieces = {{width = 6, height = 2, isChain = true, growing = true, earned = -61}, {width = 4, height = 1, waiting = true}},
  spent = {595, 590, 585, 582, 578, 575, 545, 540, 492, 487, 482, 478, 475, 470, 465, 460, 457, 452, 448, 443, 440, 435, 431, 426, 421,
           344, 339, 335, 331, 301, 297, 280, 276, 271, 266, 263, 260, 257, 254, 251, 246, 236, 233, 229, 225, 221, 216, 213, 210, 206,
           201, 187, 184, 180, 177, 173, 169},
}

-- The frames the decision ran in that game, from the read to the plan chosen.
local DECISION_FRAMES = 17

---A route of swaps pressed every other frame.
---@param swaps integer
---@return string[]
local function swapsEveryOtherFrame(swaps)
  local route = {}
  for _ = 1, swaps do
    route[#route + 1] = PanelRoute.SWAP
    route[#route + 1] = PanelRoute.IDLE
  end

  return route
end

local function testNoPlanWaitsForTheAllowancePastTheDropOfTheBlockItWasReadBefore()
  local _, stack, player = seatedOn(A_BLOCK_DROPPING_AS_THE_DECISION_RUNS)
  local implementation = player.implementation
  local breaksABlock = {worth = {garbage = 1}}
  -- The shortest route the window covers only after a wait, and a read that saw the block drop just as that wait ends.
  local route, waits = nil, nil
  for swaps = 1, player.inputBudget.limit do
    local delay = implementation:allowanceFor(nil)(breaksABlock, swapsEveryOtherFrame(swaps))
    if delay and delay > 0 then
      route, waits = swapsEveryOtherFrame(swaps), delay
      break
    end
  end
  assert(route and waits < DECISION_FRAMES, "vs self seed 20261331 frame 1739: no route waits for the allowance under "
                                            .. DECISION_FRAMES .. " frames")

  implementation.coming = {width = 4, height = 1, col = 1, frames = waits}
  implementation.readAt = stack.clock - DECISION_FRAMES
  local delay = implementation:allowanceFor(nil)(breaksABlock, route)
  assert(delay == nil, string.format("vs self seed 20261331 frame 1739: chosen %d frames after a read that saw the block drop in %d,"
                                     .. " a plan waits %s frames for the allowance", DECISION_FRAMES, waits, tostring(delay)))
end

---A copy of the arena's input window as it stands.
---@param budget InputBudget
---@return InputBudget
local function budgetCopy(budget)
  local copy = InputBudget.new(budget.limit, budget.window)
  for index = budget.oldest, budget.newest do
    copy:spend(budget.spent[index])
  end
  for bit, down in pairs(budget.held) do
    copy.held[bit] = down
  end

  return copy
end

---Whether the arena asks for every frame of a queue begun on this frame: a frame with nothing left in the window is not
---asked for and stalls the queue (computerPlayer, InputBudget).
---@param budget InputBudget
---@param clock integer the frame the queue's first input is pressed on
---@param queue string[] encoded inputs
---@return boolean
local function arenaAsksForEveryFrame(budget, clock, queue)
  local window = budgetCopy(budget)
  for index, input in ipairs(queue) do
    local frame = clock + index - 1
    if not window:allows(frame) then
      return false
    end
    window:press(input, frame)
  end

  return true
end

---Whether the arena presses a route behind the queue, after some idle frames of no more than the most, without a stall.
---@param budget InputBudget
---@param clock integer
---@param planned string[] the encoded inputs queued ahead
---@param waits integer the idle frames queued between them and the route
---@param route string[] the route, as PanelRoute steps
---@param most number
---@return boolean
local function arenaPressesItWithin(budget, clock, planned, waits, route, most)
  for delay = 0, math.floor(most) do
    local queue = {}
    for _, input in ipairs(planned) do
      queue[#queue + 1] = input
    end
    for _ = 1, waits + delay do
      queue[#queue + 1] = KeyDataEncoding.idle
    end
    for _, step in ipairs(route) do
      queue[#queue + 1] = STEP_KEYS[step]
    end
    if arenaAsksForEveryFrame(budget, clock, queue) then
      return true
    end
  end

  return false
end

-- The CPU against Haste-1, versus seed 1057332260 at level 10, frame 720: a one row block lies on a stack of seven rows,
-- three more are a few frames off, and the clear of the block on offer takes 52 presses over 218 frames with 23 left in
-- the window. The CPU asked whether the stack stands until the window covers it, counting all 52 presses as made at once:
-- 418 frames, past the 571 before the stack rises into the top less its 218. The arena asks for each press on its own
-- frame, and every one of them has the allowance after a wait of under 90 frames.
local CLEAR_THE_STACK_STANDS_FOR = {
  seed = 1057332260, cursor = {4, 2},
  rows = {"000000", "000000", "000000", "000000", "000000", "aaaaaa", "400000", "100006", "500002", "620004", "310003", "244401"},
  rising = {"154565", "4fB641", "535cB6", "D6c545"}, revealed = {"212354", "524131", "262424", "314652", "241464", "414142"},
  fields = {displacement = 3, rise_timer = 7, stop_time = 10, pre_stop_time = 59, shake_time = 1, has_risen = true, manual_raise_yet = true,
            n_active_panels = 3, panels_cleared = 20, peak_shake_time = 42, rise_lock = true},
  speedUpIn = 180,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 1, col = 2, state = "matched", timer = 38, combo_index = 1, combo_size = 3},
    {row = 1, col = 3, state = "matched", timer = 38, combo_index = 2, combo_size = 3},
    {row = 1, col = 4, state = "matched", timer = 38, combo_index = 3, combo_size = 3},
  },
  pieces = {{width = 6, height = 1, isChain = true, arrives = 15}, {width = 3, height = 1, arrives = 15},
            {width = 3, height = 1, arrives = 15}},
  sends = {},
  spent = {454, 434, 431, 428, 424, 421, 417, 412, 333, 330, 325, 321, 318, 313, 310, 306, 303, 262, 258, 253, 248, 243, 240, 235, 232, 227,
           222, 217, 181, 178, 173, 168, 163, 159, 155, 131, 127, 123, 118, 114, 100, 84, 81, 78, 74, 56, 37, 34, 31, 28, 23, 18, 14},
}

---Each time the CPU asks whether the stack stands until a clear's presses are made, in the frames after a cut, the answer
---the arena gives: whether it asks for every frame of the clear's route, after a wait, before the stack's standing runs out.
---@param situation CpuVersusSituation
---@param frames integer
---@return string[] disagreements each as the frame after the cut, the CPU's answer and the arena's
---@return integer asked how many times it was asked
local function standingAnswersAgainstTheArena(situation, frames)
  local match, stack, player = seatedOn(situation)
  local implementation = player.implementation
  local cut = stack.clock
  local disagreements, asked = {}, 0
  local standsUntil = implementation.standsUntil
  implementation.standsUntil = function(self, inputs)
    local answer = standsUntil(self, inputs)
    local standing = Health.framesInHand(stack, self.standing)
                     or Rise.framesUntilTopped(stack, consts.SPEED_TO_RISE_TIME[stack.speed], Raise.rowsOccupied(stack))
    local planned, waits = self.plannedInputs, self:keysAtRestWait(inputs)
    local most = standing and standing - #planned - waits - #inputs or player.inputBudget.window
    local arena = most >= 0 and arenaPressesItWithin(player.inputBudget, stack.clock, planned, waits, inputs, most)
    asked = asked + 1
    if answer ~= arena then
      disagreements[#disagreements + 1] = string.format("%d: The CPU %s, the arena %s", stack.clock - cut, tostring(answer),
                                                        tostring(arena))
    end

    return answer
  end
  playOn(match, stack, frames)

  return disagreements, asked
end

local function testTheStackStandsForAClearEachOfWhosePressesTheArenaAsksFor()
  local forms = {
    original = CLEAR_THE_STACK_STANDS_FOR,
    recolored = recolored(CLEAR_THE_STACK_STANDS_FOR, "341265"),
    mirrored = mirrored(CLEAR_THE_STACK_STANDS_FOR),
    ["presses made 20 frames earlier"] = aged(CLEAR_THE_STACK_STANDS_FOR, 20),
    ["presses made 20 frames later"] = aged(CLEAR_THE_STACK_STANDS_FOR, -20),
  }
  local failed = {}
  for name, situation in pairs(forms) do
    local disagreements, asked = standingAnswersAgainstTheArena(situation, 120)
    if asked == 0 then
      failed[#failed + 1] = name .. ": never asked"
    end
    for _, disagreement in ipairs(disagreements) do
      failed[#failed + 1] = name .. " " .. disagreement
    end
  end
  assert(#failed == 0, "versus seed 1057332260 frame 720:\n" .. table.concat(failed, "\n"))
end

-- Towers of eight at column 1 and columns 5-6 with a 6x4 chain block and a 4x1 block 36 frames out and the CPU's own
-- 3-chain running (challenge difficulty 6 stage 2, seed 478745377, frame 690). It died 157 frames after the cut.
local TOWERS_UNDER_A_COMING_CHAIN_BLOCK = {
  seed = 478745377, cursor = {9, 5},
  rows = {"000000", "000000", "000000", "000000", "200020", "600044", "300035", "100016", "230061", "110054", "560016", "500012"},
  rising = {"251623", "1c425B", "21Cf35", "f341E2"}, revealed = {"623162", "562621", "656412", "232161", "561542", "643231"},
  fields = {rise_timer = 7.5, stop_time = 58, chain_counter = 3, has_risen = true, manual_raise_yet = true, n_active_panels = 3,
            n_prev_active_panels = 3, panels_cleared = 22, rise_lock = true, top_cur_row = 12},
  speedUpIn = 210,
  dropColumns = {1, 1, 1, 1, 1, 1},
  cells = {
    {row = 2, col = 2, state = "hovering", timer = 2, chaining = true},
    {row = 3, col = 2, state = "hovering", timer = 2, chaining = true},
    {row = 4, col = 2, state = "hovering", timer = 2, chaining = true},
  },
  pieces = {{width = 6, height = 4, isChain = true, arrives = 36}, {width = 4, height = 1, arrives = 36}},
  sends = {{at = 23, link = true}, {at = 90, chainEnds = true}},
  spent = {445, 426, 423, 419, 400, 397, 392, 374, 370, 367, 362, 359, 355, 352, 348, 345, 342, 338, 334, 331, 328, 325, 321, 318, 284,
           279, 274, 270, 252, 249, 245, 240, 236, 233, 229, 224, 219, 214, 208, 203, 200, 195, 190, 185, 160, 140, 123},
}

-- The same game 12 and 6 frames earlier: the chain's last clear popping, then the panel above it hovering.
local QUEUE_FORGOTTEN_UNDER_A_GROWING_CHAIN_EARLIER = {
  seed = 682872841, cursor = {2, 4},
  rows = {"000000", "000000", "600000", "300000", "100000", "300050", "400040", "600040", "100030", "300040", "820020", "655540"},
  rising = {"264323", "6D62c4", "E1e453", "354b4E"}, revealed = {"546452", "425213", "561425", "413636", "641564", "414613"},
  fields = {displacement = 5, rise_timer = 1, speed = 37, stop_time = 70, pre_stop_time = 6, chain_counter = 7, has_risen = true,
            manual_raise_yet = true, metalPanelsQueued = 2, n_active_panels = 3, n_prev_active_panels = 3, panels_cleared = 131,
            rise_lock = true},
  speedUpIn = 854,
  dropColumns = {1, 1, 2, 2, 2, 1},
  cells = {
    {row = 1, col = 2, state = "popped", timer = 6, chaining = true, combo_index = 1, combo_size = 3},
    {row = 1, col = 3, state = "popped", timer = 6, chaining = true, combo_index = 2, combo_size = 3},
    {row = 1, col = 4, state = "popping", timer = 6, chaining = true, combo_index = 3, combo_size = 3},
  },
  pieces = {{width = 5, height = 1, earned = -336}, {width = 3, height = 1, earned = -180},
            {width = 6, height = 6, isChain = true, growing = true, earned = -55}, {width = 6, height = 1, waiting = true},
            {width = 4, height = 1, waiting = true}, {width = 6, height = 1, isChain = true, waiting = true}},
  sends = {{at = 14, chainEnds = true}},
  spent = {597, 593, 590, 586, 583, 578, 575, 571, 566, 562, 557, 552, 548, 543, 539, 535, 532, 528, 524, 521, 518, 514, 510, 505, 469, 464,
           459, 372, 367, 326, 309, 305, 300, 297, 292, 289, 286, 218, 200, 196, 193, 178, 160, 154, 136, 133, 130, 127},
}

-- Challenge difficulty 8, stage 6, seed 20263957, frame 3380: a two-row block converts over the stack with 79 frames
-- of stop time in hand, its bottom row about to turn into panels. Nothing on the board clears the block, and the CPU
-- pressed the best plan anyway: a 146-frame combo it died 79 frames into, whose presses the falling row then broke.
-- Waiting for the row to show its panels offers a chain against the block 16 frames after the cut.
local CONVERTING_WITH_NOTHING_TO_CLEAR_IT = {
  seed = 20263957, cursor = {5, 1},
  rows = {"000000", "cccccc", "bbbbbb", "041323", "aaaaaa", "aaaaaa", "000000", "060000", "055230", "634346", "311255", "215434"},
  rising = {"426383", "51eB42", "B5241e", "5A42f4"}, revealed = {"626316", "245152", "612643", "325312", "534243", "461415"},
  fields = {rise_timer = 3.1875, speed = 35, pre_stop_time = 83, has_risen = true, highestGarbageIdMatched = 1, manual_raise_yet = true,
            metalPanelsQueued = 1, n_active_panels = 12, n_prev_active_panels = 12, panels_cleared = 94, rise_lock = true,
            top_cur_row = 12},
  speedUpIn = 220,
  dropColumns = {1, 1, 1, 2, 1, 1},
  cells = {
    {row = 7, col = 1, state = "matched", timer = 83, color = 1, height = 1, initial_time = 143, pop_index = 6, pop_time = 42,
     y_offset = -1},
    {row = 7, col = 2, state = "matched", timer = 83, color = 3, height = 1, initial_time = 143, pop_index = 5, pop_time = 49,
     y_offset = -1},
    {row = 7, col = 3, state = "matched", timer = 83, color = 2, height = 1, initial_time = 143, pop_index = 4, pop_time = 56,
     y_offset = -1},
    {row = 7, col = 4, state = "matched", timer = 83, color = 1, height = 1, initial_time = 143, pop_index = 3, pop_time = 63,
     y_offset = -1},
    {row = 7, col = 5, state = "matched", timer = 83, color = 6, height = 1, initial_time = 143, pop_index = 2, pop_time = 70,
     y_offset = -1},
    {row = 7, col = 6, state = "matched", timer = 83, color = 1, height = 1, initial_time = 143, pop_index = 1, pop_time = 77,
     y_offset = -1},
    {row = 8, col = 1, state = "matched", timer = 83, height = 1, initial_time = 143, pop_index = 10, pop_time = 0, y_offset = 0},
    {row = 8, col = 2, state = "matched", timer = 83, height = 1, initial_time = 143, pop_index = 10, pop_time = 7, y_offset = 0},
    {row = 8, col = 3, state = "matched", timer = 83, height = 1, initial_time = 143, pop_index = 10, pop_time = 14, y_offset = 0},
    {row = 8, col = 4, state = "matched", timer = 83, height = 1, initial_time = 143, pop_index = 9, pop_time = 21, y_offset = 0},
    {row = 8, col = 5, state = "matched", timer = 83, height = 1, initial_time = 143, pop_index = 8, pop_time = 28, y_offset = 0},
    {row = 8, col = 6, state = "matched", timer = 83, height = 1, initial_time = 143, pop_index = 7, pop_time = 35, y_offset = 0},
  },
  pieces = {{width = 5, height = 1, earned = -15}, {width = 3, height = 1, arrives = 27}, {width = 5, height = 1, waiting = true},
            {width = 4, height = 1, waiting = true}, {width = 4, height = 1, waiting = true}, {width = 4, height = 1, waiting = true},
            {width = 4, height = 1, waiting = true}},
  sends = {},
  spent = {595, 592, 588, 583, 578, 567, 562, 526, 513, 508, 503, 499, 488, 484, 481, 478, 475, 470, 466, 461, 394, 391, 388, 384, 375,
           367, 344, 341, 337, 333, 328, 324, 298, 294, 289, 286, 283, 180, 163, 160, 155, 116, 112, 108, 104, 101, 96, 91, 88, 85, 80, 72},
}

---Each time the CPU's queue ran out playing on from a situation, the time in hand it worked out the queue would leave
---beside the time the stack had when it did, as "frame: worked out / had".
---@param situation CpuVersusSituation
---@param frames integer
---@return string[]
local function timesTheQueueLeft(situation, frames)
  local match, stack, player = seatedOn(situation)
  local cpu = player.implementation
  local cut, wrong = stack.clock, {}
  local queued, planned = 0, nil
  playOn(match, stack, frames, function()
    if queued > 0 and #cpu.plannedInputs == 0 and planned then
      local had = Health.timeInHand(stack, standingOf(match, stack))
      local hadFrames = had and Health.framesOf(had)
      if hadFrames ~= planned then
        wrong[#wrong + 1] = string.format("%d: %s / %s", stack.clock - cut, tostring(planned), tostring(hadFrames))
      end
    end
    queued, planned = #cpu.plannedInputs, cpu.plannedTime and Health.framesOf(cpu.plannedTime)
  end)

  return wrong
end

local function testTheTimeAQueueLeavesIsTheTimeTheStackHas()
  local forms = {
    {"versus seed 682872841 frame 4546", QUEUE_FORGOTTEN_UNDER_A_GROWING_CHAIN_EARLIER},
    {"challenge seed 478745377 frame 690", TOWERS_UNDER_A_COMING_CHAIN_BLOCK},
    {"challenge seed 20263957 frame 3380", CONVERTING_WITH_NOTHING_TO_CLEAR_IT},
  }
  local failed = {}
  for _, form in ipairs(forms) do
    local wrong = timesTheQueueLeft(form[2], 120)
    if #wrong > 0 then
      failed[#failed + 1] = string.format("%s: the time the queue left, worked out / had, at %s", form[1], table.concat(wrong, ", "))
    end
  end
  assert(#failed == 0, table.concat(failed, "\n"))
end

---The highest row holding a panel that is not a block.
---@param stack Stack
---@return integer
local function panelTop(stack)
  for row = stack.height, 1, -1 do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if not panel.isGarbage and panel.color ~= 0 then
        return row
      end
    end
  end

  return 0
end

-- Challenge stage 4 seed 20267290 at difficulty 8, frame 650, with nothing on its way: six rows, raised there in
-- attackRaise, whose target is eight. Six rows is past the low board attackRaise is for, and the target is seven; the
-- target was read with the mode of the decision before, and the board went to eight.
local SIX_ROWS_RAISED_OUT_OF_ATTACK_RAISE = {
  seed = 20267290, cursor = {4, 3},
  rows = {"000000", "000000", "000000", "000000", "000000", "000000", "000004", "000006", "200061", "445012", "636424", "541635"},
  rising = {"414326", "23F46c", "541cA6", "bC2545"}, revealed = {"163151", "456216", "543165", "431643", "546312", "451545"},
  fields = {rise_timer = 7.5, has_risen = true, manual_raise_yet = true, panels_cleared = 20, top_cur_row = 12},
  speedUpIn = 250,
  dropColumns = {1, 1, 1, 1, 1, 1},
  pieces = {},
}

local function testTheRaiseTargetIsTheModeOfThisDecision()
  local match, stack, player = seatedOn(SIX_ROWS_RAISED_OUT_OF_ATTACK_RAISE)
  player.implementation.stance.mode = "attackRaise"
  local top = 0
  playOn(match, stack, 120, function()
    top = math.max(top, panelTop(stack))
  end)
  assert(top <= 7, "challenge stage 4 seed 20267290 frame 650, nothing coming: raised out of attackRaise to " .. top .. " rows")
end

testNoPlanWaitsForTheAllowancePastTheDropOfTheBlockItWasReadBefore()
testTheStackStandsForAClearEachOfWhosePressesTheArenaAsksFor()
testALandingKeepsItsPlaceInTheQueueWhileTheHeadIsHeld()
testTheMemoryAGameHoldsLevelsOff()
testAGameDroppedMidLookaheadIsCollected()
testBoardsAreGivenBackAndUsedAgain()
testTheTimeAQueueLeavesIsTheTimeTheStackHas()
testTheRaiseTargetIsTheModeOfThisDecision()
