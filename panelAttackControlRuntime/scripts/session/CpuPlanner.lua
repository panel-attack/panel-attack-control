-- Works out what a scripted bot should swap next from nothing but a snapshot of the panel grid.
-- Deliberately knows nothing about love, GAME or the engine: the script layer reads the stack and
-- presses the buttons, this decides where the cursor should go, which is the only part worth
-- testing and the only part that is hard to get right.
-- It plays the way a beginner does. Take a match that is one swap away; otherwise walk three of a
-- color together along a row, or up into one column. A board that has been played for a while has
-- none of the first kind left - the bot eats those as they appear - so most of its game is the
-- column work: a panel can never change row, but it can change column, so a column match is built
-- out of panels that each arrive along their own row.
-- Chains and combos happen out of that by accident rather than by design.
---@class CpuGridCell
---@field color integer 0 is empty, 1-8 are matchable colors, 9 is colorless garbage
---@field state string the panel state, see Panel.lua
---@field isGarbage boolean? garbage panels can never be swapped

---@class CpuGrid
---@field width integer how many columns the stack has
---@field height integer how many rows the snapshot covers
---@field topRow integer the highest row the cursor is currently allowed to reach
---@field cursorRow integer the row the cursor is on
---@field cursorCol integer the column the left half of the cursor is on
---@field swapsAllowed boolean false while the game refuses every swap regardless of the panels
---@field rows table<integer, table<integer, CpuGridCell>> rows[row][column], row 1 is the bottom

---@class CpuSwap
---@field row integer the row to swap in
---@field col integer the left of the two columns to swap, so the cursor sits exactly here
---@field leftColor integer the color that has to be at col for this swap to still be the planned one
---@field rightColor integer the color that has to be at col + 1

---@class CpuPlan
---@field kind string "match" for a swap that clears panels now, "setup" and "column" for ones that
--- work towards clearing them later along a row and up a column, "pair" for one that stacks two of
--- a color so a column can be built at all, "flatten" for one that levels the columns so setups
--- become possible again, "idle" when there is nothing worth doing
---@field swaps CpuSwap[] the swaps to perform in order, empty when idle

---@class CpuPlanner
local CpuPlanner = {}

-- how many panels have to line up for a match
local MATCH_LENGTH = 3
-- how many rows the bot leaves free above the stack before it stops pulling new rows up
local RAISE_HEADROOM_ROWS = 3
-- colors 1 to 7 are the regular panels and 8 is shock, see Panel.allPossibleColorsArray
local MAX_MATCHABLE_COLOR = 8
-- Panel states in which a panel sits still and counts towards a match, see checkMatches.canMatch.
-- Everything else is mid animation: it is either about to move somewhere else or about to vanish,
-- and planning around it plans around a grid that no longer exists by the time the cursor arrives.
local SETTLED_STATES = {normal = true, landing = true}

---@param grid CpuGrid
---@param row integer
---@param col integer
---@return CpuGridCell?
function CpuPlanner.getCell(grid, row, col)
  local cells = grid.rows[row]

  return cells and cells[col]
end

-- Whether a panel is sitting still, has a color and would count towards a match right now
---@param cell CpuGridCell?
---@return boolean
function CpuPlanner.isSettled(cell)
  if not cell or cell.isGarbage then
    return false
  end

  return cell.color > 0 and cell.color < 9 and SETTLED_STATES[cell.state] == true
end

-- The color of a settled panel, nil for a cell with none
---@param cell CpuGridCell?
---@return integer?
function CpuPlanner.findSettledColor(cell)
  if cell and CpuPlanner.isSettled(cell) then
    return cell.color
  end

  return nil
end

-- Whether the game would accept a swap of (row, col) with (row, col + 1).
-- This mirrors the checks in Stack:canSwap that a planner can see from a snapshot; the engine has
-- the last word, so the script re-asks this right before it presses rather than trusting a plan
-- that was made several frames ago.
---@param grid CpuGrid
---@param row integer
---@param col integer
---@return boolean
function CpuPlanner.canSwap(grid, row, col)
  if row < 1 or row > grid.topRow or col < 1 or col + 1 > grid.width then
    return false
  end

  local left = CpuPlanner.getCell(grid, row, col)
  local right = CpuPlanner.getCell(grid, row, col + 1)
  if not left or not right then
    return false
  elseif left.isGarbage or right.isGarbage then
    return false
  elseif left.color == 0 and right.color == 0 then
    return false
  elseif not CpuPlanner.isSettled(left) and left.color ~= 0 then
    return false
  elseif not CpuPlanner.isSettled(right) and right.color ~= 0 then
    return false
  end

  -- a panel that is about to drop into the row would land on top of the swap while it happens
  local above = grid.rows[row + 1]
  if above and (above[col].state == "hovering" or above[col + 1].state == "hovering") then
    return false
  end

  return true
