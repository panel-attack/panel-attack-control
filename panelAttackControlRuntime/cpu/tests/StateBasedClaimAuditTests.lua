-- The audit's tallies held to fixtures: what each finder claimed a plan would do, counted against what the engine did.
local ClaimAudit = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.ClaimAudit")

---@param condition boolean
---@param message string
local function check(condition, message)
  assert(condition, message)
end

---ClaimAudit.count with the plan, its claim and what the engine made of it written as the fields a fixture needs.
---@param tally table
---@param answer table
---@param claimed table
---@param actual table
---@param quiet boolean
---@param live boolean
---@param alone integer?
local function count(tally, answer, claimed, actual, quiet, live, alone)
  ClaimAudit.count(tally, answer, claimed, actual, quiet, live, alone)
end

---ClaimAudit.doesOutrank with what the engine made of each plan written as its peak and garbage.
---@param actual table
---@param swaps integer
---@param first table
---@param firstSwaps integer
---@return boolean
local function outranks(actual, swaps, first, firstSwaps)
  return ClaimAudit.doesOutrank(actual, swaps, first, firstSwaps)
end

-- ClaimAudit.ensureTally and ClaimAudit.count
do
  -- The advanced shoguns missions at level 10, audited: five level plans pressed into a standing board claimed no match
  -- and the engine made none. That is the claim held, yet the audit put them in its no match column, beside plans that
  -- claimed a clear and made nothing.
  local tally = ClaimAudit.ensureTally({}, "level")
  count(tally, {}, {chain = 0, combo = 0, garbage = 0, leftStanding = 0},
        {matches = 0, firstCombo = 0, garbage = 0, leftStanding = 0}, true, true)
  check(tally.noMatch == 0, "a plan that claimed no match and made none is not a no match: " .. tally.noMatch)
  check(tally.chainRight == 1, "it is a chain claim the engine agreed with: " .. tally.chainRight)
end

-- ClaimAudit.ensureTally and ClaimAudit.count
do
  -- Mission puzzle_set_name_advanced_shoguns#2 at level 10, audited: all twenty wait plans read as no match and none as
  -- mid-cascade, because no match was counted before the board was asked whether it stood still; every one of them was
  -- pressed into a clear already running. Such a plan is one the audit cannot compare, whatever it claimed and whatever
  -- the engine made of it.
  local tally = ClaimAudit.ensureTally({}, "matches")
  count(tally, {}, {chain = 1, combo = 3, garbage = 0, leftStanding = 0},
        {matches = 0, firstCombo = 0, garbage = 0, leftStanding = 0}, false, true)
  check(tally.midCascade == 1, "a plan pressed into a running clear is counted mid-cascade: " .. tally.midCascade)
  check(tally.noMatch == 0, "and not as a no match: " .. tally.noMatch)
end

-- ClaimAudit.ensureTally and ClaimAudit.count
do
  -- Training seed 20263048 at level 10, frame 432: the plain match 5.1.2 was pressed into an x2 still falling and
  -- claimed a clear of its own; its cascade's 222 took panels off the falling chain and the engine counted x3. Left
  -- alone, the board's chain ends at x2. A plan pressed into a running chain is held to the chain the engine reaches:
  -- the one it reaches alone, or the one the plan claims where that is higher.
  local tally = ClaimAudit.ensureTally({}, "matches")
  count(tally, {}, {chain = 1, combo = 3, garbage = 0, leftStanding = 0},
        {matches = 2, firstCombo = 3, garbage = 0, leftStanding = 0, peak = 3}, false, true, 2)
  check(tally.runningUnder == 1, "a plain match that ran the chain on past where it ends alone claimed too little: "
    .. tostring(tally.runningUnder))
  tally = ClaimAudit.ensureTally({}, "matches")
  count(tally, {}, {chain = 3, combo = 3, garbage = 0, leftStanding = 0},
        {matches = 2, firstCombo = 3, garbage = 0, leftStanding = 0, peak = 3}, false, true, 2)
  check(tally.runningRight == 1, "the same match priced as running it on to x3 is the claim held: "
    .. tostring(tally.runningRight))
  -- Mission intermediate_openers#2 at level 10, frame 318: the link (r3 c1->2) was cut to the one move pressable then and
  -- claimed x6 for the whole of it; its press alone takes the chain to x5, which is where it stands.
  tally = ClaimAudit.ensureTally({}, "chain")
  count(tally, {cut = true, chainsFrom = 5}, {chain = 6, combo = 3, garbage = 0, leftStanding = 0},
        {matches = 2, firstCombo = 3, garbage = 0, leftStanding = 0, peak = 5}, false, true, 5)
  check(tally.runningRight == 1, "a link cut short is held to the chain its pressed moves stand at: "
    .. tostring(tally.runningRight))
  -- Mission intermediate_horizontal_chain_from_side#1 at level 10, frame 121: a setup claiming x5 whose falls left to
  -- land take the counter to x3.
  tally = ClaimAudit.ensureTally({}, "chain")
  count(tally, {queuedChain = 3, chainsFrom = 5}, {chain = 5, combo = 3, garbage = 0, leftStanding = 0},
        {matches = 2, firstCombo = 3, garbage = 0, leftStanding = 0, peak = 3}, false, true, 3)
  check(tally.runningRight == 1, "a setup is held to the counter its queue reaches: " .. tostring(tally.runningRight))
end

-- ClaimAudit.doesOutrank
do
  -- A plan ranked below the first that the engine plays to a longer chain or a bigger break for no more swaps, and that
  -- the first beats on neither, is a ranking the engine shows wrong. One that costs a swap more is a trade, not that.
  local first = {peak = 0, garbage = 0}
  check(outranks({peak = 2, garbage = 0}, 2, first, 2), "an x2 for the first's swaps outranks a plain clear")
  check(not outranks({peak = 2, garbage = 0}, 3, first, 2), "an x2 for a swap more is a trade")
  check(not outranks({peak = 2, garbage = 0}, 2, {peak = 0, garbage = 6}, 2),
        "an x2 against a first that breaks a block is a trade")
end

-- ClaimAudit.ensureTally and ClaimAudit.count
do
  -- The no match column keeps what it is for: a plan that claimed a clear from a standing board and made none.
  local tally = ClaimAudit.ensureTally({}, "matches")
  count(tally, {}, {chain = 1, combo = 3, garbage = 0, leftStanding = 0},
        {matches = 0, firstCombo = 0, garbage = 0, leftStanding = 0}, true, true)
  check(tally.noMatch == 1, "a claimed clear the engine did not make is a no match: " .. tally.noMatch)
end
