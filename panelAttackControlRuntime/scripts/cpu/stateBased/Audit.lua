-- Plays every plan the state-based CPU ranks on the engine and holds each finder to what it said the plan would do, for
-- StateBasedCPUWatch.
--
-- Not a decision and never part of one. The ranking is worked out on boards the CPU settles by hand, and until each
-- finder's claims have been checked against the game there is no way to know which of them is worth believing. So every
-- plan is played and its claims counted, and nothing about the play changes: no pass is charged and the frame is never
-- handed back, the routes it works out draw from a generator that is put back afterwards, and it plays on a shadow of its
-- own. It spends far more of a frame than any decision may, so the harness lifts the thinking limit for it.
local CPU_MODULES = "common.engine.computerPlayers.StateBasedCPU."
local Board = require(CPU_MODULES .. "Board")
local Chains = require(CPU_MODULES .. "Chains")
local PanelRoute = require(CPU_MODULES .. "PanelRoute")
local Priority = require(CPU_MODULES .. "Priority")
local Rise = require(CPU_MODULES .. "Rise")
local Shadow = require(CPU_MODULES .. "Shadow")
local ClaimAudit = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.ClaimAudit")
local Claims = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.Claims")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local consts = require("common.engine.consts")

-- How many of a ranking's plans are played on the engine. Generous rather than unbounded: a ranking that offers a hundred
-- and twenty nine plans would otherwise spend a minute of engine on one frame of one puzzle, and the plans past the first
-- handful are ones no version would ever reach.
local AUDIT_WIDTH = 12

-- How long the CPU holds a plan made on the board the queue leads to for the live board to reach it.
local PROJECTION_FRAMES = 180

-- How many running chain misses a game keeps written out for the report.
local RUNNING_EXAMPLES = 6

-- What standing still is pressed with.
local NO_PRESSES = {}

-- What each of PanelRoute's words is in the engine's own encoding.
local ENCODED = {
  [PanelRoute.IDLE] = KeyDataEncoding.idle,
  [PanelRoute.UP] = KeyDataEncoding.up,
  [PanelRoute.DOWN] = KeyDataEncoding.down,
  [PanelRoute.LEFT] = KeyDataEncoding.left,
  [PanelRoute.RIGHT] = KeyDataEncoding.right,
  [PanelRoute.SWAP] = KeyDataEncoding.swap,
  [PanelRoute.RAISE] = KeyDataEncoding.raise,
}

---@class StateBasedCPUAudit
---@field watch StateBasedCPUWatch
---@field tallies table<string, table> what each finder claimed and what the engine did, by finder name
---@field examples string[] plans pressed into a running chain whose claim the engine did not hold, and plans the engine
---showed outranking the first it played, written out
---@field outranked integer plans the engine showed beating the highest ranked one it played, for no more swaps
---@field shadow SbShadow?
local Audit = {}
Audit.__index = Audit

---@param watch StateBasedCPUWatch
---@return StateBasedCPUAudit
function Audit.new(watch)
  return setmetatable({watch = watch, tallies = {}, examples = {}, outranked = 0, copy = {}, primed = {}, queued = {}, encoded = {},
                       held = {}}, Audit)
end

---@param into table
---@param from table
---@param translate table?
local function copyInto(into, from, translate)
  for index = #into, #from + 1, -1 do
    into[index] = nil
  end
  for index, value in ipairs(from) do
    into[index] = translate and translate[value] or value
  end
end

---What a plan claims as the ranking would hold it once routed, priced for the row that rises before its match, with the
---plan left as it was: the audit runs before the routing, and a plan it priced would reach the ranking priced already.
---@param answer SbMoveSequence
---@param board SbBoard
---@param inputs string[]
---@param pressedAt integer[]?
---@param stack table the engine's stack the route starts from
---@return SbWorth
local function getClaimedWithTheRise(answer, board, inputs, pressedAt, stack)
  local risenPrice, worth = answer.risenPrice, answer.worth
  local kept = worth and {combo = worth.combo, chain = worth.chain, garbageCombo = worth.garbageCombo}
  local rises, countsFrom = Rise.risesOn(stack, consts.SPEED_TO_RISE_TIME[stack.speed])
  Rise.price(answer, board, inputs, pressedAt, rises, countsFrom)
  local claimed = {}
  for key, value in pairs(Priority.pressedWorthOf(answer)) do
    claimed[key] = value
  end
  answer.risenPrice = risenPrice
  if kept then
    worth.combo, worth.chain, worth.garbageCombo = kept.combo, kept.chain, kept.garbageCombo
  end

  return claimed
end

