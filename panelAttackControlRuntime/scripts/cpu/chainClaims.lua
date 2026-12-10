-- What the game's answer to a chain claim says about the plan that made it

local ChainClaims = {}

---Sorts the game's answer to a chain claim: right, past the claim on colours a block had not shown yet, made by the
---claimed plan's queue pressed alone so that a later plan pressed on the same chain changed it, or short of or over the
---claim.
---@param claimed integer the engine's chain counter the queue said the game reaches
---@param peak integer the highest the game's counter read
---@param replayed integer? the engine's peak for the claimed plan's queue pressed alone
---@param unseen boolean? whether the chain went past the claim on colours a block had not shown when it was claimed
---@return "right"|"unseen"|"laterPlan"|"short"|"over"
function ChainClaims.getVerdict(claimed, peak, replayed, unseen)
  if peak == claimed then
    return "right"
  end
  if unseen and peak > claimed then
    return "unseen"
  end
  if replayed == claimed then
    return "laterPlan"
  end

  return peak < claimed and "short" or "over"
end

return ChainClaims
