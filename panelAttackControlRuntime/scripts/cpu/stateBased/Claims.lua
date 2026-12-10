-- Holds the state-based CPU to what its plans claim, for StateBasedCPUWatch: the board each plan says the game stands at
-- once its presses are out against the board the game has, the chain each queue says the engine's counter reaches
-- against the counter, and each swap against the cell its route led to. Built on SbObserver alone, so a game nobody
-- checks carries none of it.
local class = require("common.lib.class")
local CPU_MODULES = "common.engine.computerPlayers.StateBasedCPU."
local Board = require(CPU_MODULES .. "Board")
local Snapshot = require(CPU_MODULES .. "Snapshot")
local Coming = require(CPU_MODULES .. "Coming")
local Frames = require(CPU_MODULES .. "Frames")
local GarbageRevealedPanels = require(CPU_MODULES .. "GarbageRevealedPanels")
local Move = require(CPU_MODULES .. "Move")
local MoveResolver = require(CPU_MODULES .. "MoveResolver")
local Shadow = require(CPU_MODULES .. "Shadow")
local SwapCheck = require(CPU_MODULES .. "SwapCheck")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local logger = require("common.lib.logger")

---The frames past a swap's exchange before what it drops is standing: the hover, a frame a row of the fall, and the
---landing's frame. A route that ends on the swap already idles for the exchange, so that part is not counted.
---@param fallRows integer
---@return integer
local function countFramesUntilStanding(fallRows)
  return Frames.SETTLE - Frames.SWAP + fallRows
end

---Whether every revealed row of a converting block has turned into panels within these frames.
---@param revealed SbRevealed[]
---@param frames integer
---@return boolean
local function doesConvertWithin(revealed, frames)
  for _, reveal in ipairs(revealed) do
    if reveal.frames > frames then
      return false
    end
  end

  return true
end

---Of the blocks converting at the read, those a board still holds whole, as they were read: one the hand model has turned
---a row of already stands again as a block at rest, flagged or not.
---@param board SbBoard
---@param revealing table<integer, integer> the cells each had at the read, by id
---@return table<integer, boolean>
local function findBlocksStillWhole(board, revealing)
  local cells = {}
  for block in pairs(revealing) do
    cells[block] = 0
  end
  for row = 1, board.rows do
    for col = 1, board.width do
      local block = board.cells[row][col].block
      if block and cells[block] then
        cells[block] = cells[block] + 1
      end
    end
  end
  local whole = {}
  for block, count in pairs(cells) do
    whole[block] = count == revealing[block] or nil
  end

  return whole
end

---The clock replays are timed with: the game's where there is one, so that what a replay costs is measured the same way
---the arena measures thinking.
---@return number seconds
local function getSeconds()
  if love and love.timer then
    return love.timer.getTime()
  end

  return os.clock()
end

---The frame the plan's swap that makes its first match is pressed on: the stack is active from then, where a swap before
---it is active only while it swaps. The plan's presses are the last on the queue. Nil where no swap of it makes a match
---on the board it was read off, or it is pressed against a landing.
---@param cpu StateBasedCpu
---@param sequence SbMoveSequence
---@param read SbBoard the live board it was planned on
---@return integer?
local function findMatchPress(cpu, sequence, read)
  if sequence.pressAt then
    return nil
  end
  local resolved = MoveResolver.resolve(read, sequence.moves)
  local on = resolved.firstMatchOn
  Board.release(resolved)
  if not on or on == 0 then
    return nil
  end
  local matchSwaps = 0
  for index = 1, on do
    matchSwaps = matchSwaps + Move.distance(sequence.moves[index])
  end
  -- A grown link's insert is pressed behind its moves.
  local after = Move.swapsOf(sequence.moves) - matchSwaps + (sequence.insert and Move.swapsOf(sequence.insert.moves) or 0)
  for index = #cpu.plannedInputs, 1, -1 do
    if cpu.plannedInputs[index] == KeyDataEncoding.swap then
      if after == 0 then
        return cpu.stack.clock + index
      end
      after = after - 1
    end
  end

  return nil
