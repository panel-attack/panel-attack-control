local glossaryData = require("tools.panelAttackControlRuntime.scripts.glossary.glossaryData")

local function testAGlossarysEntriesAreItsTermsCarryingTheirCategory()
  local entries = glossaryData.collectEntries({categories = {{name = "Mechanics", terms = {{id = "chain"}, {id = "combo"}}}}})

  assert(#entries == 2 and entries[1].id == "chain" and entries[2].id == "combo")
  assert(entries[1].category == "Mechanics", entries[1].category)
end

local function testHowToPlaysEntriesAreItsLessonsSteps()
  local entries = glossaryData.collectEntries({lessons = {{name = "The Basics", steps = {{id = "moving"}}},
                                                     {name = "VS Mode", steps = {{id = "vs"}}}}})

  assert(#entries == 2 and entries[1].id == "moving" and entries[2].id == "vs")
  assert(entries[2].category == "VS Mode", entries[2].category)
end

-- How to Play's step ids are some of them glossary ids too, so its boards are a file of its own
local function testEachPageHasItsOwnPuzzleFile()
  assert(glossaryData.getPage("glossary").puzzles == "guide/glossary-puzzles.json")
  assert(glossaryData.getPage("howToPlay").entries == "guide/howToPlay.js")
  assert(glossaryData.getPage("howToPlay").puzzles == "guide/howToPlay-puzzles.json")
end

-- the guide's lessons show the examples of the image guides they were written from
local function testTheLessonsHaveAPageOfTheirOwn()
  assert(glossaryData.getPage("lessons").entries == "guide/lessons.js")
  assert(glossaryData.getPage("lessons").puzzles == "guide/lessons-puzzles.json")
end

local function testThePageIsTheGlossaryWhenNoneIsNamed()
  assert(glossaryData.getPage(nil).name == "glossary")
end

local function testAPageThatDoesNotExistIsAnError()
  assert(not pcall(glossaryData.getPage, "tutorial"))
end

testAGlossarysEntriesAreItsTermsCarryingTheirCategory()
testHowToPlaysEntriesAreItsLessonsSteps()
testEachPageHasItsOwnPuzzleFile()
testThePageIsTheGlossaryWhenNoneIsNamed()
testAPageThatDoesNotExistIsAnError()
testTheLessonsHaveAPageOfTheirOwn()
