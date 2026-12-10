local garbageStill = require("tools.panelAttackControlRuntime.scripts.glossary.garbageStill")

local function testANarrowBlockSitsInTheBottomLeftCorner()
  assert(garbageStill.buildStackString(3, 1) == "[=]000", garbageStill.buildStackString(3, 1))
end

local function testAThickBlockIsOnePieceAcrossItsRows()
  assert(garbageStill.buildStackString(6, 2) == "[==========]", garbageStill.buildStackString(6, 2))
end

-- the block's cells and nothing else: no wall, no cursor, no empty row above it
local function testTheStillIsCroppedToTheBlocksCells()
  local x, y, width, height = garbageStill.getBlockBox({scale = 3, panelX = 4, panelY = 4, displacement = 0}, 6, 2)

  assert(x == 12, x)
  assert(y == (4 + 9 * 16) * 3, y)
  assert(width == 6 * 16 * 3, width)
  assert(height == 2 * 16 * 3, height)
end

local function testABoardRaisedPartWayMovesTheBlockWithIt()
  local _, y = garbageStill.getBlockBox({scale = 2, panelX = 4, panelY = 4, displacement = 5}, 3, 1)

  assert(y == (4 + 10 * 16 + 5) * 2, y)
end

local function testTheStillsAreTheGuidesBlockSizes()
  local names = {}
  for _, size in ipairs(garbageStill.SIZES) do
    names[#names + 1] = garbageStill.getStillName(size[1], size[2])
  end
  assert(table.concat(names, ",") == "3x1,4x1,5x1,6x1,6x2,6x3,6x4", table.concat(names, ","))
end

-- the site checkout's path goes to the shell, and a quote in it must not end the argument early
local function testAPathIsQuotedForTheShellWithItsOwnQuotesEscaped()
  local quoted = garbageStill.quoteForShell("/a b/it's")

  assert(quoted == [['/a b/it'\''s']], quoted)
end

testANarrowBlockSitsInTheBottomLeftCorner()
testAThickBlockIsOnePieceAcrossItsRows()
testTheStillIsCroppedToTheBlocksCells()
testABoardRaisedPartWayMovesTheBlockWithIt()
testTheStillsAreTheGuidesBlockSizes()
testAPathIsQuotedForTheShellWithItsOwnQuotesEscaped()