end

---A live claim's board with the blocks that were on their way at the read down on it, those the game drops before the
---claimed board stands. The engine drops a block once nothing on the stack is moving, so none comes down while a clear
---running at the read has still to finish, nor once the plan's own match is made: blocks the telegraph shows down
---before the match are on the board it touches, and a block converting at the read holds the next until it has turned.
---A block a row tall handed over while the plan swaps comes down before its match, and one handed over from its match on
---is held. Nor does one come down while a link the running clear's fall makes is still clearing.
---@param cpu StateBasedCpu
---@param sent SbSentBlock[] the blocks on their way to the stack at the read
---@param standing SbBoard the claimed board
---@param read SbBoard the live board it was planned on
---@param sequence SbMoveSequence the plan
---@param linksFallIn integer from the read, the frame the links the clears running at the read set off are over, 0 for none
---@param takes integer the frames after the last press the claimed board takes to stand
---@return SbBoard
local function landSentBlocks(cpu, sent, standing, read, sequence, linksFallIn, takes)
  local lastPress = cpu.stack.clock + #cpu.plannedInputs
  local stands = MoveResolver.hasMatch(standing) and lastPress or lastPress + takes
  local clearsEnd = math.max(cpu.readAt + math.max(read.fallsIn or 0, linksFallIn), Board.revealsBy(read, cpu.readAt) or 0)
  if clearsEnd > stands then
    return standing
  end

  local toStopWatch = cpu.stack.stopWatch - cpu.stack.clock
  local matchPress = findMatchPress(cpu, sequence, read)
  return (Coming.landSent(standing, sent, cpu.blocksOnTheStackAtRead, toStopWatch + stands, toStopWatch + clearsEnd,
                          matchPress and toStopWatch + matchPress))
end

---A projected claim's board with the blocks on their way at the read that the board it was planned on has not got down,
---those the game drops before the claimed board stands: the board is still from when the queue before it has settled,
---until the plan's own match, and a block handed over while a plan with no match is pressed comes down under it.
---@param cpu StateBasedCpu
---@param sent SbSentBlock[] the blocks on their way to the stack at the read
---@param standing SbBoard the claimed board
---@param read SbBoard the projected board it was planned on
---@param sequence SbMoveSequence the plan
---@param takes integer the frames after the last press the claimed board takes to stand
---@return SbBoard
local function landHeldBlocks(cpu, sent, standing, read, sequence, takes)
  local lastPress = cpu.stack.clock + #cpu.plannedInputs
  local stands = MoveResolver.hasMatch(standing) and lastPress or lastPress + takes
  local toStopWatch = cpu.stack.stopWatch - cpu.stack.clock
  local matchPress = findMatchPress(cpu, sequence, read)
  return (Coming.landSent(standing, sent, cpu.sentLandedUpTo, toStopWatch + stands, cpu.plannedStillFrom,
                          matchPress and toStopWatch + matchPress))
end

