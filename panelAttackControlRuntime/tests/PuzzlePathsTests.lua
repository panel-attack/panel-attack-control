local puzzlePaths = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzlePaths")

local function testASetNameBecomesOnePathSegment()
  local slug = puzzlePaths.toSlug("Mission: Advanced!")

  assert(slug == "mission-advanced", slug)
end

-- "Classic Set 1" sits inside a category already called "Classic", and a path that repeated it
-- would read classic/classic-set-1.
local function testASetNamedAfterItsParentIsNotNamedTwice()
  local path = puzzlePaths.toSetPath({"Classic", "Classic Set 1"})

  assert(path == "classic/set-1", path)
end

local function testASetThatDoesNotRepeatItsParentKeepsItsWholeName()
  local path = puzzlePaths.toSetPath({"Missions", "Advanced Techniques"})

  assert(path == "missions/advanced-techniques", path)
end

-- The parent's name is matched literally, so punctuation in it is not read as pattern syntax.
local function testAParentWithPunctuationInItsNameIsStillTrimmedOff()
  local path = puzzlePaths.toSetPath({"Classic (v2)", "Classic (v2) Set 1"})

  assert(path == "classic-v2/set-1", path)
end

-- The numbering is per set, which is the whole point of it: inserting a puzzle into one set must not
-- renumber the puzzles of every set collected after it.
local function testEachSetNumbersItsOwnPuzzlesFromOne()
  local located = puzzlePaths.locate({
    {puzzle = "a", path = {"Classic", "Classic Set 1"}},
    {puzzle = "b", path = {"Missions", "Advanced"}},
    {puzzle = "c", path = {"Classic", "Classic Set 1"}},
  })

  assert(located[1].ordinal == 1 and located[3].ordinal == 2,
         "the classic set numbered them " .. located[1].ordinal .. " and " .. located[3].ordinal)
  assert(located[2].ordinal == 1 and located[2].setPath == "missions/advanced",
         "the mission set came out as " .. located[2].setPath .. " #" .. located[2].ordinal)
end

local function testTheOrderTheyWereCollectedInIsKept()
  local located = puzzlePaths.locate({
    {puzzle = "a", path = {"Classic"}},
    {puzzle = "b", path = {"Missions"}},
  })

  assert(located[1].puzzle == "a" and located[2].puzzle == "b", "they came back in a different order")
end

local function testAPuzzleIsFiledUnderItsSetByNumber()
  assert(puzzlePaths.getPuzzlePath("classic/set-1", 3) == "classic/set-1/03")
  assert(puzzlePaths.getPuzzlePath("classic/set-1", 12) == "classic/set-1/12")
end

testASetNameBecomesOnePathSegment()
testASetNamedAfterItsParentIsNotNamedTwice()
testASetThatDoesNotRepeatItsParentKeepsItsWholeName()
testAParentWithPunctuationInItsNameIsStillTrimmedOff()
testEachSetNumbersItsOwnPuzzlesFromOne()
testTheOrderTheyWereCollectedInIsKept()
testAPuzzleIsFiledUnderItsSetByNumber()