---A plan's swaps written out for the report.
---@param answer SbMoveSequence
---@return string
local function describeMoves(answer)
  local moves = {}
  for _, move in ipairs(answer.moves) do
    moves[#moves + 1] = string.format("(r%d c%d->%d)", move.row, move.fromCol, move.toCol)
  end

  return table.concat(moves)
end

---Where the engine stands when a plan made on the board the queue leads to is first pressed, as play presses it: only
---where the live board holds what it relies on at the commit, and then once the queue has run out and the board holds
---those cells standing where they stay, the wait the head of the queue makes before letting the queue go.
---@param cpu StateBasedCpu
---@param board SbBoard the projected board the plan was made on
---@param answer SbMoveSequence
---@param primed table the board the queue leads to, on the audit's shadow
---@param at integer the frame that copy stands on
---@return table from the copy the plan is pressed on
---@return integer? pressedOn the frame it is pressed on, nil where play holds it and never presses it
---@return boolean? quiet whether the board is standing still then
function Audit:holdUntilPressed(cpu, board, answer, primed, at)
  local relied = Board.reliedOn(board, answer.moves, answer.name ~= Chains.NAME and answer.board or nil)
  if not cpu:liveBoardHolds(relied) then
    return primed, nil, nil
  end
  local pressedOn, quiet = Shadow.holdUntil(self.shadow, primed, at, self.held, PROJECTION_FRAMES, function(stack)
    local engine = Board.fromStack(stack)
    local holds = Board.holdsAtThePress(stack, engine, relied)
    Board.release(engine)
    return holds
  end, function()
    return true
  end)

  return self.held, pressedOn, quiet
end

---The engine's chain counter peak with nothing pressed from a copy, which is what a running chain reaches alone.
---@param from table the copy
---@param at integer the frame it stands on
---@param tick fun(): boolean
---@param hidden table<integer, boolean>
---@return integer?
function Audit:measurePeakAlone(from, at, tick, hidden)
  local worth = Shadow.replayWorth(self.shadow, from, at, NO_PRESSES, 0, tick, hidden)

  return worth and worth.peak
end

---Writes out a plan pressed into a running chain whose claim the engine did not hold.
---@param answer SbMoveSequence
---@param claimed SbWorth
---@param actual SbWorth
---@param alone integer
---@param rank integer where the plan stood in the ranking
---@param at integer the frame it was pressed on
function Audit:keepRunningMiss(answer, claimed, actual, alone, rank, at)
  local examples = self.examples
  if #examples >= RUNNING_EXAMPLES or ClaimAudit.getExpectedRunningChain(answer, claimed, alone) == actual.peak then
    return
  end
  examples[#examples + 1] = string.format("frame %d %s ranked %d %s claimed x%d, alone x%d, the engine x%d%s%s%s%s", at,
                                          answer.name or "?", rank, describeMoves(answer), claimed.chain, alone, actual.peak,
                                          answer.cut and " cut" or "", answer.queuedChain and (" queued x" .. answer.queuedChain) or "",
                                          answer.tail and " tail" or "", answer.chainsFrom and (" from x" .. answer.chainsFrom) or "")
end

---Counts, and writes out, a plan the engine shows beating the one ranked above it.
---@param answer SbMoveSequence
---@param actual SbWorth what the engine made of it
---@param firstAnswer SbMoveSequence the highest ranked plan the engine played
---@param first SbWorth what the engine made of that one
---@param rank integer where the plan stood in the ranking
---@param at integer the frame both were pressed on
function Audit:keepOutranked(answer, actual, firstAnswer, first, rank, at)
  self.outranked = self.outranked + 1
  local examples = self.examples
  if #examples >= 2 * RUNNING_EXAMPLES then
    return
  end
  examples[#examples + 1] = string.format("frame %d %s ranked %d %s for %d swaps: the engine x%d garbage %d, over %s %s"
                                          .. " for %d: x%d garbage %d", at, answer.name or "?", rank, describeMoves(answer),
                                          answer.swaps, actual.peak, actual.garbage, firstAnswer.name or "?",
                                          describeMoves(firstAnswer), firstAnswer.swaps, first.peak, first.garbage)
end

---Plays one plan from where play would press it and counts its claims.
---@param cpu StateBasedCpu
---@param decision SbDecision
---@param answer SbMoveSequence
---@param index integer where it stood in the ranking
---@param from table the copy it is pressed from
---@param at integer the frame that copy stands on
---@param quiet boolean? whether the board is standing still then
---@param hidden table<integer, boolean> the colours not shown
---@param cursorAgrees boolean whether the routes are aimed from where the engine leaves the cursor
---@return SbWorth? actual what the engine made of it, where it was played from a standing board
---@return integer? pressedOn the frame it was pressed on
function Audit:playOne(cpu, decision, answer, index, from, at, quiet, hidden, cursorAgrees)
  local reading = decision.reading
  local route = decision.route
  ---@cast route -nil
  -- Standing still is audited too, with no presses at all: what the board does when left alone is a claim like the rest.
  ---@type string[]?, integer[]?
  local inputs, pressedAt = NO_PRESSES, nil
  if #answer.moves > 0 then
    local routed, _, routedAt = route(answer, true)
    inputs, pressedAt = routed, routedAt
  end
  -- And only plans this version would actually press: one whose swaps land after the fall they were timed against is one
  -- the ranking refuses on its own.
  if inputs and pressedAt and not Priority.pressedBeforeFall(answer, pressedAt, reading.elapsed()) then
    inputs = nil
  end
  local pressedOn, pressedQuiet = at, quiet
  if inputs and not reading.live then
    from, pressedOn, pressedQuiet = self:holdUntilPressed(cpu, reading.board, answer, from, at)
    if not pressedOn then
      local tally = ClaimAudit.ensureTally(self.tallies, answer.name)
      tally.held = tally.held + 1
      inputs = nil
    end
  end
  if not inputs then
    return nil
  end
  ---@cast pressedOn -nil
  copyInto(self.encoded, inputs, ENCODED)
  local unbounded = function()
    return true
  end
  local actual = Shadow.replayWorth(self.shadow, from, pressedOn, self.encoded, answer.swaps, unbounded, hidden)
  if not actual then
    return nil
  end
  local claimed = getClaimedWithTheRise(answer, reading.board, inputs, pressedAt, cpu.stack)
  local tally = ClaimAudit.ensureTally(self.tallies, answer.name)
  if cursorAgrees then
    tally.cursorRight = tally.cursorRight + 1
  else
    tally.cursorWrong = tally.cursorWrong + 1
  end
  local alone = not pressedQuiet and self:measurePeakAlone(from, pressedOn, unbounded, hidden)
  ClaimAudit.count(tally, answer, claimed, actual, pressedQuiet == true, reading.live, alone or nil)
  if alone then
    self:keepRunningMiss(answer, claimed, actual, alone, index, pressedOn)
    return nil
  end

  if pressedQuiet and not actual.ended then
    return actual, pressedOn
  end

  return nil
end

---The plans of a ranking, played on the engine from the board they were made on. Plans play lets go of unpressed are not
---held to anything. Everything spent is put back: the seed spaces the player's presses and routing draws from it, and the
---passes decide which frame a decision hands back on.
---@param cpu StateBasedCpu
---@param decision SbDecision
function Audit:onRanked(cpu, decision)
  local reading = decision.reading
  if cpu:outrunSinceTheRead(reading) or not Shadow.available(cpu.match) then
    return
  end
  self.shadow = self.shadow or Shadow.build(cpu.match, cpu.stack)
  local seed, passes = cpu.pacing.seed, Board.passes
  Shadow.save(cpu.match, cpu.stack, self.copy)
  -- A block's revealed panels are colourless to every plan made here until shown, so none of them is counted standing:
  -- those not shown when the board was read, frames before this copy, and those of a block that came down since.
  local hidden = {}
  Claims.collectHiddenColors(cpu.stack, hidden)
  for id in pairs(self.watch:getReadingFacts(cpu, reading).hidden) do
    hidden[id] = true
  end
  -- A live plan is made with the cursor where it stands, and is audited from there: while the head of the queue is held
  -- its presses are not going out, and replayed first they put the plan a queue's length late and the cursor elsewhere.
  copyInto(self.queued, reading.live and NO_PRESSES or cpu.plannedInputs)
  local at, quiet = Shadow.prime(self.shadow, self.copy, cpu.stack.clock, self.queued, self.primed, function()
    return true
  end)
  if at then
    -- Routes aimed from a cursor other than the one the engine leaves would have every swap aimed a cell out.
    local cursorAgrees = self.shadow.stack.cur_row == reading.cursor.row and self.shadow.stack.cur_col == reading.cursor.col
    local first, firstAnswer
    for index, answer in ipairs(decision.ranked) do
      if index > AUDIT_WIDTH then
        break
      end
      -- A moves puzzle ends the moment its swaps are spent, so a plan that costs more than are left is not played.
      if not reading.affordableSwaps or answer.swaps <= reading.affordableSwaps then
        local actual, pressedOn = self:playOne(cpu, decision, answer, index, self.primed, at, quiet, hidden, cursorAgrees)
        if actual and not first then
          first, firstAnswer = actual, answer
        elseif actual and ClaimAudit.doesOutrank(actual, answer.swaps, first, firstAnswer.swaps) then
          self:keepOutranked(answer, actual, firstAnswer, first, index, pressedOn)
        end
      end
    end
  end
  cpu.pacing.seed, Board.passes = seed, passes
end

return Audit
