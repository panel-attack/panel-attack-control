local PuzzleQueue = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleQueue")
local PuzzleSet = require("client.src.PuzzleSet")
local InputCompression = require("common.data.InputCompression")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local SCRATCH = "debuggerPuzzleQueueTests"
local MISSIONS_COPY = SCRATCH .. "/BuiltMissions.json"

-- one swap under the cursor matches three under the blocks and wins: a clear puzzle is won once its blocks draw past the
-- garbage buffer, so the two blocks clearing together reveal a row more than the buffer holds
local PUZZLE = {
  ["Puzzle Type"] = "clear",
  StartTiming = "Immediately",
  Moves = 0,
  Stop = 12,
  Shake = 0,
  Stack = "[====]\n[====]\n112100",
  PanelBuffer = "123456",
  GarbagePanelBuffer = "654321",
  CursorStartLeft = {Column = 3, Row = 1},
}

-- the inputs that win PUZZLE: a swap a few frames in, then nothing
---@param swapAt integer the frame the swap is pressed on
---@return string
local function winningSolution(swapAt)
  local inputs = {}
  for frame = 1, 30 do
    inputs[frame] = frame == swapAt and KeyDataEncoding.swap or KeyDataEncoding.idle
  end
  return InputCompression.compressInputTable(inputs)
end

---@return string directory on disk
local function scratchDirectory()
  love.filesystem.createDirectory(SCRATCH)
  return love.filesystem.getSaveDirectory() .. "/" .. SCRATCH
end

-- A scratch copy of BuiltMissions.json, on disk and readable by the game's loader
---@return string path on disk
---@return string text the original's text
local function missionsCopy()
  local text = assert(diskFiles.readFile(PuzzleQueue.getBuiltMissionsFile()))
  local path = scratchDirectory() .. "/BuiltMissions.json"
  assert(diskFiles.writeFile(path, text), "cannot write " .. path)

  return path, text
end

---@param setName string
---@return table? set
local function loadedSet(setName)
  for _, set in ipairs(PuzzleSet.loadFromFile(MISSIONS_COPY)) do
    if set.setName == setName then
      return set
    end
  end
  return nil
end

---@return string draftPath
---@param puzzle table? PUZZLE by default
local function queuedDraft(puzzle)
  return assert(PuzzleQueue.writeDraft({slug = "test", note = "", status = "draft", source = {frame = 1}, puzzle = puzzle or PUZZLE},
                                       scratchDirectory()))
end

-- PUZZLE with the keys a cut adds for a block on its way and moved drop columns
-- a puzzle cut on a game branch whose loader reads a key this one does not
local function puzzleWithAKeyFromAnotherBranch()
  local puzzle = {}
  for key, value in pairs(PUZZLE) do
    puzzle[key] = value
  end
  puzzle.KeyFromAnotherBranch = {1, 2, 3}
  return puzzle
end

