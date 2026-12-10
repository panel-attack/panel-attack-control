-- What each finder claimed a plan would do, counted against what the engine did when the plan was
-- played on it, for StateBasedCPUAudit. Pure tallying, so it can be held to fixtures without a game.
local ClaimAudit = {}

-- Where this version stops counting a chain, which is where the audit has to stop expecting one.
local CHAIN_CAP = 4

---The tally a finder's claims are counted into, made on first use.
---@param audit table<string, table>
---@param name string
---@return table
function ClaimAudit.ensureTally(audit, name)
  if not audit[name] then
    audit[name] = {checked = 0, ended = 0, held = 0, refused = 0, noMatch = 0, midCascade = 0,
                   cursorRight = 0, cursorWrong = 0, refusedLive = 0, refusedProjected = 0,
                   comboRight = 0, comboOver = 0, comboUnder = 0,
                   chainRight = 0, chainOver = 0, chainUnder = 0,
                   runningRight = 0, runningOver = 0, runningUnder = 0,
                   garbageRight = 0, garbageOver = 0, garbageUnder = 0,
                   standingRight = 0, standingOff = 0}
  end

  return audit[name]
end

---Counts one claim against what the engine did with it.
---
---Two of the five need translating before they can be compared at all, and getting either wrong
---would make the audit lie in the version's favour or against it.
---
---The chain: this version counts a plan's own match and every clear after it, while the engine's
---chain counter reads zero for a match that starts no chain and the clears of the chain once one is
---running. So the counter's peak is compared, read as one where nothing chained, and only for a plan
---pressed into a standing board, since a clear already running is counted in both numbers.
---
---The combo: with a clear already running the first match the engine makes is that clear finishing,
---not the plan's, and nothing in the replay says which later match was the plan's own. So the
---comparison is only made from a standing board, and the rest are counted apart rather than guessed.
---@param tally table
---@param answer SbMoveSequence
---@param claimed SbWorth
---@param actual SbWorth
---@param quiet boolean whether the board the plan was pressed into was standing still
---@param live boolean whether the plan was made on the engine's own board rather than a projected one
---@param alone integer? pressed into a running chain, the engine's chain counter peak with nothing pressed
function ClaimAudit.count(tally, answer, claimed, actual, quiet, live, alone)
  tally.checked = tally.checked + 1
  -- A puzzle ends on its own terms - the last move spent, the board cleared - and the engine stops
  -- there. What the plan would have gone on to do is not knowable from that, so it is set aside
  -- rather than counted as a plan that did nothing.
  if actual.ended then
    tally.ended = tally.ended + 1

    return
  end
  if (actual.denied or 0) > 0 then
    tally.refused = tally.refused + 1
    -- Which board the refused plan was made on. A plan made on the live board that the engine then
    -- refuses is the model disagreeing with the game about what can be swapped; one made on the
    -- board the queue leads to may only be the projection of that queue being wrong, which is a
    -- different fault with a different fix.
    if live then
      tally.refusedLive = tally.refusedLive + 1
    else
      tally.refusedProjected = tally.refusedProjected + 1
    end
  end
  -- Both sides are counted in clears rather than in links. This version's number counts the match
  -- itself and every clear after it, capped at four; the engine's chain counter is zero for a match
  -- that starts no chain and the number of clears once one is running, so its peak, read as one
  -- where something matched and no chain ran, is the like for like figure. Not the count of matches:
  -- two plain matches made on different frames are two matches and no chain. Only from a standing
  -- board: pressed into a clear already running, the chain counted is that clear's rather than this
  -- plan's, and the number the plan claimed carries the running chain in it too.
  if not quiet then
    tally.midCascade = tally.midCascade + 1
    ClaimAudit.countRunning(tally, answer, claimed, actual, alone)

    return
  end

  -- A level, a refill or a wait claims no match, and the engine making none is that claim held. Only
  -- a claimed clear that never came is the finder's miss.
  local matches = actual.matches or 0
  if matches == 0 and (claimed.chain >= 1 or claimed.combo > 0) then
    tally.noMatch = tally.noMatch + 1

    return
  end

  local clears = 0
  if matches > 0 then
    clears = math.min(math.max(actual.peak or 0, 1), CHAIN_CAP)
  end
  tally.chainRight = tally.chainRight + (clears == claimed.chain and 1 or 0)
  tally.chainOver = tally.chainOver + (claimed.chain > clears and 1 or 0)
  tally.chainUnder = tally.chainUnder + (claimed.chain < clears and 1 or 0)

  local combo = actual.firstCombo or 0
  tally.comboRight = tally.comboRight + (combo == claimed.combo and 1 or 0)
  tally.comboOver = tally.comboOver + (claimed.combo > combo and 1 or 0)
  tally.comboUnder = tally.comboUnder + (claimed.combo < combo and 1 or 0)

  -- The two garbage numbers are not the same quantity - the model counts the cells a match touches
  -- and the engine counts the panels the block loses - so only whether a block breaks at all is a
  -- like for like question, and it is the one the ranking's first criterion turns on.
  local broke, claimedBroke = actual.garbage > 0, claimed.garbage > 0
  tally.garbageRight = tally.garbageRight + (broke == claimedBroke and 1 or 0)
  tally.garbageOver = tally.garbageOver + (claimedBroke and not broke and 1 or 0)
  tally.garbageUnder = tally.garbageUnder + (broke and not claimedBroke and 1 or 0)

  tally.standingRight = tally.standingRight + (claimed.leftStanding == actual.leftStanding and 1 or 0)
  tally.standingOff = tally.standingOff + math.abs(claimed.leftStanding - actual.leftStanding)
