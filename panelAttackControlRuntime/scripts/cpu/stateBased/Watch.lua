-- Watches the state-based CPU decide, through the one observer it takes (StateBasedCpu:setObserver), for the harness: what
-- it decided and why, written out as a trace prints it; what each finder offered; how long its plans took to start; and,
-- where asked for, its claims held to the game (Claims) and its finders to the engine (Audit). Nothing here runs in a game
-- nobody watches.
local class = require("common.lib.class")
local CPU_MODULES = "common.engine.computerPlayers.StateBasedCPU."
local Priority = require(CPU_MODULES .. "Priority")
local Health = require(CPU_MODULES .. "Health")
local Shadow = require(CPU_MODULES .. "Shadow")
local Survival = require(CPU_MODULES .. "Survival")
local Claims = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.Claims")
local Audit = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.Audit")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

-- How long what was read off the stack each frame is kept: longer than any decision takes.
local KEPT_FRAMES = 600

---What a board read off the stack on a frame knew: the colors a block had not shown, the blocks on the stack or on their
---way to it, and the rows the stack had risen.
---@class SbReadFacts
---@field hidden table<integer, boolean> the engine ids of the block panels whose colors were not shown
---@field blocks integer the id of the last block on the stack or on its way to it (Shadow.sent)
---@field sent SbSentBlock[] the blocks on their way to the stack (Shadow.sent)
---@field rows integer the rows the stack had risen since the watch began

---@class StateBasedCPUWatchOptions
---@field claims boolean? hold every plan to the board and the chain it claims, and every swap to its route
---@field strict boolean? with claims, raise a refused swap as an error rather than keep it
---@field audit boolean? play every plan ranked on the engine; the harness has to lift the thinking limit
---@field tracing boolean? write every decision out as lastDecision

---@class StateBasedCPUWatch : SbObserver
---@field cpu StateBasedCpu
---@field claims StateBasedCPUClaims?
---@field audit StateBasedCPUAudit?
---@field tracing boolean whether every decision is written out
---@field lastDecision string? the last decision, as a trace prints it
---@field lastSwapPlan string? the description of the plan the last swap went out for
---@field decisions integer decisions that ended, nothing found among them
---@field rankings integer decisions that ranked plans
---@field commits integer plans put on the queue
---@field raises integer raises put on the queue
---@field nothingFound integer decisions that ended with nothing on offer
---@field found table<string, integer> plans offered, by where they came from
---@field inputLatency {started: integer, totalFrames: integer, worstFrames: integer, fewestFrames: integer?} the frames from a
---plan's board being read to its first press
---@field asks {skipped: integer, repeated: integer} frames the arena did not ask on, and frames it asked on twice
---@field refusals integer swaps the engine refused
---@field rowsRaised integer rows the stack has risen since the watch began, off the engine's own signal
---@field facts table<integer, SbReadFacts> by frame, what the stack showed
---@field planned SbReadFacts? what the board the queue leads to knew
---@field askedAt integer? the frame the arena last asked on
---@field started table<table, boolean> the queued plans that have pressed; weak
---@overload fun(cpu: StateBasedCpu, options: StateBasedCPUWatchOptions?): StateBasedCPUWatch
local Watch = class(
  ---Watches a player, as the only thing that does.
  ---@param self StateBasedCPUWatch
  ---@param cpu StateBasedCpu
  ---@param options StateBasedCPUWatchOptions?
  function(self, cpu, options)
    options = options or {}
    self.cpu = cpu
    self.tracing = options.tracing == true
    self.decisions = 0
    self.rankings = 0
    self.commits = 0
    self.raises = 0
    self.nothingFound = 0
    self.found = setmetatable({}, {__index = function()
      return 0
    end})
    self.inputLatency = {started = 0, totalFrames = 0, worstFrames = 0}
    self.asks = {skipped = 0, repeated = 0}
    self.refusals = 0
    self.rowsRaised = 0
    self.facts = {}
    self.started = setmetatable({}, {__mode = "k"})
    if options.claims then
      self.claims = Claims(self, options.strict)
    end
    if options.audit then
      self.audit = Audit(self)
    end
    if cpu.stack.connectSignal then
      cpu.stack:connectSignal("newRow", self, function(watch)
        watch.rowsRaised = watch.rowsRaised + 1
      end)
    end
    cpu:setObserver(self)
  end
)

