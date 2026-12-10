-- How one stack played its shock panels, tallied frame by frame: the shock matches it made, the shock panels each
-- took and left standing, the shock rows those matches sent, and the shock panels still on the board at the end.

local SHOCK = 8

local shockTally = {}

---@return table
function shockTally.new()
  return {pops = 0, arrived = 0, matches = 0, taken = 0, strandedAtMatch = 0, rows = 0, left = 0, seen = {}, matched = {}}
end

---Adds the frame the stack has just run to its tally.
---@param tally table
---@param stack table
function shockTally.tallyFrame(tally, stack)
  local standing, newlyMatched = 0, 0
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color == SHOCK and not panel.isGarbage then
        if not tally.seen[panel.id] then
          tally.seen[panel.id] = true
          tally.arrived = tally.arrived + 1
        end
        if panel.state == "matched" then
          if not tally.matched[panel.id] then
            tally.matched[panel.id] = true
            newlyMatched = newlyMatched + 1
          end
        else
          standing = standing + 1
        end
      end
    end
  end
  if newlyMatched > 0 then
    tally.matches = tally.matches + 1
    tally.taken = tally.taken + newlyMatched
    tally.strandedAtMatch = tally.strandedAtMatch + standing
  end
end

---Reads what the game ended with: the shock rows the stack sent and the shock panels left standing.
---@param tally table
---@param stack table
function shockTally.finish(tally, stack)
  tally.pops = stack.panels_cleared
  tally.rows = 0
  for _, garbage in ipairs(stack.outgoingGarbage.history) do
    if garbage.isMetal then
      tally.rows = tally.rows + 1
    end
  end
  tally.left = 0
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color == SHOCK and not panel.isGarbage and panel.state ~= "matched" then
        tally.left = tally.left + 1
      end
    end
  end
end

shockTally.HEADER = "pops\tarrived\tmatches\ttaken\tstranded\trows\tleft"

---The tally's numbers, tab separated in HEADER's order.
---@param tally table
---@return string
function shockTally.formatLine(tally)
  return string.format("%d\t%d\t%d\t%d\t%d\t%d\t%d", tally.pops, tally.arrived, tally.matches, tally.taken, tally.strandedAtMatch, tally.rows,
                       tally.left)
end

return shockTally
