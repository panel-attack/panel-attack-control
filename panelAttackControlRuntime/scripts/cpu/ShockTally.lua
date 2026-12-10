local class = require("common.lib.class")

-- How one stack played its shock panels, tallied frame by frame: the shock matches it made, the shock panels each
-- took and left standing, the shock rows those matches sent, and the shock panels still on the board at the end.
---@class ShockTally
---@field pops integer panels the stack popped
---@field arrived integer shock panels that came onto the board
---@field matches integer shock matches made
---@field taken integer shock panels those matches took
---@field strandedAtMatch integer shock panels left standing at those matches
---@field rows integer shock rows sent
---@field left integer shock panels still standing at the end
---@field seen table<integer, boolean> the shock panels that have come onto the board, by id
---@field matched table<integer, boolean> the shock panels matched, by id
---@overload fun(): ShockTally
local ShockTally = class(
  ---@param self ShockTally
  function(self)
    self.pops, self.arrived, self.matches, self.taken, self.strandedAtMatch, self.rows, self.left = 0, 0, 0, 0, 0, 0, 0
    self.seen, self.matched = {}, {}
  end
)

-- the color of a shock panel
ShockTally.SHOCK_COLOR = 8

ShockTally.HEADER = "pops\tarrived\tmatches\ttaken\tstranded\trows\tleft"

---Adds the frame the stack has just run to the tally.
---@param stack table
function ShockTally:tallyFrame(stack)
  local standing, newlyMatched = 0, 0
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color == ShockTally.SHOCK_COLOR and not panel.isGarbage then
        if not self.seen[panel.id] then
          self.seen[panel.id] = true
          self.arrived = self.arrived + 1
        end
        if panel.state == "matched" then
          if not self.matched[panel.id] then
            self.matched[panel.id] = true
            newlyMatched = newlyMatched + 1
          end
        else
          standing = standing + 1
        end
      end
    end
  end
  if newlyMatched > 0 then
    self.matches = self.matches + 1
    self.taken = self.taken + newlyMatched
    self.strandedAtMatch = self.strandedAtMatch + standing
  end
end

---Reads what the game ended with: the panels the stack popped, the shock rows it sent and the shock panels left standing.
---@param stack table
function ShockTally:finish(stack)
  self.pops = stack.panels_cleared
  self.rows = 0
  for _, garbage in ipairs(stack.outgoingGarbage.history) do
    if garbage.isMetal then
      self.rows = self.rows + 1
    end
  end
  self.left = 0
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color == ShockTally.SHOCK_COLOR and not panel.isGarbage and panel.state ~= "matched" then
        self.left = self.left + 1
      end
    end
  end
end

---The tally's numbers, tab separated in HEADER's order.
---@return string
function ShockTally:formatLine()
  return string.format("%d\t%d\t%d\t%d\t%d\t%d\t%d", self.pops, self.arrived, self.matches, self.taken, self.strandedAtMatch,
                       self.rows, self.left)
end

return ShockTally