---What the stack shows on a frame, read now where it is this frame's and not yet read.
---@param cpu StateBasedCpu
---@param clock integer
---@return SbReadFacts
function Watch:readFactsAt(cpu, clock)
  local facts = self.facts[clock]
  if facts then
    return facts
  end
  local stack = cpu.stack
  local hidden = {}
  Claims.collectHiddenColors(stack, hidden)
  local sent = Shadow.sent(stack, cpu.match)
  facts = {hidden = hidden, blocks = stack.garbageCreatedCount + #sent, sent = sent, rows = self.rowsRaised}
  if clock == stack.clock then
    self.facts[clock] = facts
  end

  return facts
end

---What the board a decision was made on knew: the live stack as it was read, or what the board the queue leads to was
---worked out from.
---@param cpu StateBasedCpu
---@param reading SbDecisionReading
---@return SbReadFacts
function Watch:getReadingFacts(cpu, reading)
  if not reading.live and self.planned then
    return self.planned
  end

  return self:readFactsAt(cpu, cpu.readAt)
end

---Counts a plan a finder offered, by the finder.
---@param cpu StateBasedCpu
---@param source string
function Watch:offered(cpu, source)
  self.found[source] = self.found[source] + 1
end

---Counts a decision that ranked plans, and audits them where asked.
---@param cpu StateBasedCpu
---@param decision SbDecision
function Watch:ranked(cpu, decision)
  self.rankings = self.rankings + 1
  if self.audit then
    self.audit:onRanked(cpu, decision)
  end
end

---Moves written out the way a trace prints them, one entry each.
---@param into string[]
---@param moves SbMove[]
---@return string[] into
local function describeMovesInto(into, moves)
  for _, move in ipairs(moves) do
    into[#into + 1] = Audit.describeMove(move)
  end

  return into
end

---What a decision's runway read, as a trace prints it.
---@param runway SbRunway
---@return string
local function describeRunway(runway)
  return string.format("RUNWAY cover %s tier %d reserve %d wave %d rows blocks %d rows transit %d rows held %d pieces %d rows"
                         .. " %d cells metering %s", tostring(runway.cover), runway.tier, runway.reserve, runway.waveRows,
                       runway.blockRows, runway.transitRows or 0, runway.heldPieces, runway.heldRows, runway.heldCells,
                       tostring(runway.metering))
end

---The ranking a decision ended on as text.
---@param cpu StateBasedCpu
---@param decision SbDecision
---@return string
local function describeDecision(cpu, decision)
  local reading, ordered, pick, time = decision.reading, decision.ranked, decision.pick, decision.time
  ---@cast ordered -nil
  local runway = reading.runway
  local passedOver = decision.passedOver or {}
  local lines = {}
  for index = 1, math.min(#ordered, 6) do
    local answer = ordered[index]
    local moves = describeMovesInto({}, answer.moves)
    if answer.afterLanding then
      moves[#moves + 1] = "landed:"
      describeMovesInto(moves, answer.afterLanding)
    end
    local worth = answer.worth or {}
    lines[index] = string.format("  %s%s %s garbage=%s chain=%s combo=%s touching=%s", pick and pick.answer == answer and "*" or " ",
                                 tostring(answer.name), table.concat(moves, " "), tostring(worth.garbage), tostring(worth.chain),
                                 tostring(worth.combo), tostring(worth.touchingChain))
    if passedOver[answer] then
      lines[index] = lines[index] .. " passedOver=\"" .. passedOver[answer] .. "\""
    end
  end
  -- The frame the pick dies on under the walk the shortlist judged it by, its match marked, and each of its moves as
  -- pressed: the frame, the settle, the shake and the pop its swap sets off.
  local pressedAt = pick and pick.pressedAt or {}
  local dies = pick and pick.inputs and pick.pressedAt and time
               and Survival.diesAt(Priority.withItsMatch(pick.answer.moves, pressedAt, time, pick.answer), pick.inputs, pressedAt, time)
  local timings = {}
  for index, move in ipairs(pick and pick.answer.moves or {}) do
    timings[index] = string.format("%s@%s/%s/%s", tostring(pressedAt[index]), tostring(move.settle), tostring(move.shakesFor),
                                   tostring(move.popsFor))
  end
  local coming = cpu.coming

  return string.format("DECISION read %d ended %d %s order %s, %d ranked, coming %s, in hand %s, pick %s frames dies %s moves %s\n%s",
                       cpu.readAt, cpu.stack.clock, reading.live and "live" or "projected", reading.rankMode, #ordered,
                       coming and (coming.height .. " rows in " .. coming.frames) or "none",
                       tostring(time and Health.framesOf(time)), tostring(pick and pick.inputs and #pick.inputs), tostring(dies),
                       table.concat(timings, " "), describeRunway(runway) .. "\n" .. table.concat(lines, "\n"))
end

---A decision that found nothing to plan as text: a stretch of them is then read as the board offering nothing, not as a
---gap in the trace.
---@param cpu StateBasedCpu
---@param reading SbDecisionReading
---@return string
local function describeEmptyDecision(cpu, reading)
  local coming = cpu.coming

  return string.format("DECISION read %d ended %d %s order %s, 0 ranked, nothing found, coming %s\n%s", cpu.readAt, cpu.stack.clock,
                       reading.live and "live" or "projected", tostring(reading.rankMode),
                       coming and (coming.height .. " rows in " .. coming.frames) or "none",
                       reading.runway and describeRunway(reading.runway) or "RUNWAY unread")
end

---Counts a decision that ended, and writes it out where tracing.
---@param cpu StateBasedCpu
---@param decision SbDecision
function Watch:decided(cpu, decision)
  self.decisions = self.decisions + 1
  if not decision.ranked then
    self.nothingFound = self.nothingFound + 1
  end
  if not self.tracing then
    return
  end
  if not decision.ranked then
    self.lastDecision = describeEmptyDecision(cpu, decision.reading)
  elseif #decision.ranked > 0 then
    self.lastDecision = describeDecision(cpu, decision)
  end
end

---Counts a plan or a raise put on the queue, and notes what the board the queue now leads to knew.
---@param cpu StateBasedCpu
---@param commit SbCommit
function Watch:committed(cpu, commit)
  self:readFactsAt(cpu, cpu.stack.clock)
  -- The claims are held to what the board the plan was made on knew, which the board the queue now leads to replaces.
  if self.claims then
    self.claims:onCommitted(cpu, commit)
  end
  if commit.plan then
    self.commits = self.commits + 1
    local facts = self:getReadingFacts(cpu, commit.reading)
    self.planned = {hidden = facts.hidden, blocks = facts.blocks, sent = facts.sent, rows = self.rowsRaised}
  else
    self.raises = self.raises + 1
    if self.planned then
      self.planned = {hidden = self.planned.hidden, blocks = self.planned.blocks, sent = self.planned.sent,
                      rows = self.rowsRaised}
    end
  end
end

---Notes what the board the queue leads to knew, once the CPU has worked it out from a frame's stack and the rows
---risen since.
---@param cpu StateBasedCpu
---@param from integer
---@param risen integer
function Watch:projected(cpu, from, risen)
  local facts = self:readFactsAt(cpu, from)
  self.planned = {hidden = facts.hidden, blocks = facts.blocks, sent = facts.sent, rows = facts.rows + risen}
end

---Tells the claims the queue was let go of.
---@param cpu StateBasedCpu
function Watch:letGo(cpu)
  if self.claims then
    self.claims:letGo(cpu)
  end
end

---Counts a swap the engine refused, and holds it to the claims where asked.
---@param cpu StateBasedCpu
---@param refusal string
function Watch:refused(cpu, refusal)
  self.refusals = self.refusals + 1
  if self.claims then
    self.claims:onRefused(cpu, refusal)
  end
end

---Counts the cadence of the arena's asks, how long each plan took to start, and keeps what the stack shows this frame.
---@param cpu StateBasedCpu
---@param input string
---@param plan table?
function Watch:pressed(cpu, input, plan)
  local clock = cpu.stack.clock
  if self.askedAt then
    local gap = clock - self.askedAt
    if gap < 1 then
      self.asks.repeated = self.asks.repeated + 1
    else
      self.asks.skipped = self.asks.skipped + gap - 1
    end
  end
  self.askedAt = clock
  if input == KeyDataEncoding.swap then
    self.lastSwapPlan = plan and plan.description
  end
  if plan and input ~= KeyDataEncoding.idle and not self.started[plan] then
    self.started[plan] = true
    local frames = clock - (plan.readAt or plan.from)
    local latency = self.inputLatency
    latency.started = latency.started + 1
    latency.totalFrames = latency.totalFrames + frames
    latency.worstFrames = math.max(latency.worstFrames, frames)
    latency.fewestFrames = math.min(latency.fewestFrames or frames, frames)
  end
  if self.claims or self.audit then
    self:readFactsAt(cpu, clock)
    self.facts[clock - KEPT_FRAMES] = nil
  end
  if self.claims then
    self.claims:onPressed(cpu, input, plan)
  end
end

---The board claim checked against the game: see StateBasedCPUClaims.verify. Nil without claims.
---@return SbDifference[]? differences
---@return string? claimed
---@return string? actual
---@return string? plan
---@return StateBasedCPUShadowReading? shadow
---@return SbDifference[]? later
function Watch:verify()
  if not self.claims then
    return nil
  end

  return self.claims:verify(self.cpu)
end

---The chain claim checked against the game: see StateBasedCPUClaims.verifyChain. Nil without claims.
---@return integer? claimed
---@return integer? peak
---@return string? plan
---@return boolean? dropped
---@return integer? replayed
---@return boolean? unseen
function Watch:verifyChain()
  if not self.claims then
    return nil
  end

  return self.claims:verifyChain(self.cpu)
end

---What the player did over the game, in the shape ComputerPlayer:statistics hands a harness.
---@return table
function Watch:getStatistics()
  local audit = self.audit
  return {decisions = self.decisions, rankings = self.rankings, commits = self.commits, raises = self.raises, found = self.found,
          nothingFound = self.nothingFound, inputLatency = self.inputLatency, asks = self.asks, refusals = self.refusals,
          mode = self.cpu.stance and self.cpu.stance.mode, audit = audit and audit.tallies or {},
          auditExamples = audit and audit.examples or {}, auditOutranked = audit and audit.outranked or 0}
end

return Watch