---The board the plan just committed says the game stands at once its presses are out, and the frames after its last
---press that takes: the same wait the route holds a column for. Asked inside SbObserver.committed, while the queue ends
---with the plan's presses; the planner never asks it. The model lands a panel the instant a swap leaves it unsupported; the
---game hovers it and then drops it a row a frame, so a plan whose match only forms once something has fallen describes a
---board that is a hover and a fall away. A snapshot, since the board itself is pooled. Leaves Board.passes as it found it.
---@param cpu StateBasedCpu
---@param commit SbCommit
---@param sent SbSentBlock[] the blocks on their way to the stack at the read
---@return string snapshot Snapshot.of of the board
---@return integer takes
local function getClaimedBoard(cpu, commit, sent)
  local reading, sequence = commit.reading, commit.plan
  ---@cast reading -nil
  ---@cast sequence -nil
  local board, live = reading.board, reading.live
  local passes = Board.passes
  local claimed = sequence.moved or commit.leaves
  local takes = countFramesUntilStanding(claimed.fallsBefore or 0)
  -- A clear already running when the board was read that pops before the claimed board stands
  -- is gone by then, and what stood on it is down. A projected board carries no clear of the engine's.
  local standing = claimed
  if live then
    local untilStanding = cpu.stack.clock - cpu.readAt + #cpu.plannedInputs + takes
    local matchPress = findMatchPress(cpu, sequence, board)
    local linksFallIn
    standing, linksFallIn = MoveResolver.afterPopsWithin(claimed, board, untilStanding,
                                                         claimed == sequence.leaves and sequence.leavesPastTheFall,
                                                         matchPress and matchPress - cpu.readAt + Frames.SWAP + 1)
    -- So is a block converting at the read whose row turns by then: the row is down as panels
    -- and the rest of the block stands on it, garbage again.
    if board.revealed and doesConvertWithin(board.revealed, untilStanding) then
      standing = GarbageRevealedPanels.landedBoard(standing, board.revealed)
    end
    standing = landSentBlocks(cpu, sent, standing, board, sequence, linksFallIn, takes)
  elseif cpu.boardRevealsBy and cpu.stack.clock + #cpu.plannedInputs + takes >= cpu.boardRevealsBy
    and Board.hasClearingGarbage(standing) then
    -- A projected board keeps the blocks flashing on the board it came from, and those that have turned by the time the
    -- claimed board stands are panels on it. A block the hand model has turned a row of already is not turned again.
    standing = MoveResolver.afterReveal(standing, findBlocksStillWhole(standing, cpu.boardRevealing))
  end
  if not live and cpu.plannedStillFrom then
    standing = landHeldBlocks(cpu, sent, standing, board, sequence, takes)
  end
  Board.passes = passes

  return Snapshot.of(standing), takes
end

---What the engine made of the plan a claim came from, replayed on a stack of its own.
---@class StateBasedCPUShadowReading
---@field differences SbDifference[]? how the engine's board differs from the game's, nil where the replay could not reach the frame
---@field reached boolean whether the replay got to the frame the game was read on
---@field offered integer candidates the ranking had in front of it, which is what scoring them all would cost
---@field frames integer engine frames the replay stepped
---@field millis number what it took

---@class SbBoardClaim
---@field snapshot string the board claimed, as Snapshot.of writes it
---@field takes integer the frames after the last press the board takes to stand
---@field plan string the plan the claim came from
---@field facts SbReadFacts what was known of the board the plan was made on
---@field unshownClears table<integer, table<integer, boolean>> the cells the game has cleared in the claim's window in a
---match made with one of facts.hidden, by row less the rows risen and column
---@field copy table a rollback copy of the board as it stood at the commit
---@field at integer the frame that copy was taken on
---@field offered integer how many candidates the ranking had when the claim was committed
---@field dueAt integer? the frame the claim is first held to the game, from when its presses are out
---@field closest SbDifference[]? the fewest differences the claim has been read against the game for, over its window
---@field closestActual string? the snapshot the game had on that frame
---@field closestAt integer? that frame
---@field closestLater SbDifference[]? the cells left out of that reading for a block that came after the claim's board
---@field closestRead string? the claim as it was read on that frame, raised by the rows risen by then

---@class StateBasedCPUChainClaim
---@field claimed integer the engine's chain counter the queue says the game reaches: 0 through plain clears, 2 from x2 on
---@field peak integer the highest the counter has read since the claim was made
---@field counter integer the counter as last read: a link is made on the frame it goes up, which a peak carried from a
---claim before need not show
---@field dueAt integer the frame the queue's last press goes out on
---@field plan string the plan the claim came from, the one that claimed the most where the queue has several
---@field dropped boolean? whether the queue was let go of before its presses were out
---@field hidden table<integer, boolean> the engine ids of the block panels whose colors were not shown when it was claimed
---@field unseen boolean? whether a link of the chain was made with one of them
---@field at integer the frame the plan named was committed on
---@field copy table a rollback copy of the board it was committed against
---@field inputs string[] the queue it committed, in the engine's encoding

