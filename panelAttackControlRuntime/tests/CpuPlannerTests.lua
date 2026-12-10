local CpuPlanner = require("tools.panelAttackControlRuntime.scripts.session.CpuPlanner")

-- Builds a grid from rows written top to bottom the way the stack is drawn, so a test reads like
-- the board it describes. "." is empty space, "#" is garbage, any letter is a colour.
---@param rows string[]
---@param options table? cursorRow, cursorCol, topRow and a states list of {row, col, state}
---@return CpuGrid
local function gridOf(rows, options)
  options = options or {}
  local height = #rows
  local width = #rows[1]
  ---@type CpuGrid
  local grid = {
    width = width,
    height = height,
    topRow = options.topRow or height,
    cursorRow = options.cursorRow or 1,
    cursorCol = options.cursorCol or 1,
    swapsAllowed = true,
    rows = {},
  }

  for index = height, 1, -1 do
    local row = height - index + 1
    local cells = {}
    for col = 1, width do
      local char = string.sub(rows[index], col, col)
      local color = 0
      if char == "#" then
        color = 9
      elseif char ~= "." then
        color = string.byte(char) - 64
      end
      cells[col] = {color = color, state = "normal", isGarbage = char == "#" or nil}
    end
    grid.rows[row] = cells
  end

  for _, override in ipairs(options.states or {}) do
    grid.rows[override.row][override.col].state = override.state
  end

  return grid
end

-- Applies a planned swap sequence to the grid so a test can assert on what the plan achieves
-- rather than on the exact swaps it picked to get there
---@param grid CpuGrid
---@param swaps table[]
local function applySwaps(grid, swaps)
  for _, swap in ipairs(swaps) do
    local row = grid.rows[swap.row]
    row[swap.col], row[swap.col + 1] = row[swap.col + 1], row[swap.col]
  end
end

-- The length of the longest run of one colour anywhere in the row
---@param grid CpuGrid
---@param row integer
---@return integer
local function longestRunInRow(grid, row)
  local longest, run = 0, 0
  local previous = nil
  for col = 1, grid.width do
    local color = grid.rows[row][col].color
    if color ~= 0 and color == previous then
      run = run + 1
    else
      run = 1
    end
    previous = color
    longest = math.max(longest, run)
  end

  return longest
end

-- The length of the longest run of one colour anywhere in the column
---@param grid CpuGrid
---@param col integer
---@return integer
local function longestRunInColumn(grid, col)
  local longest, run = 0, 0
  local previous = nil
  for row = 1, grid.height do
    local color = grid.rows[row][col].color
    if color ~= 0 and color == previous then
      run = run + 1
    else
      run = 1
    end
    previous = color
    longest = math.max(longest, run)
  end

  return longest
end

-- Whether any column anywhere holds two of a colour on top of each other
---@param grid CpuGrid
---@return boolean
local function hasVerticalPair(grid)
  for col = 1, grid.width do
    if longestRunInColumn(grid, col) >= 2 then
      return true
    end
  end

  return false
end

local function testASwapThatCompletesAHorizontalThreeIsFound()
  local grid = gridOf({"ABAAB."})

  local swap = CpuPlanner.findMatchingSwap(grid)

  assert(swap ~= nil, "no immediate match found on a board that has one")
  assert(swap.row == 1 and swap.col == 1, "expected the swap at row 1 col 1, got " .. swap.row .. "," .. swap.col)
end

local function testASwapThatCompletesAVerticalThreeIsFound()
  local grid = gridOf({
    "ABCDEF",
    "ACBDEF",
    "BACDEF",
  })

  local swap = CpuPlanner.findMatchingSwap(grid)

  assert(swap ~= nil, "no immediate match found on a board that has a vertical one")
  assert(swap.row == 1 and swap.col == 1, "expected the swap at row 1 col 1, got " .. swap.row .. "," .. swap.col)
end

local function testAPanelThatIsNotSettledIsNeverSwapped()
  local grid = gridOf({"ABAAB."}, {states = {{row = 1, col = 2, state = "hovering"}}})

  assert(CpuPlanner.findMatchingSwap(grid) == nil, "planned a swap with a hovering panel")
end

local function testGarbageIsNeverSwapped()
  local grid = gridOf({"A#AAB."})

  assert(CpuPlanner.findMatchingSwap(grid) == nil, "planned a swap with a garbage panel")
end