end

---The chain a plan pressed into a running chain says the engine reaches, which is the one it reaches with nothing
---pressed unless the plan claims a higher one: a plan that joins the chain is priced at the counter it takes it to, and
---one that does not claims to leave it alone. Only what its presses make is held to: a setup's chain is the counter its
---queue reaches, and a link cut short stands at its own match until the rest of it is pressed.
---@param answer SbMoveSequence
---@param claimed SbWorth
---@param alone integer the engine's counter peak with nothing pressed
---@return integer
function ClaimAudit.getExpectedRunningChain(answer, claimed, alone)
  local chain = answer.queuedChain or (answer.cut and answer.chainsFrom) or claimed.chain

  return math.max(alone, chain >= 2 and chain or 0)
end

---Counts a plan pressed into a running chain against the chain the engine reached: one that cuts it short or runs it on
---past its claim is a claim missed.
---@param tally table
---@param answer SbMoveSequence
---@param claimed SbWorth
---@param actual SbWorth
---@param alone integer? the engine's counter peak with nothing pressed, nil where it was not asked
function ClaimAudit.countRunning(tally, answer, claimed, actual, alone)
  if not alone or not actual.peak then
    return
  end
  local expected = ClaimAudit.getExpectedRunningChain(answer, claimed, alone)
  tally.runningRight = tally.runningRight + (actual.peak == expected and 1 or 0)
  tally.runningOver = tally.runningOver + (expected > actual.peak and 1 or 0)
  tally.runningUnder = tally.runningUnder + (expected < actual.peak and 1 or 0)
end

---Whether a plan the engine played to a longer chain or a bigger break than the first ranked, for no more swaps, beats
---it outright: the first does no better on either.
---@param actual SbWorth what the engine made of the plan
---@param swaps integer what the plan costs
---@param first SbWorth what the engine made of the first ranked
---@param firstSwaps integer what the first costs
---@return boolean
function ClaimAudit.doesOutrank(actual, swaps, first, firstSwaps)
  if swaps > firstSwaps or first.peak > actual.peak or first.garbage > actual.garbage then
    return false
  end

  return actual.peak > first.peak or actual.garbage > first.garbage
end

return ClaimAudit