local function testAFinishedDraftIsTheLastPuzzleOfItsSet()
  local path = missionsCopy()
  local bridgeCount = #loadedSet("bridge").puzzles

  local index, problem = PuzzleQueue.finish(queuedDraft(), "bridge", "Clear the block.", path)

  assert(index == bridgeCount + 1, tostring(index) .. " " .. tostring(problem))
  local set = loadedSet("bridge")
  local puzzle = set.puzzles[#set.puzzles]
  assert(#set.puzzles == bridgeCount + 1, #set.puzzles .. " puzzles")
  assert(puzzle.stack == "[====][====]112100" and puzzle.helpDescription == "Clear the block.", puzzle.stack)
  assert(puzzle.panelBuffer == "123456" and puzzle.garbageBuffer == "654321" and puzzle.stopTime == 12)
  assert(puzzle.cursorStartLeft.row == 1 and puzzle.cursorStartLeft.column == 3)
end

-- the file is formatted by hand; finishing a draft only inserts text into it
local function testFinishingLeavesTheRestOfTheFileAsItWas()
  local path, original = missionsCopy()
  PuzzleQueue.finish(queuedDraft(), "bridge", "Clear the block.", path)
  local updated = assert(diskFiles.readFile(path))

  local prefix = 0
  while original:sub(prefix + 1, prefix + 1) == updated:sub(prefix + 1, prefix + 1) do
    prefix = prefix + 1
  end
  local suffix = #original - prefix
  assert(updated:sub(-suffix) == original:sub(-suffix), "text after the inserted entry changed")
  assert(#updated > #original, "nothing was inserted")
end

local function testAFinishedDraftLeavesTheQueue()
  missionsCopy()
  local draft = queuedDraft()
  local listed = false
  for _, each in ipairs(PuzzleQueue.listDrafts(scratchDirectory())) do
    listed = listed or each.path == draft
  end

  PuzzleQueue.finish(draft, "bridge", "Clear the block.", scratchDirectory() .. "/BuiltMissions.json")

  assert(listed, "the draft was not listed")
  assert(not diskFiles.doesFileExist(draft), "the draft is still in the queue")
end

local function testASetThatIsNotThereIsMadeForThePuzzle()
  local path = missionsCopy()

  local index, problem = PuzzleQueue.finish(queuedDraft(), "brandNew", "Clear the block.", path, "A set made by a test")

  assert(index == 1, tostring(problem))
  local set = assert(loadedSet("brandNew"), "the new set does not load")
  assert(#set.puzzles == 1 and set.description == "A set made by a test")
end

local function testASolutionIsWrittenIntoThePuzzle()
  local path = missionsCopy()
  local index = PuzzleQueue.finish(queuedDraft(), "bridge", "Clear the block.", path)
  local solution = winningSolution(5)

  local saved, problem = PuzzleQueue.setSolution("bridge", index, solution, path)

  assert(saved, tostring(problem))
  assert(loadedSet("bridge").puzzles[index].solution == solution)
end

local function testASolutionReplacesTheOneThePuzzleHad()
  local path = missionsCopy()
  local index = PuzzleQueue.finish(queuedDraft(), "bridge", "Clear the block.", path)
  PuzzleQueue.setSolution("bridge", index, winningSolution(5), path)

  local saved, problem = PuzzleQueue.setSolution("bridge", index, winningSolution(9), path)

  assert(saved, tostring(problem))
  assert(loadedSet("bridge").puzzles[index].solution == winningSolution(9))
end

-- cpu/missions plays a Solution through a computer player, so one that does not solve the puzzle that way is not written
local function testASolutionThatDoesNotSolveThePuzzleIsNotWritten()
  local path = missionsCopy()
  local index = PuzzleQueue.finish(queuedDraft(), "bridge", "Clear the block.", path)
  local before = assert(diskFiles.readFile(path))

  local saved, problem = PuzzleQueue.setSolution("bridge", index, InputCompression.compressInputTable({KeyDataEncoding.idle}), path)

  assert(not saved and problem and string.find(problem, "not solve", 1, true), tostring(problem))
  assert(assert(diskFiles.readFile(path)) == before, "the file changed")
end

local function testSavingASolutionOfTheGamesOwnPuzzleSaysWhy()
  local source = {kind = "puzzle", puzzleFile = "puzzles/x.json", setPath = {"a"}, puzzleIndex = 1}
  local saved, problem = PuzzleQueue.saveSolution(source, "Q1A300")
  assert(not saved and problem and string.find(problem, "BuiltMissions", 1, true), tostring(problem))
end

-- this game's loader hides a whole set that has a key it does not read, so adding one is refused unless asked for
local function testAPuzzleWithKeysTheLoaderDoesNotReadIsRefused()
  local path, original = missionsCopy()
  local draft = queuedDraft(puzzleWithAKeyFromAnotherBranch())

  local index, problem = PuzzleQueue.finish(draft, "bridge", "Clear the block.", path)

  assert(index == nil and problem and string.find(problem, "KeyFromAnotherBranch", 1, true), tostring(problem))
  assert(assert(diskFiles.readFile(path)) == original, "the file changed")
  assert(diskFiles.doesFileExist(draft), "the draft left the queue")
end

local function testAPuzzleWithKeysTheLoaderDoesNotReadIsAddedWhenAskedFor()
  local path = missionsCopy()

  local index, problem, warnings = PuzzleQueue.finish(queuedDraft(puzzleWithAKeyFromAnotherBranch()), "bridge", "Clear the block.", path,
                                                      nil, true)

  assert(index, tostring(problem))
  assert(warnings and #warnings > 0, "the unread keys are not named")
end

local function testASolutionForAPuzzleThatIsNotThereIsNotWritten()
  local path, original = missionsCopy()

  local saved = PuzzleQueue.setSolution("bridge", 99, "Q1A300", path)

  assert(not saved and assert(diskFiles.readFile(path)) == original)
end

testAFinishedDraftIsTheLastPuzzleOfItsSet()
testFinishingLeavesTheRestOfTheFileAsItWas()
testAFinishedDraftLeavesTheQueue()
testASetThatIsNotThereIsMadeForThePuzzle()
testASolutionIsWrittenIntoThePuzzle()
testASolutionReplacesTheOneThePuzzleHad()
testASolutionForAPuzzleThatIsNotThereIsNotWritten()
testASolutionThatDoesNotSolveThePuzzleIsNotWritten()
testSavingASolutionOfTheGamesOwnPuzzleSaysWhy()
testAPuzzleWithKeysTheLoaderDoesNotReadIsRefused()
testAPuzzleWithKeysTheLoaderDoesNotReadIsAddedWhenAskedFor()