local function testAPanelAboutToBeMatchedIsNotCountedOn()
  local grid = gridOf({"ABAAB."}, {states = {{row = 1, col = 4, state = "matched"}}})

  assert(CpuPlanner.findMatchingSwap(grid) == nil, "counted a matched panel towards a new match")
end

local function testAHoveringPanelAboveBlocksTheSwap()
  local grid = gridOf({
    "AAAAAA",
    "ABAAB.",
  }, {states = {{row = 2, col = 2, state = "hovering"}}})

  assert(CpuPlanner.canSwap(grid, 1, 1) == false, "swapped underneath a hovering panel")
end

local function testTwoEmptySpacesCannotBeSwapped()
  local grid = gridOf({"AB...."})

  assert(CpuPlanner.canSwap(grid, 1, 3) == false)
end

local function testASwapAtTheEdgeOfTheGridIsRefused()
  local grid = gridOf({"ABCDEF"})

  assert(CpuPlanner.canSwap(grid, 1, 6) == false, "the cursor cannot sit on the last column")
  assert(CpuPlanner.canSwap(grid, 1, 0) == false)
end

local function testARowTheCursorCannotReachIsNeverPlanned()
  local grid = gridOf({
    "ABAAB.",
    "CDEFCD",
  }, {topRow = 1})

  assert(CpuPlanner.findMatchingSwap(grid) == nil, "planned a swap in a row above the cursor limit")
end