end

-- Reads a color out of the grid as it would be after the given swap, which is how a candidate
-- swap is judged without copying the whole grid for every one of the thirty odd candidates
---@param grid CpuGrid
---@param swap CpuSwap
---@param row integer
---@param col integer
---@return CpuGridCell?
local function getCellAfterSwap(grid, swap, row, col)
  if row == swap.row and col == swap.col then
    return CpuPlanner.getCell(grid, row, swap.col + 1)
  elseif row == swap.row and col == swap.col + 1 then
    return CpuPlanner.getCell(grid, row, swap.col)
  end

  return CpuPlanner.getCell(grid, row, col)
end

-- Counts how many settled panels of the same color meet at a position, walking both ways along
-- one axis the way the engine's own match check does
---@param grid CpuGrid
---@param swap CpuSwap
---@param row integer
---@param col integer
---@param rowStep integer
---@param colStep integer
---@return integer
local function runLength(grid, swap, row, col, rowStep, colStep)
  local color = CpuPlanner.findSettledColor(getCellAfterSwap(grid, swap, row, col))
  if not color then
    return 0
  end

  local length = 1
  for _, direction in ipairs({1, -1}) do
    local step = 1
    while true do
      local cell = getCellAfterSwap(grid, swap, row + rowStep * step * direction, col + colStep * step * direction)
      if CpuPlanner.findSettledColor(cell) ~= color then
        break
      end
      length = length + 1
      step = step + 1
    end
  end

  return length
end

-- Whether a swap would put three of a color in a line, horizontally or vertically.
-- Only the two panels the swap moves need looking at: nothing else on the grid changed.
---@param grid CpuGrid
---@param swap CpuSwap
---@return boolean
function CpuPlanner.doesSwapCompleteMatch(grid, swap)
  for _, col in ipairs({swap.col, swap.col + 1}) do
    if runLength(grid, swap, swap.row, col, 0, 1) >= MATCH_LENGTH
    or runLength(grid, swap, swap.row, col, 1, 0) >= MATCH_LENGTH then
      return true
    end
  end

  return false
end

-- Finds a swap that clears panels on the spot, lowest row and leftmost column first
---@param grid CpuGrid
---@return CpuSwap?
function CpuPlanner.findMatchingSwap(grid)
  for row = 1, math.min(grid.topRow, grid.height) do
    for col = 1, grid.width - 1 do
      local leftColor = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row, col))
      local rightColor = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row, col + 1))
      -- swapping a panel into empty space drops it somewhere else entirely, so those are left to
      -- players who can see where it lands
      if leftColor and rightColor and CpuPlanner.canSwap(grid, row, col) then
        local swap = {row = row, col = col, leftColor = leftColor, rightColor = rightColor}
        if CpuPlanner.doesSwapCompleteMatch(grid, swap) then
          return swap
        end
      end
    end
  end

  return nil
end

