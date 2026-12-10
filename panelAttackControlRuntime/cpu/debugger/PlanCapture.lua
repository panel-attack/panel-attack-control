-- Reads the state-based CPU's plan each frame while a track records: its queued route, the board it expects,
-- every plan it ranked (through the CPU's observer, or the alternativesListener hook of a CPU from before it), its mode and
-- the block on its way.
-- Boards are copied out as snapshot strings because the CPU's boards are pooled.
-- A CPU without the hook or without the state-based CPU's fields still gets its route and stop time read.
local KeyDataEncoding = require("common.data.KeyDataEncoding")

local PlanCapture = {}

-- One swap of a plan's route, or one place on its cursor's path
---@class PlanSwap
---@field row integer engine row, 1 at the bottom
---@field col integer the swap's left column, or the cursor's column
---@field at integer? the press of the route the swap goes out on, 0 for one pressed on the frame it was read
---@field held boolean? the swap is one held back for the block on its way

-- A block on a plan's board, its top row counted down from the board's top
---@class PlanBlock
---@field top integer
---@field left integer
---@field width integer
---@field height integer
---@field metal boolean

-- One plan the CPU ranked, copied out of its pooled plans
---@class PlanAlternative
---@field name string the finder that produced it
---@field moves integer
---@field garbage integer garbage it sends, in panels
---@field chain integer chain length, 0 for none
---@field combo integer largest combo, 0 for none
---@field picked boolean
---@field reason string? why it won or lost the ranking
---@field cut string? on a plan a rule took off the offer before the ranking, the rule's reason; cut plans follow the ranked ones
---@field lasts integer? frames from its decision's start the plan leaves the stack at the least, its presses and the time in
--- hand after them; nil where the health is not counting
---@field diesOn integer? the frame that time runs out on, the frame its health starts to drain
---@field diesPressing boolean? the stack tops out before the plan's last press; `diesOn` is that frame
---@field detail string its moves as text
---@field swaps {row: integer, col: integer}[] the swaps that make its moves
---@field expectedBoard string? Board.snapshot string of the board it leads to
---@field expectedBlocks PlanBlock[]? the blocks on that board

-- What the CPU planned on one frame of one seat: kept for the frames it decided on and those its plan changed on
---@class PlanFrame
---@field frame integer the stack clock this plan was read on
---@field seat integer
---@field decided boolean true on the frame a new decision was made, false when the plan is carried over
---@field route {swaps: PlanSwap[], cursorPath: PlanSwap[], raises: integer} swaps in press order, cursor places in walk order
---@field noPlan boolean? nothing was picked and nothing is left to press, so the board the CPU holds is an older plan's
---@field expectedBoard string? Board.snapshot string of the board the plan leads to, never a pooled board
---@field expectedBlocks PlanBlock[]? the blocks on that board
---@field alternatives PlanAlternative[] ranked best first, empty when nothing was ranked this frame
---@field mode string the mode the state-based CPU's last decision ranked its plans in
---@field modeWhy string? what on the board put it in that mode, and the frame the live board was read on
---@field coming {width: integer, height: integer, col: integer, frames: integer, growing: boolean}? the block on its way
---@field stopTime integer frames of stop time, pre-stop included
---@field framesInHand integer? Priority.framesInHand at the decision
---@field queued {description: string, left: integer}[] the plans waiting in the CPU's queue
---@field readAt integer? decided frames: the frame the board the decision was made on was read
---@field live boolean? decided frames: whether the plan was made on the live board, false past the queue

-- How many ranked plans a decision keeps; the state-based CPU can offer dozens on a garbage-heavy board.
PlanCapture.MOST_ALTERNATIVES = 12

local captureStates = setmetatable({}, {__mode = "k"})

---The CPU itself, out of the ComputerPlayer that ComputerPlayer.load hands back
---@param cpu table
---@return table
local function getImplementation(cpu)
  return type(cpu.implementation) == "table" and cpu.implementation or cpu
end

---@param cpu table
---@return table
local function ensureCaptureState(cpu)
  local state = captureStates[cpu]
  if not state then
    state = {inputs = {}, lastFrame = nil, cursorAfter = {}, pending = nil, mode = nil, coming = nil, board = nil,
             framesInHand = nil, queueKey = nil}
    captureStates[cpu] = state
  end

  return state
end

---The moves of a ranked plan as text, "(r3 c2->4)" each
---@param moves table[]?
---@return string
local function formatMoves(moves)
  local out = {}
  for index, move in ipairs(moves or {}) do
    out[index] = string.format("(r%s c%s->%s)", tostring(move.row), tostring(move.fromCol), tostring(move.toCol))
  end

  return table.concat(out, " ")
end

---A plan's moves as the swaps that make them, a slide over several columns one swap per column, for drawing a ranked plan
---@param moves table[]? SbMove, {row, fromCol, toCol}
---@return {row: integer, col: integer}[]
local function toSwaps(moves)
  local swaps = {}
  for _, move in ipairs(moves or {}) do
    if move.row and move.fromCol and move.toCol then
      local step = move.toCol > move.fromCol and 1 or -1
      for col = move.fromCol, move.toCol - step, step do
        swaps[#swaps + 1] = {row = move.row, col = math.min(col, col + step)}
      end
    end
  end

  return swaps
end

---One ranked plan as the panel lists it and a preview draws it
---@param answer table SbMoveSequence
---@param picked boolean
---@param reason string?
---@param lasting {lasts: integer, diesOn: integer, diesPressing: boolean?}? how long the plan leaves the stack
---@return PlanAlternative
local function toAlternative(answer, picked, reason, lasting)
  local worth = answer.worth or {}
  lasting = lasting or {}

  return {
    lasts = lasting.lasts,
    diesOn = lasting.diesOn,
    diesPressing = lasting.diesPressing,
    name = tostring(answer.name),
    moves = #(answer.moves or {}),
    garbage = worth.garbage or 0,
    chain = worth.chain or 0,
    combo = worth.combo or 0,
    picked = picked,
    reason = reason,
    detail = formatMoves(answer.moves),
    swaps = toSwaps(answer.moves),
    expectedBoard = PlanCapture.toSnapshot(answer.board),
    expectedBlocks = PlanCapture.listBlocks(answer.board),
  }
end

---Copies a ranking out of the CPU's pooled plans
---@param ranked table[]
---@param picked table? the shortlist entry the CPU chose, {answer, inputs, ...}
---@param context table {rankMode, live, inHand, readAt}
---@param passedOver table? why the CPU did not keep each plan it looked at, by plan
---@param cut {answer: table, why: string}[]? the plans a rule took off the offer before the ranking, listed after it
---@param lasting table<table, table>? how long each ranked plan leaves the stack, by plan
---@return PlanAlternative[]
local function copyRanking(ranked, picked, context, passedOver, cut, lasting)
  lasting = lasting or {}
  local pickedAnswer = picked and picked.answer
  local pickedIndex
  for index, answer in ipairs(ranked) do
    if answer == pickedAnswer then
      pickedIndex = index
    end
  end
  local alternatives = {}
  for index = 1, math.min(#ranked, PlanCapture.MOST_ALTERNATIVES) do
    local answer = ranked[index]
    local reason
    if index == pickedIndex then
      reason = "picked, " .. tostring(context.rankMode) .. " ranking, " .. (context.live and "live" or "projected") .. " board"
    elseif passedOver and passedOver[answer] then
      reason = "passed over: " .. passedOver[answer]
    elseif pickedIndex and index < pickedIndex then
      reason = "ranked above the pick, passed over"
    elseif not pickedIndex then
      reason = "nothing picked"
    end
    alternatives[index] = toAlternative(answer, index == pickedIndex, reason, lasting[answer])
  end
  if pickedIndex and pickedIndex > PlanCapture.MOST_ALTERNATIVES then
    local answer = ranked[pickedIndex]
    alternatives[#alternatives + 1] = toAlternative(answer, true, "picked at rank " .. pickedIndex, lasting[answer])
  end
  for index = 1, math.min(#(cut or {}), PlanCapture.MOST_ALTERNATIVES) do
    local alternative = toAlternative(cut[index].answer, false, nil)
    alternative.cut = cut[index].why
    alternatives[#alternatives + 1] = alternative
  end

  return alternatives
end

---@param alternatives PlanAlternative[]
---@return boolean
local function hasPickedAlternative(alternatives)
  for _, alternative in ipairs(alternatives) do
    if alternative.picked then
      return true
    end
  end
  return false
end

local CPU_MODULES = "common.engine.computerPlayers.StateBasedCPU."

---How long each plan the state-based CPU ranked leaves the stack at the least, as its Survival works it out: the frames
---of its presses and the time in hand they leave, or the frame the stack tops out on before the last of them. Standing
---still leaves the time in hand. Each plan is routed silently, and the passes that spends are put back, so play is as it
---would be with nothing watching.
---@param decision table the CPU's SbDecision, told before the shortlist
---@return table<table, {lasts: integer, diesOn: integer, diesPressing: boolean?}>?
local function computeLasting(decision)
  local time, route, from = decision.time, decision.route, decision.timedFrom
  if not (time and route and from) then
    return nil
  end
  -- required here rather than at the top: only checkouts with the state-based CPU have these modules, and only its
  -- observer hands over a decision with the time and route that reach this line
  local Board = require(CPU_MODULES .. "Board")
  local Health = require(CPU_MODULES .. "Health")
  local Priority = require(CPU_MODULES .. "Priority")
  local Survival = require(CPU_MODULES .. "Survival")
  local passes = Board.passes
  local lasting = {}
  for index, answer in ipairs(decision.ranked) do
    if index > PlanCapture.MOST_ALTERNATIVES then
      break
    end
    if #(answer.moves or {}) == 0 and not answer.waits then
      local lasts = Health.framesOf(time)
      lasting[answer] = {lasts = lasts, diesOn = from + lasts}
    else
      local held = answer.held
      local inputs, _, pressedAt = route(answer, true)
      answer.held = held
      if inputs and pressedAt then
        local timed = Priority.withItsMatch(answer.moves, pressedAt, time, answer)
        local dies = Survival.diesAt(timed, inputs, pressedAt, time)
        if dies then
          lasting[answer] = {lasts = dies, diesOn = from + dies, diesPressing = true}
        else
          local lasts = #inputs + Health.framesOf(Survival.left(timed, inputs, pressedAt, time))
          lasting[answer] = {lasts = lasts, diesOn = from + lasts}
        end
      end
    end
  end
  Board.passes = passes

  return lasting
end

-- Turns on what the CPU needs to report: its observer told of every decision that ranked plans, or on a CPU from before
-- the observer, its alternatives listener
---@param cpu table a loaded computer player
function PlanCapture.attach(cpu)
  cpu = getImplementation(cpu)
  local state = ensureCaptureState(cpu)
  local function onRanked(ranked, picked, context, passedOver, cut, lasting)
    state.pending = {alternatives = copyRanking(ranked, picked, context or {}, passedOver, cut, lasting),
                     framesInHand = context and context.inHand, readAt = context and context.readAt, live = context and context.live,
                     rankMode = context and context.rankMode, modeWhy = context and context.modeWhy}
  end
  if type(cpu.setObserver) ~= "function" then
    cpu.alternativesListener = onRanked
    return
  end
  local lasting
  cpu:setObserver({ranked = function(_, _, decision)
    lasting = computeLasting(decision)
  end, decided = function(_, decided, decision)
    if decision.ranked then
      local reading, time = decision.reading, decision.time
      -- The frames in hand as Priority.framesOf counts them.
      onRanked(decision.ranked, decision.pick, {rankMode = reading.rankMode, modeWhy = reading.modeWhy, live = reading.live,
                                              inHand = time and time.inHand + (time.rise or 0), readAt = decided.readAt},
             decision.passedOver, decision.cut, lasting)
      lasting = nil
    end
  end})
end

---The board a state-based CPU plan leads to, in Board.snapshot's form (rows top first, "#" for garbage, then the clearing marks)
---@param board table? an SbBoard
---@return string?
function PlanCapture.toSnapshot(board)
  if type(board) ~= "table" or type(board.cells) ~= "table" or not board.height or not board.width then
    return nil
  end
  local colors, clearing = {}, {}
  for row = board.height, 1, -1 do
    local line, marks = {}, {}
    local cells = board.cells[row] or {}
    for col = 1, board.width do
      local cell = cells[col] or {}
      -- a block's cells whose colors are shown as it turns into panels keep them
      local hidden = cell.isGarbage and not (cell.color and cell.color >= 1 and cell.color <= 8)
      line[col] = hidden and "#" or tostring(cell.color or 0)
      marks[col] = (cell.matching or cell.clearing) and "c" or "."
    end
    colors[#colors + 1] = table.concat(line)
    clearing[#clearing + 1] = table.concat(marks)
  end

  return table.concat(colors, "/") .. "|" .. table.concat(clearing, "/")
end

---Each garbage block on a board as an outline in snapshot rows (1 at the top), so a ghost can draw it whole
---@param board table a state-based CPU board
---@return PlanBlock[]?
function PlanCapture.listBlocks(board)
  if type(board) ~= "table" or type(board.cells) ~= "table" or not board.height or not board.width then
    return nil
  end
  local byBlock, blocks = {}, {}
  for row = board.height, 1, -1 do
    local top = board.height - row + 1
    local cells = board.cells[row] or {}
    for col = 1, board.width do
      local cell = cells[col] or {}
      if cell.isGarbage and cell.block ~= nil then
        local block = byBlock[cell.block]
        if not block then
          block = {top = top, left = col, right = col, bottom = top, metal = cell.metal == true}
          byBlock[cell.block] = block
          blocks[#blocks + 1] = block
        end
        block.left, block.right = math.min(block.left, col), math.max(block.right, col)
        block.bottom = math.max(block.bottom, top)
      end
    end
  end
  for _, block in ipairs(blocks) do
    block.width, block.height = block.right - block.left + 1, block.bottom - block.top + 1
    block.right, block.bottom = nil, nil
  end

  return blocks
end

---The presses still to come: the queue, then a swap held for the block on its way
---@param cpu table
---@return string[] inputs
---@return integer heldFrom index of the first held press, past the end when none
local function listPressesAhead(cpu)
  local inputs = {}
  for index, input in ipairs(cpu.plannedInputs or {}) do
    inputs[index] = input
  end
  local heldFrom = #inputs + 1
  local held = cpu.heldSwap
  if type(held) == "table" and type(held.inputs) == "table" then
    for _, input in ipairs(held.inputs) do
      inputs[#inputs + 1] = input
    end
  end

  return inputs, heldFrom
end

local DIRECTION_OF = {
  [KeyDataEncoding.up] = {row = 1, col = 0},
  [KeyDataEncoding.down] = {row = -1, col = 0},
  [KeyDataEncoding.left] = {row = 0, col = -1},
  [KeyDataEncoding.right] = {row = 0, col = 1},
}

---Walks the presses from the stack's cursor: every swap with the frame it goes out on, and every cursor position.
---The cursor moves as the engine moves it: on the first frame a direction is pressed, and while it stays held only
---once the repeat delay has run out, so two presses of one direction on consecutive frames move it once.
---@param stack table engine stack
---@param inputs string[] encoded presses, one per frame
---@param heldFrom integer
---@return {swaps: PlanSwap[], cursorPath: PlanSwap[], raises: integer} route
---@return {row: integer, col: integer}[] cursorAt where the cursor stands after each press, [1] before any
function PlanCapture.routeOf(stack, inputs, heldFrom)
  local row, col = stack.cur_row or 1, stack.cur_col or 1
  local top = stack.top_cur_row or stack.height or 12
  local lastCol = (stack.width or 6) - 1
  local wait = stack.cur_wait_time or 20
  local held, timer = DIRECTION_OF[KeyDataEncoding[stack.cursorDirection or ""] or ""], stack.cur_timer or 0
  local swaps, path, raises = {}, {{row = row, col = col}}, 0
  local cursorAt = {path[1]}
  for index, input in ipairs(inputs) do
    local direction = DIRECTION_OF[input]
    if direction == held then
      if timer ~= wait then
        timer = timer + 1
      end
    else
      held, timer = direction, 0
    end
    if held and (timer == 0 or timer == wait) then
      row = math.max(1, math.min(row + held.row, top))
      col = math.max(1, math.min(col + held.col, lastCol))
      path[#path + 1] = {row = row, col = col}
    end
    if timer ~= wait then
      timer = timer + 1
    end
    if input == KeyDataEncoding.swap then
      swaps[#swaps + 1] = {row = row, col = col, at = index, held = index >= heldFrom or nil}
    elseif input == KeyDataEncoding.raise then
      raises = raises + 1
    end
    cursorAt[index + 1] = path[#path]
  end

  return {swaps = swaps, cursorPath = path, raises = raises}, cursorAt
end

---Whether the presses now are the last capture's with some of its head pressed, and how many
---@param before string[]
---@param now string[]
---@param elapsed integer frames since the last capture
---@return integer? pressed
local function findPressedCount(before, now, elapsed)
  for pressed = math.min(elapsed, #before), 0, -1 do
    if #before - pressed == #now then
      local same = true
      for index = 1, #now do
        if now[index] ~= before[index + pressed] then
          same = false
          break
        end
      end
      if same then
        return pressed
      end
    end
  end

  return nil
end

---@param coming table?
---@return table?
local function copyComing(coming)
  if type(coming) ~= "table" then
    return nil
  end

  return {width = coming.width, height = coming.height, col = coming.col, frames = coming.frames, growing = coming.growing == true}
end

---@param a table?
---@param b table?
---@return boolean
local function isSameBlock(a, b)
  if a == nil or b == nil then
    return a == b
  end

  return a.width == b.width and a.height == b.height and a.col == b.col and a.growing == b.growing
end

---What each queued plan says it is, its first line only (the rest is the board it was read on)
---@param cpu table
---@return {description: string, left: integer}[]
local function listQueuedPlans(cpu)
  local out = {}
  for index, plan in ipairs(cpu.queuedPlans or {}) do
    local description = tostring(plan.description or "")
    local firstLine = string.match(description, "^[^\n]*") or description
    out[index] = {description = string.gsub(firstLine, ":$", ""), left = plan.left or 0}
  end

  return out
end

-- The CPU's plan on this frame, nil when nothing changed since the last capture
---@param cpu table
---@param stack table the engine stack it plays
---@param frame integer
---@param seat integer
---@return PlanFrame?
function PlanCapture.capture(cpu, stack, frame, seat)
  if not cpu or not stack then
    return nil
  end
  cpu = getImplementation(cpu)
  local state = ensureCaptureState(cpu)
  local inputs, heldFrom = listPressesAhead(cpu)
  local decided = state.pending ~= nil
  -- the mode the state-based CPU's last decision ranked its plans in, which says why; before one it keeps its mode on its
  -- stance, and older CPUs kept it on themselves
  if decided and state.pending.modeWhy then
    state.rankMode = state.pending.rankMode
    state.modeWhy = string.format("%s (read on frame %s)", state.pending.modeWhy, tostring(cpu.stance and cpu.stance.readOn))
  end
  local mode = tostring(state.rankMode or cpu.mode or cpu.stance and cpu.stance.mode or cpu.name or "none")
  local coming = copyComing(cpu.coming)
  local board = PlanCapture.toSnapshot(cpu.plannedBoard)
  local changed = decided or state.lastFrame == nil or mode ~= state.mode or not isSameBlock(coming, state.coming)
                  or board ~= state.board
  if not changed then
    local pressed = findPressedCount(state.inputs, inputs, frame - state.lastFrame)
    -- A press walked off the head of the queue moves the cursor where the route said; a row rising moves it too
    local cursor = pressed and state.cursorAfter[pressed + 1]
    changed = pressed ~= math.min(frame - state.lastFrame, #state.inputs) or not cursor
              or cursor.row ~= stack.cur_row or cursor.col ~= stack.cur_col
  end
  if not changed then
    return nil
  end

  local route, cursorAfter = PlanCapture.routeOf(stack, inputs, heldFrom)
  -- A plan decided this frame may have pressed its first swap already, from where the cursor stands
  local pressedNow = decided and stack.confirmedInput and stack.confirmedInput[stack.clock]
  if pressedNow == KeyDataEncoding.swap then
    table.insert(route.swaps, 1, {row = stack.cur_row, col = stack.cur_col, at = 0})
  end
  if decided then
    state.framesInHand = state.pending.framesInHand
    -- Nothing picked and nothing left to press: the board the CPU holds is the last plan's, not this decision's
    state.noPlanBoard = not hasPickedAlternative(state.pending.alternatives) and #inputs == 0 and board or nil
  end
  local noPlan = state.noPlanBoard ~= nil and board == state.noPlanBoard
  if not noPlan then
    state.noPlanBoard = nil
  end
  -- false on a projected board, so not read with `and ... or`
  local live
  if decided then
    live = state.pending.live
  end
  local plan = {
    frame = frame,
    seat = seat,
    decided = decided,
    route = route,
    noPlan = noPlan or nil,
    expectedBoard = not noPlan and board or nil,
    expectedBlocks = not noPlan and PlanCapture.listBlocks(cpu.plannedBoard) or nil,
    alternatives = decided and state.pending.alternatives or {},
    mode = mode,
    modeWhy = state.modeWhy,
    coming = coming,
    stopTime = (stack.stop_time or 0) + (stack.pre_stop_time or 0),
    framesInHand = state.framesInHand,
    queued = listQueuedPlans(cpu),
    readAt = decided and state.pending.readAt or nil,
    live = live,
  }
  state.pending = nil
  state.inputs, state.lastFrame, state.cursorAfter = inputs, frame, cursorAfter
  state.mode, state.coming, state.board = mode, coming, board

  return plan
end

return PlanCapture