local function testASetupGathersThreeOfAColourInOneRow()
  local grid = gridOf({"ABCADA"})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "setup", "expected a setup plan, got " .. tostring(plan.kind))
  assert(#plan.swaps > 0)
  applySwaps(grid, plan.swaps)
  assert(longestRunInRow(grid, 1) >= 3, "the setup did not end up with three of a colour side by side")
end

local function testEverySetupSwapStaysInsideTheGrid()
  -- both rows want to gather around a panel that has no room for a neighbour on one side of it
  for _, row in ipairs({"ABCDAA", "AABCDA"}) do
    local grid = gridOf({row})
    local plan = CpuPlanner.plan(grid)

    assert(plan.kind == "setup", row .. " has three of a colour but no setup was planned")
    for _, swap in ipairs(plan.swaps) do
      assert(swap.col >= 1 and swap.col + 1 <= 6, "swap at column " .. swap.col .. " reaches outside the grid")
    end
    applySwaps(grid, plan.swaps)
    assert(longestRunInRow(grid, 1) >= 3, row .. " did not end up with three of a colour side by side")
  end
end

local function testASetupIsFoundForASecondColourWhenTheFirstOneIsBlocked()
  -- the three A panels cannot be walked together across the hole, the three B panels can, and a
  -- board where a bot only ever considers one colour per row is a board it mostly stands still on
  local grid = gridOf({"AA.ABCBB"})

  local swaps = CpuPlanner.findSetupSwaps(grid)

  assert(#swaps > 0, "gave up on the row after the first colour in it could not be shuffled")
  applySwaps(grid, swaps)
  assert(longestRunInRow(grid, 1) >= 3, "the setup did not end up with three of a colour side by side")
end

local function testTheTripleThatTakesTheFewestSwapsIsTheOneChosen()
  -- the A panels are five columns apart, the C panels two: a bot that takes the first triple it
  -- sees spends four swaps where one would do
  local grid = gridOf({"ACCBCA.A"})

  local swaps = CpuPlanner.findSetupSwaps(grid)

  assert(#swaps == 1, "expected the one swap that finishes the C setup, got " .. #swaps)
end

local function testASetupIsNotPlannedAcrossEmptySpace()
  local grid = gridOf({"A.A..A"})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "idle", "planned to shuffle panels across empty space, got " .. tostring(plan.kind))
end

local function testAnImmediateMatchBeatsASetup()
  local grid = gridOf({
    "BCBDBE",
    "ABAAB.",
  })

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "match", "took the slow setup while a match was one swap away")
  assert(#plan.swaps == 1)
end

local function testNothingIsPlannedWhenNoColourAppearsThreeTimes()
  local grid = gridOf({"ABCDEF"})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "idle")
  assert(#plan.swaps == 0)
end

local function testTheLowestRowIsPreferredSoThePlanStaysStable()
  local grid = gridOf({
    "ABCADA",
    "ABCADA",
  })

  local plan = CpuPlanner.plan(grid)

  assert(plan.swaps[1].row == 1, "planned in the upper row while the same setup existed lower down")
end

local function testTheSamePlanComesOutOfTheSameGridTwice()
  local rows = {"ABCADA", "FEDABC"}
  local first = CpuPlanner.plan(gridOf(rows))
  local second = CpuPlanner.plan(gridOf(rows))

  assert(#first.swaps == #second.swaps)
  for index, swap in ipairs(first.swaps) do
    assert(swap.row == second.swaps[index].row and swap.col == second.swaps[index].col,
           "the planner is not deterministic, so the bot would talk itself out of its own plan")
  end
end

local function testEveryPlannedSwapRemembersTheColoursItExpectsToFind()
  for _, row in ipairs({"ABAAB.", "ABCADA"}) do
    local grid = gridOf({row})
    local plan = CpuPlanner.plan(grid)

    assert(#plan.swaps > 0, row .. " produced no plan to check")
    for _, swap in ipairs(plan.swaps) do
      assert(swap.leftColor == grid.rows[1][swap.col].color, "the plan expects a colour that is not there")
      assert(swap.rightColor == grid.rows[1][swap.col + 1].color, "the plan expects a colour that is not there")
      applySwaps(grid, {swap})
    end
  end
end

local function testASwapIsAbandonedOnceThePanelsHaveMoved()
  local grid = gridOf({"ABAAB."})
  local swap = CpuPlanner.plan(grid).swaps[1]

  assert(CpuPlanner.swapIsStillOn(grid, swap) == true)

  -- the stack rose or something fell while the cursor was travelling, so the row is not the row
  -- the plan was made from any more
  grid.rows[1][swap.col].color = 5

  assert(CpuPlanner.swapIsStillOn(grid, swap) == false, "pressed a swap whose panels had been replaced")
end

-- The shape an engine Stack presents: panels indexed [row][column] with row 1 at the bottom and
-- row 0 holding the row that is still rising into view
---@param rows string[] written top to bottom, as in gridOf
---@param options table? topRow, cursorRow, cursorCol
---@return table
local function stackOf(rows, options)
  options = options or {}
  local grid = gridOf(rows)
  local panels = {[0] = {}}
  for col = 1, grid.width do
    panels[0][col] = {color = 1, state = "dimmed"}
  end
  for row = 1, grid.height do
    panels[row] = grid.rows[row]
  end

  return {
    width = grid.width,
    height = grid.height,
    -- the engine keeps the cursor a row below the top of the stack, see Stack.top_cur_row
    top_cur_row = options.topRow or math.max(1, grid.height - 1),
    clock = options.clock or 40,
    cur_row = options.cursorRow or 3,
    cur_col = options.cursorCol or 2,
    panels = panels,
  }
end

local function testTheGridIsReadTheWayTheEngineIndexesIt()
  local grid = CpuPlanner.fromStack(stackOf({
    "CCCCCC",
    "AB....",
  }))

  assert(grid.width == 6)
  assert(grid.height == 2)
  assert(grid.rows[1][1].color == 1, "the bottom row of the stack has to be row 1 of the grid")
  assert(grid.rows[1][2].color == 2)
  assert(grid.rows[2][1].color == 3)
  assert(grid.rows[1][3].color == 0)
end

local function testTheRowStillRisingIntoViewIsNotPlayed()
  local stack = stackOf({"AB...."})
  -- row 0 is a whole row of one colour, which would look like a free match if it were counted
  local grid = CpuPlanner.fromStack(stack)

  assert(grid.rows[0] == nil, "the dimmed row below the stack is not in play and must not be planned with")
  assert(grid.height == 1)
end

local function testTheCursorAndItsLimitComeFromTheStack()
  local grid = CpuPlanner.fromStack(stackOf({"ABCDEF", "ABCDEF", "ABCDEF"}, {topRow = 2, cursorRow = 2, cursorCol = 4}))

  assert(grid.topRow == 2)
  assert(grid.cursorRow == 2)
  assert(grid.cursorCol == 4)
end

local function testNoSwapIsPlannedWhileTheGameIsRefusingThemAll()
  local stack = stackOf({"ABAAB."})
  stack.clock = 40
  stack.do_countdown = true

  local grid = CpuPlanner.fromStack(stack)

  assert(grid.swapsAllowed == false)
  assert(CpuPlanner.plan(grid).kind == "idle", "planned a swap during the countdown, when the game refuses every one")
end

local function testTheFirstFrameOfAMatchRefusesSwapsToo()
  local stack = stackOf({"ABAAB."})
  stack.clock = 1

  assert(CpuPlanner.fromStack(stack).swapsAllowed == false)
end

local function testSwapsAreAllowedOnceTheMatchIsUnderway()
  local stack = stackOf({"ABAAB."})
  stack.clock = 40

  local grid = CpuPlanner.fromStack(stack)

  assert(grid.swapsAllowed == true)
  assert(CpuPlanner.plan(grid).kind == "match")
end

local function testGarbageArrivesInTheGridAsGarbage()
  local stack = stackOf({"ABCDEF"})
  stack.panels[1][3].isGarbage = true

  assert(CpuPlanner.fromStack(stack).rows[1][3].isGarbage == true)
end

local function testATallColumnIsPushedIntoAShortNeighbour()
  local grid = gridOf({
    "A.....",
    "B.....",
    "CDEFGH",
  }, {topRow = 11})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "flatten", "expected a flattening plan, got " .. tostring(plan.kind))
  assert(plan.swaps[1].row == 3 and plan.swaps[1].col == 1,
         "expected the top panel of column 1 to be pushed sideways, got row " .. plan.swaps[1].row
         .. " col " .. plan.swaps[1].col)
end

local function testAColumnOneHigherThanItsNeighbourIsLeftAlone()
  -- levelling a single step is a swap that can be undone by the next one, and a bot that does it
  -- shuffles the same panel back and forth for the whole match
  local grid = gridOf({
    "AB....",
    "CDEFGH",
  }, {topRow = 11})

  assert(CpuPlanner.plan(grid).kind == "idle", "levelled a column that was only one panel higher")
end

local function testTheShorterSideOfThePairIsTheOneThatGrows()
  local grid = gridOf({
    ".....A",
    ".....B",
    "CDEFGH",
  }, {topRow = 11})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "flatten")
  assert(plan.swaps[1].row == 3 and plan.swaps[1].col == 5, "expected the swap left of the tall column")
end

local function testFlatteningWaitsUntilThereIsNoMatchToMake()
  local grid = gridOf({
    "A.....",
    "B.....",
    "ACAAGH",
  }, {topRow = 11})

  assert(CpuPlanner.plan(grid).kind == "match", "levelled the stack while a match was one swap away")
end

local function testAPanelIsWalkedAlongItsRowToFinishAVerticalPair()
  -- the two A panels stacked in column 1 can only be finished by a third A arriving along row 3,
  -- and the only other A on the board is four columns away in that row
  local grid = gridOf({
    "GHFEAB",
    "AGHBCD",
    "ABCDEF",
  }, {topRow = 11})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "column", "expected a vertical setup, got " .. tostring(plan.kind))
  applySwaps(grid, plan.swaps)
  assert(longestRunInColumn(grid, 1) >= 3, "the vertical setup did not end up with three of a colour in the column")
end

local function testAPanelIsWalkedAlongItsRowToFillAVerticalGap()
  -- column 1 holds A, something, A: the something is what has to be replaced, and the A that
  -- replaces it is two columns along the middle row
  local grid = gridOf({
    "ABCDEF",
    "GHACDE",
    "AFGHBC",
  }, {topRow = 11})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "column", "expected a vertical setup, got " .. tostring(plan.kind))
  applySwaps(grid, plan.swaps)
  assert(longestRunInColumn(grid, 1) >= 3, "the vertical setup did not end up with three of a colour in the column")