---@class SbRoutedSwaps
---@field cells {row: integer, col: integer}[] the cell each swap of a queued plan is routed for, in order
---@field rows integer the rows risen on the board it was routed on, counted as StateBasedCPUWatch counts them
---@field hidden table<integer, boolean> the block panels whose colors were not shown on that board

---@class StateBasedCPUClaims
---@field watch StateBasedCPUWatch
---@field strict boolean whether a refused swap is raised as an error rather than kept
---@field claim SbBoardClaim?
---@field chainClaim StateBasedCPUChainClaim?
---@field routed table<table, SbRoutedSwaps> by queued plan, its swaps; weak
---@field firing table<string, SbRoutedSwaps> by plan description, the swap a held plan presses once the block is down
---@field lastSwapHidden table<integer, boolean>? the colors not shown on the board that plan was made on
---@field refusals string[] every swap the engine refused, with the board, the cursor and the plan
---@field misplaced string[] every swap pressed from a cursor its route did not lead to
---@field verificationShadow SbShadow?
---@field claimInputs string[]
---@overload fun(watch: StateBasedCPUWatch, strict: boolean?): StateBasedCPUClaims
local Claims = class(
  ---@param self StateBasedCPUClaims
  ---@param watch StateBasedCPUWatch
  ---@param strict boolean?
  function(self, watch, strict)
    self.watch = watch
    self.strict = strict == true
    self.routed = setmetatable({}, {__mode = "k"})
    self.firing = {}
    self.refusals = {}
    self.misplaced = {}
    self.claimInputs = {}
  end
)

---The tick of an engine replay the harness runs to its end: checking is not the CPU playing, so no thinking limit
---abandons it.
---@return boolean
function Claims.shouldContinueReplay()
  return true
end

