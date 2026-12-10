local CpuPlanner = require("tools.panelAttackControlRuntime.scripts.session.CpuPlanner")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")

-- The two ways a bot plays a match: on purpose, and by mashing.
-- Playing on purpose reads the local player's panel grid, asks CpuPlanner what to swap and walks
-- the cursor there through the input driver.
-- Everything that decides anything lives in CpuPlanner, which is what makes the decisions testable
-- without a running game.
-- Input still goes through the driver rather than into the stack, because a bot that pokes
-- cur_col to move exercises none of the input path a session is being recorded to measure.
---@class CpuPlay
local cpuPlay = {}

-- Why each turn did what it did. A bot that visibly stops playing has three quite different ways
-- of getting there - no grid to read, a plan it could not press before the board moved, or nothing
-- worth pressing at all - and they need different fixes, so count them separately rather than
-- infer from how long it stood still.
cpuPlay.stats = {match = 0, setup = 0, column = 0, pair = 0, flatten = 0, raised = 0, idle = 0, stale = 0,
                 noGrid = 0}

function cpuPlay.resetStats()
  for key in pairs(cpuPlay.stats) do
    cpuPlay.stats[key] = 0
  end
end

---@return string
function cpuPlay.report()
  local stats = cpuPlay.stats

  return string.format("turns match=%d setup=%d column=%d pair=%d flatten=%d raised=%d idle=%d stale=%d noGrid=%d",
                       stats.match, stats.setup, stats.column, stats.pair, stats.flatten, stats.raised,
                       stats.idle, stats.stale, stats.noGrid)
end

-- How many direction presses one swap may spend on getting the cursor into place before the bot
-- gives up on it and looks at the grid again. The far corner of the grid is fourteen cells away
-- and the engine eats presses that arrive while the cursor is still moving, so the budget has to
-- be well over the distance or long trips would always be abandoned just short of the target.
local MAX_CURSOR_STEPS = 24
-- how long to wait after a swap: the panels are still swapping for a few frames afterwards and
-- planning off a grid mid swap plans off panels that are between two columns
local SETTLE_FRAMES = 6
-- how long to hold raise when the board has run out of things to play with
local RAISE_FRAMES = 4
-- how long to hold a direction, and how long to leave between presses. The engine ignores cursor
-- input while the cursor is already moving, so the presses have to be spaced out rather than
-- counted out.
local CURSOR_HOLD_FRAMES = 2
local CURSOR_GAP_FRAMES = 2

-- The grid the bot should plan off, nil whenever there is nothing to plan for
---@return CpuGrid?
function cpuPlay.readGrid()
  local stack = gameState.getLocalEngineStack()
  if not stack or not stack.panels or not stack.width then
    return nil
  end

  return CpuPlanner.fromStack(stack)
end

-- Walks the cursor onto a swap and presses it, checking the grid again on every step.
-- The stack keeps rising and panels keep falling while the cursor travels, so a plan is only worth
-- pressing if the panels it was made for are still under the cursor when it arrives.
---@param bot ScriptBot
---@param driver table
---@param swap CpuSwap
---@return boolean swapped
local function performSwap(bot, driver, swap)
  for _ = 1, MAX_CURSOR_STEPS do
    local grid = cpuPlay.readGrid()
    if not grid then
      return false
    end

    local step = CpuPlanner.getCursorStep(grid.cursorRow, grid.cursorCol, swap.row, swap.col)
    if not step then
      if not CpuPlanner.isSwapStillOn(grid, swap) then
        return false
      end
      driver.press("Swap1", 2)
      bot:wait(SETTLE_FRAMES)
      return true
    end

    driver.press(step, CURSOR_HOLD_FRAMES)
    bot:wait(CURSOR_GAP_FRAMES)
  end

  return false
end

-- Takes one turn: plan, then press the first swap of the plan.
-- Only the first, because the rest of the plan is made from a grid that this swap has just changed
-- and that the stack keeps changing anyway. Replanning every time costs nothing next to the frames
-- the cursor spends traveling, and it is what lets the bot pick a setup back up after a rise
-- moved it a row.
---@param bot ScriptBot
---@param driver table
---@return integer swaps how many swaps were pressed, for the caller's match statistics
function cpuPlay.takePlannedTurn(bot, driver)
  local grid = cpuPlay.readGrid()
  -- no readable grid means no match to play, and a match that refuses every swap - the countdown -
  -- is not worth pressing into either
  if not grid or not grid.swapsAllowed then
    cpuPlay.stats.noGrid = cpuPlay.stats.noGrid + 1
    bot:wait(SETTLE_FRAMES)
    return 0
  end

  local plan = CpuPlanner.plan(grid)
  if #plan.swaps == 0 then
    -- nothing worth swapping, so pull the next row up rather than stand still, unless the stack is
    -- already high enough that raising would only shorten the match
    if CpuPlanner.shouldRaise(grid) then
      cpuPlay.stats.raised = cpuPlay.stats.raised + 1
      driver.press("Raise1", RAISE_FRAMES)
    else
      -- Nothing to play and no room to raise into: the stack is near the top and every search came
      -- back empty. Waiting here is deliberate - raising would only top the stack out sooner, and
      -- there is no legal swap left that makes the board any better.
      cpuPlay.stats.idle = cpuPlay.stats.idle + 1
    end
    bot:wait(SETTLE_FRAMES)

    return 0
  end

  if performSwap(bot, driver, plan.swaps[1]) then
    cpuPlay.stats[plan.kind] = (cpuPlay.stats[plan.kind] or 0) + 1
    return 1
  end

  -- the plan went stale before it could be pressed. Waiting a moment matters beyond politeness:
  -- the caller loops on this function, so a turn that neither presses nor waits never gives the
  -- game a frame to change its mind in and the run hangs on a plan it can no longer perform.
  cpuPlay.stats.stale = cpuPlay.stats.stale + 1
  bot:wait(SETTLE_FRAMES)

  return 0
end

-- Mashing: a random direction and a swap, with a raise every so often so the stack keeps climbing
-- towards a top out rather than the bots idling at the bottom of the screen for ten minutes.
---@param bot ScriptBot
---@param driver table
---@param swapsSoFar integer
---@return integer swaps
function cpuPlay.takeMashingTurn(bot, driver, swapsSoFar)
  driver.move()
  bot:wait(2)
  driver.press("Swap1", 2)
  bot:wait(2)
  if (swapsSoFar + 1) % 20 == 0 then
    driver.press("Raise1", 4)
    bot:wait(2)
  end

  return 1
end

return cpuPlay