end

local function testAVerticalSetupIsNotWalkedAcrossEmptySpace()
  -- the third A cannot cross the hole in the middle row: swapping it into the hole drops it out of
  -- the row it is being walked along
  local grid = gridOf({
    "ABCDEF",
    "GH.CDA",
    "AFGHBC",
  }, {topRow = 11})

  assert(#CpuPlanner.findVerticalSetupSwaps(grid) == 0, "walked a panel across a hole to finish a column")
end

local function testTheCheaperOfAHorizontalAndAVerticalSetupIsTaken()
  -- row 1 needs three swaps to gather its three C panels, column 1 needs two to finish its B pair.
  -- A vertical finish is never one swap: one swap away from a vertical three is a match already.
  local grid = gridOf({
    "CDCEFC",
    "AHBEFG",
    "BGHACD",
    "BACDEF",
  }, {topRow = 11})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "column", "took the slower horizontal gather over a vertical finish")
  assert(#plan.swaps == 2, "expected two swaps, got " .. #plan.swaps)
  applySwaps(grid, plan.swaps)
  assert(longestRunInColumn(grid, 1) >= 3)
end

local function testTheCursorLimitAlsoBoundsAVerticalSetup()
  local grid = gridOf({
    "GHFEAB",
    "AGHBCD",
    "ABCDEF",
  }, {topRow = 2})

  assert(#CpuPlanner.findVerticalSetupSwaps(grid) == 0, "planned a swap in a row the cursor cannot reach")
end

local function testTwoOfAColourInNeighbouringRowsAreStackedIntoAColumn()
  -- no row has three of a colour and no column has two, so nothing can be gathered or finished.
  -- What the board does have is pairs of a colour lying in neighbouring rows, and stacking one of
  -- those into a single column is the move that makes a vertical match possible at all.
  local grid = gridOf({
    "CDEFAB",
    "BCDEFA",
    "ABCDEF",
  }, {topRow = 11})
  assert(hasVerticalPair(grid) == false, "the board was supposed to start with no vertical pair")

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "pair", "expected a pair building plan, got " .. tostring(plan.kind))
  assert(#plan.swaps == 1, "expected the cheapest pair to take one swap, got " .. #plan.swaps)
  applySwaps(grid, plan.swaps)
  assert(hasVerticalPair(grid), "the plan did not actually stack two of a colour into a column")
end

local function testAPairIsNotBuiltForAColourWithNoThirdPanelToFinishIt()
  -- every colour here appears at most twice, so stacking any two of them builds towards a match
  -- that can never be made, and the bot would spend the match shuffling panels for nothing
  local grid = gridOf({
    "ABCDEF",
    "GHABCD",
  }, {topRow = 11})

  assert(CpuPlanner.plan(grid).kind == "idle", "built a pair for a colour with no third panel to finish it")
end

local function testTheRealBoardTheBotUsedToStandStillOnProducesAMove()
  -- captured from a live match, at a moment the bot pressed nothing: no row holds three of a
  -- colour, no column holds two, and no two neighbouring columns differ in height by two, so every
  -- search the bot had came back empty
  local grid = gridOf({
    "....AD",
    "..CCEE",
    "ECEBAD",
    "AABDDC",
    "BDCAEE",
    "HAAACD",
  }, {topRow = 11, states = {{row = 1, col = 2, state = "matched"}, {row = 1, col = 3, state = "matched"},
                             {row = 1, col = 4, state = "matched"}}})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind ~= "idle", "still nothing to do on the board the bot was seen standing still on")
  assert(#plan.swaps > 0)
  assert(CpuPlanner.canSwap(grid, plan.swaps[1].row, plan.swaps[1].col), "planned a swap the game would refuse")
end

local function testAPairIsFinishedFromTheRowBelowItAsWellAsAbove()
  -- the A pair sits in rows 2 and 3 of column 1 and the only other A is in row 1, so the panel has
  -- to be walked along the row under the pair rather than over it
  local grid = gridOf({
    "AHGBCH",
    "ABCDEF",
    "BCADEF",
  }, {topRow = 11})

  local plan = CpuPlanner.plan(grid)

  assert(plan.kind == "column", "expected a vertical setup, got " .. tostring(plan.kind))
  assert(#plan.swaps == 2, "expected two swaps, got " .. #plan.swaps)
  applySwaps(grid, plan.swaps)
  assert(longestRunInColumn(grid, 1) >= 3, "the vertical setup did not finish the column")
end

local function testAPairIsNotBuiltWhereNoThirdPanelCouldEverReachIt()
  -- there are three A panels, so the colour is not the problem: the problem is that both rows that
  -- could finish the column are off the board, so stacking these two builds towards nothing
  local grid = gridOf({
    "ABCDEA",
    "BADCFE",
  }, {topRow = 11})

  assert(CpuPlanner.plan(grid).kind == "idle", "stacked a pair into a column nothing can finish")
end

-- A grid the size the engine actually uses, with a stack of the given height standing in it
---@param stackRows integer
---@return CpuGrid
local function twelveRowGridWithStack(stackRows)
  local rows = {}
  for _ = 1, 12 - stackRows do
    rows[#rows + 1] = "......"
  end
  for _ = 1, stackRows do
    rows[#rows + 1] = "ABCDEF"
  end

  return gridOf(rows, {topRow = 11})
end

local function testRaisingIsWantedWhileTheStackIsShort()
  assert(CpuPlanner.shouldRaise(twelveRowGridWithStack(2)) == true,
         "a bot that never raises on an empty board runs out of panels to play")
end

local function testRaisingIsStillWantedWithThreeRowsOfHeadroomLeft()
  -- the board the bot was seen standing still on was six rows tall on a twelve row grid: there was
  -- nothing to play and plenty of room, so pulling the next row up is the move
  assert(CpuPlanner.shouldRaise(twelveRowGridWithStack(9)) == true, "refused to raise with three rows to spare")
end

local function testRaisingStopsBeforeTheStackRunsOutOfRoom()
  -- garbage arrives several rows at a time, so the last couple of rows are not room to spend
  assert(CpuPlanner.shouldRaise(twelveRowGridWithStack(10)) == false, "raised a stack that is close to topping out")
end

local function testRaisingIsNotWantedWhenTheStackFillsTheGrid()
  assert(CpuPlanner.shouldRaise(twelveRowGridWithStack(12)) == false, "raised a stack that is already at the top")
end

local function testAnEmptyRowDoesNotCountTowardsTheStackHeight()
  local grid = gridOf({"......", "......", "ABCDEF"}, {topRow = 11})

  assert(CpuPlanner.getStackHeight(grid) == 1)
end

local function testTheCursorStepsOneCellTowardsTheTarget()
  assert(CpuPlanner.getCursorStep(1, 1, 4, 3) == "Up")
  assert(CpuPlanner.getCursorStep(4, 1, 1, 3) == "Down")
  assert(CpuPlanner.getCursorStep(2, 1, 2, 3) == "Right")
  assert(CpuPlanner.getCursorStep(2, 5, 2, 3) == "Left")
  assert(CpuPlanner.getCursorStep(2, 3, 2, 3) == nil)
end

testASwapThatCompletesAHorizontalThreeIsFound()
testASwapThatCompletesAVerticalThreeIsFound()
testAPanelThatIsNotSettledIsNeverSwapped()
testGarbageIsNeverSwapped()
testAPanelAboutToBeMatchedIsNotCountedOn()
testAHoveringPanelAboveBlocksTheSwap()
testTwoEmptySpacesCannotBeSwapped()
testASwapAtTheEdgeOfTheGridIsRefused()
testARowTheCursorCannotReachIsNeverPlanned()
testASetupGathersThreeOfAColourInOneRow()
testEverySetupSwapStaysInsideTheGrid()
testASetupIsFoundForASecondColourWhenTheFirstOneIsBlocked()
testTheTripleThatTakesTheFewestSwapsIsTheOneChosen()
testASetupIsNotPlannedAcrossEmptySpace()
testAnImmediateMatchBeatsASetup()
testNothingIsPlannedWhenNoColourAppearsThreeTimes()
testTheLowestRowIsPreferredSoThePlanStaysStable()
testTheSamePlanComesOutOfTheSameGridTwice()
testEveryPlannedSwapRemembersTheColoursItExpectsToFind()
testASwapIsAbandonedOnceThePanelsHaveMoved()
testTheGridIsReadTheWayTheEngineIndexesIt()
testTheRowStillRisingIntoViewIsNotPlayed()
testTheCursorAndItsLimitComeFromTheStack()
testNoSwapIsPlannedWhileTheGameIsRefusingThemAll()
testTheFirstFrameOfAMatchRefusesSwapsToo()
testSwapsAreAllowedOnceTheMatchIsUnderway()
testGarbageArrivesInTheGridAsGarbage()
testTwoOfAColourInNeighbouringRowsAreStackedIntoAColumn()
testAPairIsNotBuiltForAColourWithNoThirdPanelToFinishIt()
testAPairIsFinishedFromTheRowBelowItAsWellAsAbove()
testAPairIsNotBuiltWhereNoThirdPanelCouldEverReachIt()
testTheRealBoardTheBotUsedToStandStillOnProducesAMove()
testAPanelIsWalkedAlongItsRowToFinishAVerticalPair()
testAPanelIsWalkedAlongItsRowToFillAVerticalGap()
testAVerticalSetupIsNotWalkedAcrossEmptySpace()
testTheCheaperOfAHorizontalAndAVerticalSetupIsTaken()
testTheCursorLimitAlsoBoundsAVerticalSetup()
testATallColumnIsPushedIntoAShortNeighbour()
testAColumnOneHigherThanItsNeighbourIsLeftAlone()
testTheShorterSideOfThePairIsTheOneThatGrows()
testFlatteningWaitsUntilThereIsNoMatchToMake()
testRaisingIsWantedWhileTheStackIsShort()
testRaisingIsStillWantedWithThreeRowsOfHeadroomLeft()
testRaisingStopsBeforeTheStackRunsOutOfRoom()
testRaisingIsNotWantedWhenTheStackFillsTheGrid()
testAnEmptyRowDoesNotCountTowardsTheStackHeight()
testTheCursorStepsOneCellTowardsTheTarget()