---The engine's panel states drawn as the board is, top row first, one letter a cell: the first
---letter of the state, a dot for normal, a space for an empty cell.
---@param stack table
---@return string
local function drawPanelStates(stack)
  local rows = {}
  for row = stack.height, 1, -1 do
    local cells = {}
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color == 0 then
        cells[col] = " "
      elseif panel.state == "normal" then
        cells[col] = "."
      else
        cells[col] = string.sub(panel.state, 1, 1)
      end
    end
    rows[#rows + 1] = table.concat(cells)
  end

  return table.concat(rows, "\n")
end

---Notes the engine ids of the block panels on the stack whose colors the player cannot see yet.
---@param stack table
---@param hidden table<integer, boolean>
function Claims.collectHiddenColors(stack, hidden)
  for row = 1, stack.height do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage and panel.id and not Board.garbageColorVisible(stack, panel, row) then
        hidden[panel.id] = true
      end
    end
  end
end

---Whether a panel matching on the stack is one of these.
---@param stack table
---@param hidden table<integer, boolean>
---@return boolean
local function isMatchingHidden(stack, hidden)
  for row = 1, stack.height do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.state == "matched" and not panel.isGarbage and panel.id and hidden[panel.id] then
        return true
      end
    end
  end

  return false
end

---The differences that are not at any of these cells.
---@param differences SbDifference[]
---@param cells SbDifference[]
---@return SbDifference[]
local function excludeCells(differences, cells)
  local at = {}
  for _, cell in ipairs(cells) do
    at[cell.row] = at[cell.row] or {}
    at[cell.row][cell.col] = true
  end
  local kept = {}
  for _, difference in ipairs(differences) do
    if not (at[difference.row] and at[difference.row][difference.col]) then
      kept[#kept + 1] = difference
    end
  end

  return kept
end

---A plan was committed: the board it claims replaces the last claim, the queue's chain claim takes it in, and its swaps
---are noted with the cells their route leads to. A raise claims no board: the claim before it would be held to a board
---the rows have moved.
---@param cpu StateBasedCpu
---@param commit SbCommit
function Claims:onCommitted(cpu, commit)
  local sequence = commit.plan
  if not sequence then
    self.claim = nil
    return
  end
  local passes = Board.passes
  local facts = self.watch:getReadingFacts(cpu, commit.reading)
  self:claimChain(cpu, sequence, commit.description)
  local snapshot, takes = getClaimedBoard(cpu, commit, self.watch:readFactsAt(cpu, cpu.readAt).sent)
  local copy = {}
  Shadow.save(cpu.match, cpu.stack, copy)
  self.claim = {snapshot = snapshot, takes = takes, plan = commit.description, facts = facts, unshownClears = {}, copy = copy,
                at = cpu.stack.clock, offered = commit.offered or 0}
  local queued = cpu.queuedPlans[#cpu.queuedPlans]
  if queued and queued.description == commit.description then
    local moves = sequence.insert and Move.joined(sequence.moves, sequence.insert.moves) or sequence.moves
    self.routed[queued] = {cells = SwapCheck.cellsOf(moves), rows = facts.rows, hidden = facts.hidden}
  end
  if sequence.waits and sequence.firing then
    self.firing[commit.description] = {cells = SwapCheck.cellsOf({sequence.firing}), rows = facts.rows, hidden = facts.hidden}
  end
  Board.passes = passes
end

---Whether presses of the plan the chain claim names are still on the queue. A plan queued behind it is not the claim's:
---the chain a plan pressed out is still the game's to answer when the plans after it are let go of.
---@param cpu StateBasedCpu
---@return boolean
function Claims:isClaimedPlanQueued(cpu)
  for _, queued in ipairs(cpu.queuedPlans) do
    if queued.description == self.chainClaim.plan then
      return true
    end
  end

  return false
end

---The queue is let go of: a plan abandoned is not one the game can be held to.
---@param cpu StateBasedCpu
function Claims:letGo(cpu)
  if self.chainClaim and self:isClaimedPlanQueued(cpu) then
    self.chainClaim.dropped = true
  end
  self.claim = nil
end

---A swap went out: noted with the plan it came from, and held to the cell its route led to. The engine moves the cursor up
---with every row the stack rises, so that cell is raised by the rows risen since the board it was routed on.
---@param cpu StateBasedCpu
---@param input string
---@param plan table? the queued plan it was pressed for
function Claims:onPressed(cpu, input, plan)
  if input ~= KeyDataEncoding.swap then
    return
  end
  local routed = plan and (self.routed[plan] or (not plan.routed and self.firing[plan.description]))
  self.lastSwapHidden = routed and routed.hidden or nil
  local cell = routed and routed.cells[plan.swapsPressed]
  if not cell then
    return
  end
  local stack = cpu.stack
  local misplaced = SwapCheck.misplaced(cell, self.watch.rowsRaised - routed.rows, stack.cur_row, stack.cur_col, stack.clock)
  if misplaced then
    misplaced = string.format("%s; from the %s", misplaced, tostring(self.watch.lastSwapPlan))
    self.misplaced[#self.misplaced + 1] = misplaced
    logger.warn("StateBasedCPU " .. misplaced)
  end
end

---Whether a panel the engine refused the last swap on is matched with a panel whose color a block had not shown when the
---swap's plan read its board, which is named apart from a refusal the plan could have seen coming.
---@param stack table
---@param panel table? the engine's panel
---@return boolean
function Claims:wasRefusedOnUnshownColor(stack, panel)
  return panel ~= nil and self.lastSwapHidden ~= nil and Snapshot.matchMadeWith(stack, panel.row, panel.column, self.lastSwapHidden)
end

---A swap the engine refused, kept with the board as the engine has it, the cursor where the swap was pressed and each
---panel's state beside its color: what the planner pictured is in the plan, and the difference is the bug. Strict, it is
---raised.
---@param cpu StateBasedCpu
---@param refusal string
function Claims:onRefused(cpu, refusal)
  local stack = cpu.stack
  local row, col = stack.cur_row, stack.cur_col
  local swapped = stack.panels[row]
  if swapped and (self:wasRefusedOnUnshownColor(stack, swapped[col]) or self:wasRefusedOnUnshownColor(stack, swapped[col + 1])) then
    refusal = refusal .. ", on a match made with a color a block had not shown when its plan read the board"
  end
  local board = Board.fromStack(stack)
  local report = string.format("%s\ncursor row %d col %d\n%s\n%s\nfrom the %s", refusal, row, col, board:draw(), drawPanelStates(stack),
                               tostring(self.watch.lastSwapPlan))
  Board.release(board)
  self.refusals[#self.refusals + 1] = report
  if self.strict then
    error(report, 0)
  end
end

---Holds the queue to the chain the plan just committed says it makes. The engine's counter reads 0 through a plain clear
---and 2 from the first link on, while a plan counts its clears, so a plan of one clear claims 0. A claim the game has
---not answered yet is carried into this one: the counter the game reaches is the queue's, not one plan's. The tail the
---ranking priced the plan with, and the rest of a link cut short, are for a later decision to press, so they are no part
---of it.
---@param cpu StateBasedCpu
---@param sequence SbMoveSequence
---@param plan string
function Claims:claimChain(cpu, sequence, plan)
  local stack = cpu.stack
  local links = sequence.timedLinks
  if not links then
    local settled
    links, settled = MoveResolver.chainOf(sequence.board, MoveResolver.answerMakesMatch(sequence))
    if settled ~= sequence.board then
      Board.release(settled)
    end
  end
  -- A link cut short presses only its first moves, and the link's own clear waits on the rest. A setup's queue holds the
  -- setup alone.
  local clears = sequence.queuedChain or sequence.timedChain or sequence.cut and sequence.chainsFrom
    or (sequence.chainsFrom or 0) + links
  local claimed = clears >= 2 and clears or 0
  local counter = stack.chain_counter or 0
  local earlier = self.chainClaim
  if not earlier and claimed == 0 and counter > 0 then
    -- A plain clear beside a chain already running says nothing the counter can show.
    return
  end
  local peak = math.max(counter, earlier and earlier.peak or 0)
  local dueAt = stack.clock + #cpu.plannedInputs
  -- What a block reveals is chosen when it is matched and shown after its flash; a link made of it was not the plan's.
  local hidden = earlier and earlier.hidden or {}
  Claims.collectHiddenColors(stack, hidden)
  -- The plan named is the one whose claim is being held to.
  if earlier and earlier.claimed >= claimed then
    earlier.peak, earlier.dueAt = peak, dueAt
    return
  end
  local claim = {claimed = claimed, peak = peak, counter = counter, dueAt = dueAt, plan = plan, dropped = earlier and earlier.dropped,
                 hidden = hidden, unseen = earlier and earlier.unseen, at = stack.clock, copy = earlier and earlier.copy or {},
                 inputs = {}}
  Shadow.save(cpu.match, stack, claim.copy)
  for index, input in ipairs(cpu.plannedInputs) do
    claim.inputs[index] = input
  end
  self.chainClaim = claim
end

---The chain the engine makes of the claimed plan's queue pressed alone from the board it was committed against, which
---tells a model that is wrong from a later plan that pressed into the chain.
---@param cpu StateBasedCpu
---@param claim StateBasedCPUChainClaim
---@return integer? peak nil where the engine could not be asked or the board never settled
function Claims:measureReplayedChain(cpu, claim)
  if not Shadow.available(cpu.match) then
    return nil
  end
  self.verificationShadow = self.verificationShadow or Shadow.build(cpu.match, cpu.stack)
  local worth = Shadow.replayWorth(self.verificationShadow, claim.copy, claim.at, claim.inputs, 0, Claims.shouldContinueReplay)

  return worth and worth.peak
end

---The chain the queue claimed against the chain the game made, once its presses are out and the chain has ended. Asked
---every frame, since the counter is only read here.
---@param cpu StateBasedCpu
---@return integer? claimed the engine's counter the queue said the game reaches, nil until the game has answered
---@return integer? peak the highest it read
---@return string? plan
---@return boolean? dropped whether the queue was let go of before its presses were out
---@return integer? replayed the engine's peak for the plan's queue pressed alone, where the game disagreed
---@return boolean? unseen whether the chain went past the claim after a link made with colors a block had not shown when it
---was claimed
function Claims:verifyChain(cpu)
  local claim = self.chainClaim
  if not claim then
    return nil
  end
  local stack = cpu.stack
  local counter = stack.chain_counter or 0
  if counter > claim.counter and isMatchingHidden(stack, claim.hidden) then
    claim.unseen = true
  end
  claim.peak, claim.counter = math.max(claim.peak, counter), counter
  if stack.clock <= claim.dueAt or counter > 0 or stack:hasActivePanels() then
    return nil
  end
  self.chainClaim = nil
  local replayed = claim.peak ~= claim.claimed and not claim.dropped and self:measureReplayedChain(cpu, claim) or nil

  return claim.claimed, claim.peak, claim.plan, claim.dropped == true, replayed, claim.unseen == true and claim.peak > claim.claimed
end

---The differences a block accounts for that was not yet sent when the board the claim was planned on was read - neither on
---the stack, held by it, nor on the telegraph as Shadow.sent reads it, such as the block of a chain still growing - and
---that landed in the claim's window. Nothing the plan could have known put it there, and its cells are kept apart from the
---rest. A block that was already on its way at the read stays counted: its landing could have been modeled.
---@param stack table
---@param claim SbBoardClaim
---@param differences SbDifference[]
---@return SbDifference[] kept
---@return SbDifference[] later
local function separateLaterBlocks(stack, claim, differences)
  local kept, later = {}, {}
  for _, difference in ipairs(differences) do
    local panel = stack.panels[difference.row][difference.col]
    if difference.why == "color" and difference.mine == "0" and panel.isGarbage and panel.garbageId > claim.facts.blocks then
      later[#later + 1] = difference
    else
      kept[#kept + 1] = difference
    end
  end

  return kept, later
end

---Notes the cells clearing on the stack in a match made with a panel whose color was not shown on the claim's board. The
---claim could not know what that panel would clear, and the cells stay noted once they have popped.
---@param stack table
---@param claim SbBoardClaim
---@param rowsRaised integer
local function markClearsWithUnshownColors(stack, claim, rowsRaised)
  for row = 1, stack.height do
    for col = 1, stack.width do
      if Snapshot.matchMadeWith(stack, row, col, claim.facts.hidden) then
        local key = row - rowsRaised
        claim.unshownClears[key] = claim.unshownClears[key] or {}
        claim.unshownClears[key][col] = true
      end
    end
  end
end

---The differences away from the cells markClearsWithUnshownColors noted.
---@param claim SbBoardClaim
---@param differences SbDifference[]
---@param rowsRaised integer
---@return SbDifference[]
local function excludeUnshownClears(claim, differences, rowsRaised)
  local kept = {}
  for _, difference in ipairs(differences) do
    local noted = claim.unshownClears[difference.row - rowsRaised]
    if not (noted and noted[difference.col]) then
      kept[#kept + 1] = difference
    end
  end

  return kept
end

---Checks a claim with an independent replay of the presses the game made from the commit.
---@param cpu StateBasedCpu
---@param claim SbBoardClaim
---@param actual string the snapshot the game has
---@param at integer the frame that snapshot was taken on
---@param later SbDifference[] the cells of blocks that came after the claim's board, left out on that frame
---@return StateBasedCPUShadowReading?
function Claims:checkClaimOnShadow(cpu, claim, actual, at, later)
  if not Shadow.available(cpu.match) then
    return nil
  end
  local started = getSeconds()
  self.verificationShadow = self.verificationShadow or Shadow.build(cpu.match, cpu.stack)
  local pressed = self.claimInputs
  for index = #pressed, at - claim.at + 1, -1 do
    pressed[index] = nil
  end
  for index = 1, at - claim.at do
    pressed[index] = cpu.stack.confirmedInput[claim.at + index]
  end
  local reached = Shadow.replay(self.verificationShadow, claim.copy, claim.at, pressed, at)
  local differences = nil
  if reached then
    local replayed = Snapshot.ofStack(self.verificationShadow.stack)
    differences = excludeCells(Snapshot.differences(replayed, actual, cpu.stack.height), later)
  end

  return {differences = differences, reached = reached, offered = claim.offered, frames = at - claim.at,
          millis = (getSeconds() - started) * 1000}
end

---What the player claimed the board would be, checked against what it is.
---
---The planner reads the stack once and then reasons about boards it makes up. A plan's last press goes out just as the
---match it makes is registered, so at that moment the board the planner thought its moves would produce is the board that
---should be standing there - the same colors, and the same cells on their way out. A board is not an instant but a
---stretch of time: the one claimed starts once whatever had to fall has landed, and ends when the match it describes pops.
---So the game is asked every frame across that stretch, from the frame the presses are all out, and only if it never
---looks like the claim in the whole of it has the planner been wrong. Nil where nothing is claimed or presses are still
---queued. Asked outside the player's turn, so it is charged neither frames nor thinking time.
---@param cpu StateBasedCpu
---@return SbDifference[]? differences
---@return string? claimed the snapshot the planner expected
---@return string? actual the snapshot the game has
---@return string? plan the plan the claim came from
---@return StateBasedCPUShadowReading? shadow what the engine itself made of the same plan, where it could be asked
---@return SbDifference[]? later the cells left out for a block that came onto the stack after the claim's board
function Claims:verify(cpu)
  local claim = self.claim
  if not claim or #cpu.plannedInputs > 0 then
    return nil
  end
  local stack = cpu.stack
  local rowsRaised = self.watch.rowsRaised
  claim.dueAt = claim.dueAt or stack.clock + claim.takes + Frames.FLASH + Frames.FACE
  local actual = Snapshot.ofStack(stack)
  -- A row that rose under the plan lifted its presses and its board a row with the cursor. Raised by the whole board, none
  -- of what was claimed is on screen to be held to, so the claim is let go of.
  local raised = Snapshot.raised(claim.snapshot, actual, rowsRaised - claim.facts.rows)
  if not raised then
    self.claim = nil
    return nil
  end
  markClearsWithUnshownColors(stack, claim, rowsRaised)
  local seen = excludeUnshownClears(claim, Snapshot.withoutUnshownColors(Snapshot.differences(raised, actual, stack.height), stack,
                                                                      claim.facts.hidden), rowsRaised)
  local differences, later = separateLaterBlocks(stack, claim, seen)
  -- The frame the game came closest is the one reported: a claim about a board two links on is wrong at the due frame and
  -- right forty frames later. A tie goes to the later frame, the one nearer to the board coming to rest.
  if not claim.closest or #differences <= #claim.closest then
    claim.closest, claim.closestActual, claim.closestAt, claim.closestLater = differences, actual, stack.clock, later
    claim.closestRead = raised
  end
  -- The window stays open past the due frame for as long as the board is still moving, capped so a board that never
  -- settles still gets an answer. A block falling is moving too.
  local moving = stack:hasActivePanels() or stack:swapQueued() or stack:hasFallingGarbage()
  local cap = claim.dueAt + Shadow.SETTLE_FRAMES
  if #differences > 0 and (stack.clock < claim.dueAt or (moving and stack.clock < cap)) then
    return nil
  end
  self.claim = nil
  local shadow = self:checkClaimOnShadow(cpu, claim, claim.closestActual, claim.closestAt, claim.closestLater)

  return claim.closest, claim.closestRead, claim.closestActual, claim.plan, shadow, claim.closestLater
end

return Claims
