local DemoDriver = require("tools.panelAttackControlRuntime.scripts.glossary.DemoDriver")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

-- Just the parts of a stack the driver reads, moved the way the engine moves them: a direction
-- pressed after a frame without one moves the cursor a cell.
local function fakeStack(row, column)
  local stack = {clock = 0, cur_row = row, cur_col = column}
  function stack:play(input)
    local _, _, up, down, left, right = unpack(KeyDataEncoding.base64decode[input])
    local moved = up or down or left or right
    if moved and not self.held then
      self.cur_row = self.cur_row + (up and 1 or 0) - (down and 1 or 0)
      self.cur_col = self.cur_col + (right and 1 or 0) - (left and 1 or 0)
    end
    self.held = moved
    self.clock = self.clock + 1
  end
  return stack
end

local function playUntilDone(driver, stack, limit)
  local inputs = {}
  while not driver:isDone() and #inputs < (limit or 200) do
    local input = driver:getInput(stack)
    inputs[#inputs + 1] = input
    stack:play(input)
  end
  return table.concat(inputs)
end

local function testASwapUnderTheCursorIsPressedOnTheFirstFrame()
  local driver = DemoDriver({{row = 3, column = 2}}, 1)
  local inputs = playUntilDone(driver, fakeStack(3, 2))

  assert(inputs == KeyDataEncoding.swap, inputs)
end

-- A direction held down only moves the cursor once until the repeat delay runs out, so the steps are
-- pressed with a release between them; the swap needs no release after the last one.
local function testTheCursorIsWalkedToTheSwapOneCellAtATime()
  local driver = DemoDriver({{row = 3, column = 4}}, 1)
  local stack = fakeStack(3, 2)
  local inputs = playUntilDone(driver, stack)

  local expected = KeyDataEncoding.right .. KeyDataEncoding.idle .. KeyDataEncoding.right .. KeyDataEncoding.swap
  assert(inputs == expected, inputs)
end

-- a cursor tapped every other frame crosses the board faster than anyone watching can follow
local function testAPacedDemoWaitsThatManyFramesBetweenMoves()
  local driver = DemoDriver({{row = 3, column = 4}}, 4)
  local inputs = playUntilDone(driver, fakeStack(3, 2))

  local wait = string.rep(KeyDataEncoding.idle, 3)
  local expected = KeyDataEncoding.right .. wait .. KeyDataEncoding.right .. wait .. KeyDataEncoding.swap
  assert(inputs == expected, inputs)
end

-- a viewer follows a cursor moved at an even, unhurried pace, which only a frame trick needs to beat
local function testADemoWithoutAPaceWaitsTheDefaultBetweenMoves()
  local driver = DemoDriver({{row = 3, column = 4}})
  local inputs = playUntilDone(driver, fakeStack(3, 2))

  local wait = string.rep(KeyDataEncoding.idle, DemoDriver.DEFAULT_PACE - 1)
  local expected = KeyDataEncoding.right .. wait .. KeyDataEncoding.right .. wait .. KeyDataEncoding.swap
  assert(DemoDriver.DEFAULT_PACE == 10 and inputs == expected, inputs)
end

local function testAPacedDemoWaitsThatManyFramesBetweenSwaps()
  local driver = DemoDriver({{row = 1, column = 1}, {row = 1, column = 1}}, 4)
  local inputs = playUntilDone(driver, fakeStack(1, 1))

  assert(inputs == KeyDataEncoding.swap .. string.rep(KeyDataEncoding.idle, 3) .. KeyDataEncoding.swap, inputs)
end

local function testASwapWithAFrameWaitsForThatFrame()
  local driver = DemoDriver({{row = 3, column = 2, frame = 5}}, 1)
  local stack = fakeStack(3, 2)
  playUntilDone(driver, stack)

  assert(stack.clock == 6, "the swap was pressed on frame " .. (stack.clock - 1))
end

-- A frame the cursor cannot reach in time is a demo that will not do what it says, so it is said.
local function testASwapTheCursorCannotReachInTimeIsReported()
  local driver = DemoDriver({{row = 3, column = 5, frame = 2}}, 1)
  playUntilDone(driver, fakeStack(3, 1))

  assert(driver.problems[1] and driver.problems[1]:find("frame 2"), tostring(driver.problems[1]))
end

-- Swap held on two frames running would be read as two swaps, so back to back swaps get a release.
local function testTwoSwapsInOnePlaceAreSeparatedByARelease()
  local driver = DemoDriver({{row = 1, column = 1}, {row = 1, column = 1}}, 1)
  local inputs = playUntilDone(driver, fakeStack(1, 1))

  assert(inputs == KeyDataEncoding.swap .. KeyDataEncoding.idle .. KeyDataEncoding.swap, inputs)
end

local function testOnceEverySwapIsMadeTheDriverIdles()
  local driver = DemoDriver({{row = 1, column = 1}})
  local stack = fakeStack(1, 1)
  playUntilDone(driver, stack)

  assert(driver:getInput(stack) == KeyDataEncoding.idle)
end

-- DAS is the direction held down, which a walk of single steps never shows
local function testAPressIsHeldForAsManyFramesAsItSays()
  local driver = DemoDriver({{press = {"right"}, frames = 3}})
  local inputs = playUntilDone(driver, fakeStack(1, 1))

  assert(inputs == string.rep(KeyDataEncoding.right, 3), inputs)
end

-- a stealth is a swap pressed while the cursor is moving, both on the same frame
local function testTheButtonsOfAPressAreDownTogether()
  local driver = DemoDriver({{press = {"right", "swap"}}})
  local inputs = playUntilDone(driver, fakeStack(1, 1))
  local _, swap, _, _, _, right = unpack(KeyDataEncoding.base64decode[inputs])

  assert(#inputs == 1 and swap and right, inputs)
end

local function testAPressWithAFrameWaitsForThatFrame()
  local driver = DemoDriver({{press = {"left"}, frame = 4}})
  local inputs = playUntilDone(driver, fakeStack(1, 3))

  assert(inputs == string.rep(KeyDataEncoding.idle, 4) .. KeyDataEncoding.left, inputs)
end

-- a move straight after a press would be the hurried cursor the pace is there to stop
local function testAMoveAfterAPressWaitsThePace()
  local driver = DemoDriver({{press = {"raise"}, frames = 2}, {row = 1, column = 1}}, 4)
  local inputs = playUntilDone(driver, fakeStack(1, 1))

  local raise = KeyDataEncoding.base64encode[33]
  assert(inputs == raise .. raise .. string.rep(KeyDataEncoding.idle, 3) .. KeyDataEncoding.swap, inputs)
end

-- a stealth is two presses two frames apart, a trick no pace may slow down
local function testAPressIsNotHeldUpByThePace()
  local driver = DemoDriver({{press = {"swap"}, frame = 0}, {press = {"right", "swap"}, frame = 2}})
  local inputs = playUntilDone(driver, fakeStack(1, 1))

  assert(#inputs == 3, inputs)
end

-- a cursor already on its swap that was kept waiting by the pace is no fault of the cursor
local function testASwapThePaceHeldPastItsFrameBlamesThePace()
  local driver = DemoDriver({{row = 1, column = 1}, {row = 1, column = 1, frame = 2}}, 6)
  playUntilDone(driver, fakeStack(1, 1))

  local problem = tostring(driver.problems[1])
  assert(problem:find("pace") and not problem:find("cursor"), problem)
end

local function testAButtonThatIsNotOneIsAnError()
  local ok = pcall(function()
    return DemoDriver({{press = {"jump"}}})
  end)

  assert(not ok, "a press of jump was accepted")
end

testASwapUnderTheCursorIsPressedOnTheFirstFrame()
testAPressIsHeldForAsManyFramesAsItSays()
testTheButtonsOfAPressAreDownTogether()
testAPressWithAFrameWaitsForThatFrame()
testAButtonThatIsNotOneIsAnError()
testTheCursorIsWalkedToTheSwapOneCellAtATime()
testAPacedDemoWaitsThatManyFramesBetweenMoves()
testAPacedDemoWaitsThatManyFramesBetweenSwaps()
testADemoWithoutAPaceWaitsTheDefaultBetweenMoves()
testASwapWithAFrameWaitsForThatFrame()
testASwapTheCursorCannotReachInTimeIsReported()
testTwoSwapsInOnePlaceAreSeparatedByARelease()
testOnceEverySwapIsMadeTheDriverIdles()
testAMoveAfterAPressWaitsThePace()
testAPressIsNotHeldUpByThePace()
testASwapThePaceHeldPastItsFrameBlamesThePace()
