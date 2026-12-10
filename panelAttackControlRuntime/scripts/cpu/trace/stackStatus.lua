-- A stack's clock, timers, chain and cursor on one line, the way the trace commands log it above a picture of the board.

local stackStatus = {}

---The clock, stop, pre-stop, shake, health, chain and cursor, as the replay traces log them.
---@param stack Stack
---@return string
function stackStatus.describe(stack)
  return string.format("clock %d  stop %d  pre-stop %d  shake %d  health %d  chain %d  cursor r%d c%d", stack.clock,
                       stack.stop_time, stack.pre_stop_time or 0, stack.shake_time, stack.health or 0, stack.chain_counter or 0,
                       stack.cur_row, stack.cur_col)
end

---The clock, cursor, chain, stop, pre-stop, shake and health, and whether the rise is locked and the stack topped out,
---as the puzzle traces log them.
---@param stack Stack
---@return string
function stackStatus.describeWithRiseLock(stack)
  return string.format("clock %d  cursor %d,%d  chain %d  stop %d  pre %d  shake %d  health %d  %s%s", stack.clock,
                       stack.cur_row, stack.cur_col, stack.chain_counter, stack.stop_time or 0, stack.pre_stop_time or 0,
                       stack.shake_time or 0, stack.health or 0, stack.rise_lock and "riseLocked " or "",
                       stack:isToppedOut() and "toppedOut" or "")
end

return stackStatus