-- Turns "these three panels belong in those three columns" into the swaps that get them there.
-- Panels are walked one column at a time and never past each other, so the row keeps its order and
-- every step is a swap the game would accept.
---@param row integer
---@param columns integer[] where the three panels are now, ascending
---@param target integer the leftmost column of where they should end up
---@return CpuSwap[]
local function planGatheringSwaps(row, columns, target)
  local swaps = {}
  local positions = {columns[1], columns[2], columns[3]}
  local targets = {target, target + 1, target + 2}

  local moved = true
  while moved do
    moved = false
    for index = 1, MATCH_LENGTH do
      local from = positions[index]
      local to = targets[index]
      if from ~= to then
        local step = to > from and 1 or -1
        local neighbor = from + step
        -- two of the triple never swap with each other: that would undo the gathering it is doing
        if neighbor == positions[index - 1] or neighbor == positions[index + 1] then
          return swaps
        end
        swaps[#swaps + 1] = {row = row, col = math.min(from, neighbor), leftColor = 0, rightColor = 0}
        positions[index] = neighbor
        moved = true
      end
    end
  end

  return swaps
end

-- Where each color sits in a row, indexed by color so the search over them keeps a fixed order.
-- Iterating a color keyed table instead would let the same board produce a different plan from
-- one look to the next, and a bot that changes its mind every frame never finishes anything.
---@param grid CpuGrid
---@param row integer
---@return table<integer, integer[]>
local function getColumnsByColorInRow(grid, row)
  local columnsByColor = {}
  for col = 1, grid.width do
    local color = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row, col))
    if color then
      local columns = columnsByColor[color] or {}
      columns[#columns + 1] = col
      columnsByColor[color] = columns
    end
  end

  return columnsByColor
end

-- Whether every panel between two columns of a row can be shuffled through.
-- Empty space is what makes a gathering plan fall apart: a panel swapped over a hole falls out of
-- the row and the two panels the bot was carefully walking together end up on different rows.
---@param grid CpuGrid
---@param row integer
---@param fromColumn integer
---@param toColumn integer
---@return boolean
local function isRowShufflable(grid, row, fromColumn, toColumn)
  for col = fromColumn, toColumn do
    if not CpuPlanner.isSettled(CpuPlanner.getCell(grid, row, col)) then
      return false
    end
  end

  return true
end

-- The shortest sequence of swaps that brings three of one color together somewhere in a row.
-- Every color and every run of three of it is tried, not just the first three panels that happen
-- to share a color: on a ragged board most candidates are unreachable across a gap, and giving up
-- on the row at the first one leaves the bot standing still on a row it could have played.
---@param grid CpuGrid
---@param row integer
---@return CpuSwap[]? swaps nil when nothing in the row can be gathered
local function findCheapestSetupInRow(grid, row)
  local columnsByColor = getColumnsByColorInRow(grid, row)
  local best = nil

  for color = 1, MAX_MATCHABLE_COLOR do
    local columns = columnsByColor[color]
    for first = 1, (columns and #columns or 0) - MATCH_LENGTH + 1 do
      local triple = {columns[first], columns[first + 1], columns[first + 2]}
      -- gather around the middle panel so the outer two travel as little as possible; a triple
      -- always has a panel either side of its middle one, so those columns are inside the grid
      local target = triple[2] - 1
      local from = math.min(triple[1], target)
      local to = math.max(triple[3], target + MATCH_LENGTH - 1)
      if isRowShufflable(grid, row, from, to) then
        local swaps = planGatheringSwaps(row, triple, target)
        if #swaps > 0 and CpuPlanner.canSwap(grid, swaps[1].row, swaps[1].col)
        and (best == nil or #swaps < #best) then
          best = swaps
        end
      end
    end
  end

  return best
end

-- The swaps that walk one panel along a row until it sits in the target column. Everything it
-- passes shifts one column the other way, which is why only its own row is ever disturbed.
---@param row integer
---@param fromColumn integer
---@param toColumn integer
---@return CpuSwap[]
local function walkSwaps(row, fromColumn, toColumn)
  local swaps = {}
  local step = toColumn > fromColumn and 1 or -1

  for col = fromColumn, toColumn - step, step do
    swaps[#swaps + 1] = {row = row, col = math.min(col, col + step), leftColor = 0, rightColor = 0}
  end

  return swaps
end

-- Notes down what each swap of a sequence expects to find under the cursor by walking the row
-- forward through the sequence. The bot only ever presses the first swap of a plan before looking
-- again, but a swap it made a moment ago is exactly what a check for staleness has to allow for.
---@param grid CpuGrid
---@param row integer
---@param swaps CpuSwap[]
local function recordExpectedColors(grid, row, swaps)
  local colors = {}
  for col = 1, grid.width do
    colors[col] = assert(CpuPlanner.getCell(grid, row, col), "a row being planned has a cell in every column").color
  end

  for _, swap in ipairs(swaps) do
    swap.leftColor = colors[swap.col]
    swap.rightColor = colors[swap.col + 1]
    colors[swap.col], colors[swap.col + 1] = colors[swap.col + 1], colors[swap.col]
  end
end

-- Finds the cheapest row in which three panels of one color can be walked together.
-- Lower rows win ties because they are the least likely to be disturbed by panels falling from
-- above, and because a plan that keeps being chosen is a plan that gets finished.
---@param grid CpuGrid
---@return CpuSwap[] swaps empty when no row can be gathered
function CpuPlanner.findSetupSwaps(grid)
  for row = 1, math.min(grid.topRow, grid.height) do
    local swaps = findCheapestSetupInRow(grid, row)
    if swaps then
      recordExpectedColors(grid, row, swaps)
      return swaps
    end
  end

  return {}
end

-- Takes the snapshot the rest of this module works on off an engine Stack.
-- Only the fields are read, nothing on the stack is touched: a computer player must never alter
-- the stack it is reading, and here it would alter a stack the engine is rolling back and
-- resimulating several times a second.
---@param stack table an engine Stack, or anything shaped like one
---@return CpuGrid
function CpuPlanner.fromStack(stack)
  ---@type CpuGrid
  local grid = {
    width = stack.width,
    height = stack.height,
    topRow = stack.top_cur_row or stack.height,
    cursorRow = stack.cur_row or 1,
    cursorCol = stack.cur_col or 1,
    -- Stack:canSwap refuses everything during the countdown and on the first frame of a match. A
    -- planner that does not know that spends the countdown pressing swaps the game throws away and
    -- reports itself as playing while nothing happens.
    swapsAllowed = not stack.do_countdown and (stack.clock or 0) > 1,
    rows = {},
  }

  -- row 0 holds the row that is still rising into view. It is dimmed, unmatchable and unreachable
  -- by the cursor, and it becomes row 1 the moment the stack rises, so planning with it plans with
  -- panels that are not in play yet.
  for row = 1, grid.height do
    local panels = stack.panels[row]
    if not panels then
      break
    end

    local cells = {}
    for col = 1, grid.width do
      local panel = panels[col]
      cells[col] = {color = panel.color, state = panel.state, isGarbage = panel.isGarbage}
    end
    grid.rows[row] = cells
  end

  return grid
end

-- Decides what to do with the grid as it stands
---@param grid CpuGrid
---@return CpuPlan
function CpuPlanner.plan(grid)
  if grid.swapsAllowed == false then
    return {kind = "idle", swaps = {}}
  end

  local swap = CpuPlanner.findMatchingSwap(grid)
  if swap then
    return {kind = "match", swaps = {swap}}
  end

  -- both setups end in a match, so the cheaper one is simply the better play
  local rowSwaps = CpuPlanner.findSetupSwaps(grid)
  local columnSwaps = CpuPlanner.findVerticalSetupSwaps(grid)
  if #rowSwaps > 0 and (#columnSwaps == 0 or #rowSwaps <= #columnSwaps) then
    return {kind = "setup", swaps = rowSwaps}
  elseif #columnSwaps > 0 then
    return {kind = "column", swaps = columnSwaps}
  end

  local pairSwaps = CpuPlanner.findPairBuildingSwaps(grid)
  if #pairSwaps > 0 then
    return {kind = "pair", swaps = pairSwaps}
  end

  local flattening = CpuPlanner.findFlatteningSwap(grid)
  if flattening then
    return {kind = "flatten", swaps = {flattening}}
  end

  return {kind = "idle", swaps = {}}
end

-- Whether a swap planned a moment ago is still the swap it was.
-- The stack rises, panels fall and garbage lands while the cursor is walking to where it was sent,
-- and pressing swap regardless is how a bot undoes the setup it just spent four swaps building.
---@param grid CpuGrid the grid as it is now
---@param swap CpuSwap a swap planned from an earlier look at the grid
---@return boolean
function CpuPlanner.isSwapStillOn(grid, swap)
  local left = CpuPlanner.getCell(grid, swap.row, swap.col)
  local right = CpuPlanner.getCell(grid, swap.row, swap.col + 1)
  if not left or not right or not CpuPlanner.canSwap(grid, swap.row, swap.col) then
    return false
  end

  return left.color == swap.leftColor and right.color == swap.rightColor
end

-- The nearest panel of a color in a row that could be walked to a column, ignoring the column
-- itself and any panel that cannot be shuffled the whole way there
---@param grid CpuGrid
---@param row integer
---@param col integer the column the panel has to end up in
---@param color integer
---@return integer? column
local function findNearestSourceInRow(grid, row, col, color)
  for distance = 1, grid.width - 1 do
    for _, candidate in ipairs({col - distance, col + distance}) do
      local cell = CpuPlanner.getCell(grid, row, candidate)
      if CpuPlanner.findSettledColor(cell) == color
      and isRowShufflable(grid, row, math.min(col, candidate), math.max(col, candidate)) then
        return candidate
      end
    end
  end

  return nil
end

-- Whether a row is one a third panel of the color could be walked along to finish a column: it
-- has to be on the board, reachable by the cursor, and hold a settled panel of some other color.
-- A panel of the same color there would mean the column is already three long, which is a match
-- the board would have cleared rather than a setup to plan.
---@param grid CpuGrid
---@param col integer
---@param row integer
---@param color integer
---@return boolean
local function isCompletionRow(grid, col, row, color)
  if row < 1 or row > math.min(grid.topRow, grid.height) then
    return false
  end

  local settledColor = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row, col))

  return settledColor ~= nil and settledColor ~= color
end

-- Every row a single panel could be walked along to turn part of a column into three of a color:
-- over a pair, under a pair, or into the gap between two of a color.
---@param grid CpuGrid
---@param col integer
---@param row integer the lowest of the rows being looked at
---@return integer? completionRow
---@return integer? color
local function findVerticalCandidate(grid, col, row)
  local lowerColor = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row, col))
  local middleColor = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row + 1, col))
  if not lowerColor or not middleColor then
    return nil, nil
  end

  if lowerColor == middleColor then
    for _, completionRow in ipairs({row + 2, row - 1}) do
      if isCompletionRow(grid, col, completionRow, lowerColor) then
        return completionRow, lowerColor
      end
    end
  else
    if CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row + 2, col)) == lowerColor then
      return row + 1, lowerColor
    end
  end

  return nil, nil
