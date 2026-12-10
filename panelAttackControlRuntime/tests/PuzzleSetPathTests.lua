local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")

-- A set tree written as nested names, which is all this function looks at.
---@param name string
---@param children table[]?
---@return table set
local function setNamed(name, children)
  return {setName = name, puzzleSets = children or {}}
end

local function testASetAtTheTopIsFoundByItsIndex()
  local root = setNamed("root", {setNamed("easy"), setNamed("mission"), setNamed("hard")})

  local indices = puzzleSetPath.findSetIndices(root, "mission")

  assert(indices ~= nil, "the mission set was not found")
  assert(#indices == 1 and indices[1] == 2, "found it at " .. table.concat(indices, ","))
end

-- The mission set of the game's own puzzle file is not a child of the root, so a search that only
-- looked one level down would open whatever set happened to sit at that index instead.
local function testASetTwoLevelsDownIsFoundByTheWholePath()
  local root = setNamed("root", {
    setNamed("easy", {setNamed("basics")}),
    setNamed("tiers", {setNamed("beginner"), setNamed("mission")}),
  })

  local indices = puzzleSetPath.findSetIndices(root, "mission")

  assert(indices ~= nil, "the nested mission set was not found")
  assert(#indices == 2 and indices[1] == 2 and indices[2] == 2,
         "found it at " .. table.concat(indices, ","))
end

local function testANameThatIsNotThereIsRefusedRatherThanGuessedAt()
  local root = setNamed("root", {setNamed("easy", {setNamed("basics")})})

  assert(puzzleSetPath.findSetIndices(root, "mission") == nil)
end

local function testASetWithNoChildrenAtAllIsNotAnError()
  assert(puzzleSetPath.findSetIndices({setName = "root"}, "mission") == nil)
end

-- The path handed back must not be the same table the search is still walking with, or every
-- returned path would carry the indices of whatever was searched after it.
local function testTheReturnedPathIsNotDisturbedByTheRestOfTheSearch()
  local root = setNamed("root", {
    setNamed("first", {setNamed("mission")}),
    setNamed("second", {setNamed("other"), setNamed("another")}),
  })

  local indices = puzzleSetPath.findSetIndices(root, "mission")

  assert(#indices == 2 and indices[1] == 1 and indices[2] == 1,
         "the path came back as " .. table.concat(indices, ","))
end

-- Two sets can share a name. The answer is the first in depth first order, so a match under an
-- earlier sibling beats one sitting directly under a later sibling. Pinned because either answer
-- would be defensible and the one that matters is that it is the same one every run.
local function testTheFirstMatchInDepthFirstOrderWins()
  local root = setNamed("root", {
    setNamed("tiers", {setNamed("deep", {setNamed("mission")})}),
    setNamed("mission"),
  })

  local indices = puzzleSetPath.findSetIndices(root, "mission")

  assert(#indices == 3 and indices[1] == 1,
         "expected the match under the earlier sibling, got " .. table.concat(indices, ","))
end

testASetAtTheTopIsFoundByItsIndex()
testASetTwoLevelsDownIsFoundByTheWholePath()
testANameThatIsNotThereIsRefusedRatherThanGuessedAt()
testASetWithNoChildrenAtAllIsNotAnError()
testTheReturnedPathIsNotDisturbedByTheRestOfTheSearch()
testTheFirstMatchInDepthFirstOrderWins()
