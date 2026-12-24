-- The stack a match's player plays, typed as what it is. A match lists its players' stacks and the simulated ones that send
-- them garbage together, so its first stack could be either to the language server; a match these scripts start or replay
-- always has a player first.
local matchStacks = {}

-- The stack of the match's first player as the client draws it
---@param clientMatch ClientMatch
---@return PlayerStack
function matchStacks.getPlayerStack(clientMatch)
  ---@type table
  local stack = assert(clientMatch.stacks[1], "the match has no stacks, was it started?")
  return stack
end

-- The stack of the match's first player as the engine runs it
---@param match Match
---@return Stack
function matchStacks.getEngineStack(match)
  ---@type table
  local stack = assert(match.stacks[1], "the match has no stacks")
  return stack
end

return matchStacks
