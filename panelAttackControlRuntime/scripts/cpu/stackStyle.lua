-- How one stack played a versus game, tallied frame by frame the same way for a recorded human and for a CPU:
-- presses as the APM display counts them and how hard they burst, rows held, frames raised, chains by length and combos by size.

local KeyDataEncoding = require("common.data.KeyDataEncoding")

local stackStyle = {}

-- the burst windows read, in frames: a second, three seconds, and the input budget's ten
stackStyle.BURST_WINDOWS = {60, 180, 600}
local COUNTED_KEYS = {2, 3, 4, 5, 6}

---A tally for one stack's game.
---@return table
function stackStyle.newTally()
  return {frames = 0, pressedAt = {}, held = {}, rows = 0, raises = 0, chains = {}, chain = 0, combos = {}}
end

---The most actions pressed inside any window of the given length.
---@param pressedAt integer[] frames an action was pressed on, in order
---@param window integer
---@return integer
function stackStyle.countMostInAWindow(pressedAt, window)
  local most, first = 0, 1
  for last = 1, #pressedAt do
    while pressedAt[last] - pressedAt[first] >= window do
      first = first + 1
    end
    most = math.max(most, last - first + 1)
  end

  return most
end

---The highest row holding a panel or a block, 0 for an empty board.
---@param stack table
---@param highestRow integer? the highest row looked at, every row of the board's by default
---@return integer
function stackStyle.findTopRow(stack, highestRow)
  for row = highestRow or #stack.panels, 1, -1 do
    for col = 1, stack.width do
      if stack.panels[row][col].color ~= 0 then
        return row
      end
    end
  end

  return 0
end

---The keys the stack pressed on the frame it has just run that it did not hold the frame before, by their bit in
---KeyDataEncoding's decoding, and whether it held raise. Keeps what it holds in held for the next frame.
---@param held table<integer, boolean?> the keys the stack held the frame before, by bit
---@param stack table
---@return integer[] pressed
---@return boolean raised
function stackStyle.trackPresses(held, stack)
  local keys = KeyDataEncoding.base64decode[stack.confirmedInput[stack.clock] or KeyDataEncoding.idle] or {}
  local pressed = {}
  for _, bit in ipairs(COUNTED_KEYS) do
    if keys[bit] and not held[bit] then
      pressed[#pressed + 1] = bit
    end
    held[bit] = keys[bit]
  end

  return pressed, keys[1] and true or false
end

---Adds the frame the stack has just run to its tally.
---@param tally table
---@param stack table
function stackStyle.tallyFrame(tally, stack)
  if tally.frames == 0 then
    stack:connectSignal("matched", tally, function(_, _, _, _, comboSize)
      if comboSize >= 4 then
        tally.combos[comboSize] = (tally.combos[comboSize] or 0) + 1
      end
    end)
  end
  tally.frames = tally.frames + 1
  local pressed, raised = stackStyle.trackPresses(tally.held, stack)
  if raised then
    tally.raises = tally.raises + 1
  end
  for _ = 1, #pressed do
    tally.pressedAt[#tally.pressedAt + 1] = stack.clock
  end
  tally.rows = tally.rows + math.min(stackStyle.findTopRow(stack), 12)
  if stack.chain_counter > 0 then
    tally.chain = math.max(tally.chain, stack.chain_counter)
  elseif tally.chain > 0 then
    tally.chains[tally.chain] = (tally.chains[tally.chain] or 0) + 1
    tally.chain = 0
  end
end

---One tab separated line for a tally: the game, the side, frames, presses, the most pressed in each burst window,
---summed rows, raised frames, chains as length x count and combos of four panels or more as size x count.
---@param tally table
---@param game string
---@param side integer|string
---@return string
function stackStyle.formatLine(tally, game, side)
  local lengths = {}
  for length, count in pairs(tally.chains) do
    lengths[#lengths + 1] = length .. "x" .. count
  end
  local fields = {game, side, tally.frames, #tally.pressedAt}
  for _, window in ipairs(stackStyle.BURST_WINDOWS) do
    fields[#fields + 1] = stackStyle.countMostInAWindow(tally.pressedAt, window)
  end
  fields[#fields + 1] = tally.rows
  fields[#fields + 1] = tally.raises
  fields[#fields + 1] = table.concat(lengths, ",")
  local sizes = {}
  for size, count in pairs(tally.combos) do
    sizes[#sizes + 1] = size .. "x" .. count
  end
  fields[#fields + 1] = table.concat(sizes, ",")

  return table.concat(fields, "\t")
end

return stackStyle