end

-- Walks a panel along a row into the column where it finishes a vertical three.
-- This is what a board the bot has been playing for a while actually offers. Three of a color
-- side by side in one row is material the bot eats the moment it appears, so what is left over is
-- pairs of a color sitting in different rows, and a panel can never change row. It can change
-- column though, and a column match is built out of panels that each arrive along their own row.
---@param grid CpuGrid
---@return CpuSwap[] swaps empty when no column can be finished
function CpuPlanner.findVerticalSetupSwaps(grid)
  local best, bestRow = nil, nil

  for col = 1, grid.width do
    for row = 1, math.min(grid.topRow, grid.height) - 1 do
      local completionRow, color = findVerticalCandidate(grid, col, row)
      if completionRow and color then
        local source = findNearestSourceInRow(grid, completionRow, col, color)
        local swaps = source and walkSwaps(completionRow, source, col)
        if swaps and CpuPlanner.canSwap(grid, swaps[1].row, swaps[1].col) and (best == nil or #swaps < #best) then
          best, bestRow = swaps, completionRow
        end
      end
    end
  end

  if not best or not bestRow then
    return {}
  end

  recordExpectedColors(grid, bestRow, best)

  return best
end

-- Whether two panels of a color stacked in rows row and row + 1 of a column could later be
-- finished by a third walked in along the row above or below them.
-- This is the difference between building something and shuffling: a pair nothing can ever reach
-- gets rebuilt somewhere else on the next turn, and the turn after that, forever.
---@param grid CpuGrid
---@param col integer the column the pair would stand in
---@param row integer the lower of its two rows
---@param color integer
---@return boolean
local function canPairBeFinished(grid, col, row, color)
  for _, completionRow in ipairs({row + 2, row - 1}) do
    if isCompletionRow(grid, col, completionRow, color)
    and findNearestSourceInRow(grid, completionRow, col, color) then
      return true
    end
  end

  return false
end

-- The cheaper of the two ways to stack two panels of a color into one column: walk the lower one
-- along its row to the upper one's column, or the upper one along its row to the lower one's
---@param grid CpuGrid
---@param row integer the lower of the two rows
---@param lowerColumn integer
---@param upperColumn integer
---@param color integer
---@return CpuSwap[]? swaps
---@return integer? row the row the swaps happen in
local function planStackingSwaps(grid, row, lowerColumn, upperColumn, color)
  local from = math.min(lowerColumn, upperColumn)
  local to = math.max(lowerColumn, upperColumn)

  for _, move in ipairs({{row = row, from = lowerColumn, to = upperColumn, column = upperColumn},
                         {row = row + 1, from = upperColumn, to = lowerColumn, column = lowerColumn}}) do
    if canPairBeFinished(grid, move.column, row, color) and isRowShufflable(grid, move.row, from, to) then
      local swaps = walkSwaps(move.row, move.from, move.to)
      if CpuPlanner.canSwap(grid, swaps[1].row, swaps[1].col) then
        return swaps, move.row
      end
    end
  end

  return nil, nil
end

-- Stacks two panels of a color into one column so that a vertical match becomes possible.
-- On a board the bot has already picked clean this is the only progress left to make: three of a
-- color in one row is gone, no column holds two of a color yet, and the pairs that are left lie
-- in different rows where nothing can reach them. One of them walked into the other's column turns
-- that dead pair into a column the next plan can finish.
---@param grid CpuGrid
---@return CpuSwap[] swaps empty when there is no pair worth stacking
function CpuPlanner.findPairBuildingSwaps(grid)
  local best, bestRow = nil, nil

  for row = 1, math.min(grid.topRow, grid.height) - 1 do
    for col = 1, grid.width do
      local lowerColor = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row, col))
      for above = 1, grid.width do
        local upperColor = CpuPlanner.findSettledColor(CpuPlanner.getCell(grid, row + 1, above))
        if above ~= col and lowerColor and lowerColor == upperColor then
          local swaps, swapRow = planStackingSwaps(grid, row, col, above, lowerColor)
          if swaps and (best == nil or #swaps < #best) then
            best, bestRow = swaps, swapRow
          end
        end
      end
    end
  end

  if not best or not bestRow then
    return {}
  end

  recordExpectedColors(grid, bestRow, best)

  return best
end

-- The row of the topmost panel in a column, 0 when the column is empty
---@param grid CpuGrid
---@param col integer
---@return integer
function CpuPlanner.getColumnHeight(grid, col)
  for row = grid.height, 1, -1 do
    local cell = CpuPlanner.getCell(grid, row, col)
    if cell and cell.color ~= 0 then
      return row
    end
  end

  return 0
end

-- Finds a panel to push off the top of a tall column into a shorter neighbor, where it falls.
-- Without this the bot gets stuck on a ragged board: rows near the top are full of gaps, a gap
-- cannot be shuffled through, and so every setup it can see is one it is not allowed to make.
-- Levelling the columns is also what a person does with a board they have nothing better to do
-- with, and it keeps producing new neighbors for panels that had none.
-- Only a difference of two or more is worth touching. Levelling a single step swaps a panel into a
-- column that is then the taller one, which the next plan would swap straight back.
---@param grid CpuGrid
---@return CpuSwap?
function CpuPlanner.findFlatteningSwap(grid)
  for col = 1, grid.width - 1 do
    local left = CpuPlanner.getColumnHeight(grid, col)
    local right = CpuPlanner.getColumnHeight(grid, col + 1)
    if math.abs(left - right) >= 2 then
      local row = math.max(left, right)
      local leftCell = CpuPlanner.getCell(grid, row, col)
      local rightCell = CpuPlanner.getCell(grid, row, col + 1)
      if CpuPlanner.canSwap(grid, row, col) and leftCell and rightCell then
        return {row = row, col = col, leftColor = leftCell.color, rightColor = rightCell.color}
      end
    end
  end

  return nil
end

-- How many rows of the stack hold panels, counted from the bottom up
---@param grid CpuGrid
---@return integer
function CpuPlanner.getStackHeight(grid)
  for row = grid.height, 1, -1 do
    for col = 1, grid.width do
      local cell = CpuPlanner.getCell(grid, row, col)
      if cell and cell.color ~= 0 then
        return row
      end
    end
  end

  return 0
end

-- Whether the bot should pull the next row up rather than wait for the stack to rise on its own.
-- A board it has cleared down to nothing has nothing left to plan with, and passive raise takes
-- long enough that a bot which never raises spends most of a match watching a board it cannot
-- play. What matters is how much room is left above the stack, not how tall the stack is: the
-- panels top out at the top of the grid, and garbage lands several rows at a time, so the last
-- few rows are not room to spend.
---@param grid CpuGrid
---@return boolean
function CpuPlanner.shouldRaise(grid)
  return CpuPlanner.getStackHeight(grid) + RAISE_HEADROOM_ROWS <= grid.height
end

-- The single direction to press to get one cell closer to a target, nil once the cursor is there.
-- One step at a time rather than a whole route, because the engine ignores cursor input while the
-- cursor is already moving and a script that counted out its presses would silently drift.
---@param fromRow integer
---@param fromCol integer
---@param toRow integer
---@param toCol integer
---@return string? keyName one of consts.KEY_NAMES
function CpuPlanner.getCursorStep(fromRow, fromCol, toRow, toCol)
  if fromRow < toRow then
    return "Up"
  elseif fromRow > toRow then
    return "Down"
  elseif fromCol < toCol then
    return "Right"
  elseif fromCol > toCol then
    return "Left"
  end

  return nil
end

return CpuPlanner
