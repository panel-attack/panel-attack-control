local logger = require("common.lib.logger")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local StackReplayTestingUtils = require("common.tests.engine.StackReplayTestingUtils")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")
local CpuPlanner = require("tools.panelAttackControlRuntime.scripts.session.CpuPlanner")

-- Plays real matches with the planner to prove it clears panels on a board the engine generated,
-- which is the only claim that matters and the one a grid written out by hand cannot make.
-- The loop here is the same one a scripted client drives the game with, minus love:
-- look at the stack, plan, step the cursor one cell, swap when it arrives.

local DIRECTION_INPUT = {
  Up = KeyDataEncoding.up,
  Down = KeyDataEncoding.down,
  Left = KeyDataEncoding.left,
  Right = KeyDataEncoding.right,
}
-- how long the bot leaves the panels alone after a swap, as a scripted client does
local SETTLE_FRAMES = 6
-- how long it holds raise when it has nothing to swap, as a scripted client does
local RAISE_FRAMES = 4
-- a minute of play, long enough for the board to go ragged and be levelled out again
local PLAY_FRAMES = 3600

---@param match Match
---@param stack Stack
---@param decide fun(stack: Stack): string the input for this frame
---@param frames integer
local function play(match, stack, decide, frames)
  for _ = 1, frames do
    stack:receiveConfirmedInput(decide(stack))
    match:run()
  end
end

-- Decides one frame the way the scripted bot does
---@return fun(stack: Stack): string
local function cpuInput()
  local settledAt = 0
  local raiseUntil = 0

  return function(stack)
    if stack.clock < settledAt then
      return KeyDataEncoding.idle
    end

    local grid = CpuPlanner.fromStack(stack)
    local swap = CpuPlanner.plan(grid).swaps[1]
    if not swap then
      -- nothing to swap: raise for new panels rather than wait for the stack to rise on its own
      if not CpuPlanner.shouldRaise(grid) then
        return KeyDataEncoding.idle
      end
      if stack.clock >= raiseUntil then
        raiseUntil = stack.clock + RAISE_FRAMES
        settledAt = stack.clock + RAISE_FRAMES + SETTLE_FRAMES
      end

      return KeyDataEncoding.raise
    end

    local step = CpuPlanner.getCursorStep(grid.cursorRow, grid.cursorCol, swap.row, swap.col)
    if step then
      return DIRECTION_INPUT[step]
    elseif CpuPlanner.isSwapStillOn(grid, swap) then
      settledAt = stack.clock + SETTLE_FRAMES
      return KeyDataEncoding.swap
    end

    return KeyDataEncoding.idle
  end
end

-- Mashing, the way the scripts played before the planner existed, for a number to compare against.
-- The seed is fixed so the comparison is the same one every time this test runs.
---@return fun(stack: Stack): string
local function mashingInput()
  local directions = {KeyDataEncoding.up, KeyDataEncoding.down, KeyDataEncoding.left, KeyDataEncoding.right}
  local frame = 0
  math.randomseed(20260826)

  return function()
    frame = frame + 1
    if frame % 4 == 0 then
      return KeyDataEncoding.swap
    end

    return directions[math.random(#directions)]
  end
end

local function testThePlannerClearsPanelsOnARealBoard()
  local match = StackReplayTestingUtils.createEndlessMatch(nil, nil, 5)
  local stack = matchStacks.getEngineStack(match)

  play(match, stack, cpuInput(), PLAY_FRAMES)

  logger.info("cpu cleared " .. stack.panels_cleared .. " panels in " .. PLAY_FRAMES
              .. " frames, game over clock " .. stack.game_over_clock)
  assert(stack.panels_cleared >= 40,
         "the planner only cleared " .. stack.panels_cleared .. " panels in " .. PLAY_FRAMES .. " frames")
end

local function testThePlannerClearsMoreThanMashingDoes()
  local cpuMatch = StackReplayTestingUtils.createEndlessMatch(nil, nil, 5)
  local mashMatch = StackReplayTestingUtils.createEndlessMatch(nil, nil, 5)

  local cpuStack, mashStack = matchStacks.getEngineStack(cpuMatch), matchStacks.getEngineStack(mashMatch)

  play(cpuMatch, cpuStack, cpuInput(), PLAY_FRAMES)
  play(mashMatch, mashStack, mashingInput(), PLAY_FRAMES)

  local planned = cpuStack.panels_cleared
  local mashed = mashStack.panels_cleared
  logger.info("in " .. PLAY_FRAMES .. " frames the planner cleared " .. planned .. " panels, mashing cleared " .. mashed)
  assert(planned > mashed, "the planner cleared " .. planned .. " panels where mashing cleared " .. mashed)
end

local function testThePlannerNeverAsksForASwapTheEngineRefuses()
  local match = StackReplayTestingUtils.createEndlessMatch(nil, nil, 5)
  local stack = matchStacks.getEngineStack(match)
  local denied = 0
  stack:connectSignal("swapDenied", stack, function()
    denied = denied + 1
  end)

  play(match, stack, cpuInput(), PLAY_FRAMES)

  -- a denied swap means the planner believed something about the grid that the engine did not
  assert(denied == 0, "the engine refused " .. denied .. " of the planner's swaps")
end

testThePlannerClearsPanelsOnARealBoard()
testThePlannerClearsMoreThanMashingDoes()
testThePlannerNeverAsksForASwapTheEngineRefuses()
