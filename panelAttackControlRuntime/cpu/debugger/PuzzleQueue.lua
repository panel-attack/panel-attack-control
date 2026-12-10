-- The puzzle queue an agent works through with a reviewer: drafts land in useCases/queue/, finished puzzles go
-- into a set of the game checkout's client/tests/StateBasedCPUMissions/BuiltMissions.json, and the reviewer's
-- recorded run is saved as a puzzle's Solution.
-- BuiltMissions.json is formatted by hand, so it is edited as text: an entry is inserted where it goes and the
-- result is loaded with the game's puzzle loader before it replaces the file.
local PuzzleSet = require("client.src.PuzzleSet")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local Puzzle = require("common.engine.Puzzle")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local json = require("common.lib.dkjson")
local logger = require("common.lib.logger")

local PuzzleQueue = {}

-- paths in LÖVE's filesystem, where the runtime is mounted; written through io at their real directory
PuzzleQueue.QUEUE_DIR = "tools/panelAttackControlRuntime/cpu/useCases/queue"
PuzzleQueue.BUILT_MISSIONS = cpuRun.BUILT_MISSIONS
-- where a file about to be written is loaded with the game's loader first, in the save directory
PuzzleQueue.CHECK_FILE = "debuggerPuzzleQueueCheck.json"
PuzzleQueue.README = "A puzzle cut in the CPU debugger. Agree the puzzle and its set with the reviewer, then "
  .. "PuzzleQueue.finish(path, set, help description) puts it in client/tests/StateBasedCPUMissions/BuiltMissions.json and removes this file; "
  .. "see 'Working the queue' in debugger/DESIGN.md."

-- the order an entry's keys are written in, as the file's own entries read
local ENTRY_KEYS = {"Puzzle Type", "StartTiming", "Moves", "Stop", "Shake", "Stack", "PanelBuffer", "GarbagePanelBuffer",
                    "CursorStartLeft", "GarbageDropColumns", "AttackPattern", "StartClockReference", "OutgoingGarbage",
                    "IncomingGarbage", "Solution",
                    "Help Description"}
local DRAFT_KEYS = {"Version", "readme", "createdAt", "note", "status", "category", "source", "puzzle", "incoming", "warnings",
                    "kind", "itemId", "title", "frame", "clock", "track", "trackName", "seat", "seed", "difficulty", "stage",
                    "mode", "puzzleFile", "setPath", "puzzleIndex", "series", "gameIndex", "replayPath"}
for _, key in ipairs(ENTRY_KEYS) do
  DRAFT_KEYS[#DRAFT_KEYS + 1] = key
end
local ATTACK_KEYS = {"delayBeforeStart", "delayBeforeRepeat", "attackPatterns", "stagedGarbage", "garbageInTransit", "chain",
                     "chainEndTime", "width", "height", "isChain", "isMetal", "finalized", "finalizedClock", "frameEarned",
                     "linkTimes", "startTime", "metal", "Column", "Row"}

-- A LÖVE path as a path on disk, for io to write; nil when the file is not on disk
---@param lovePath string
---@return string?
function PuzzleQueue.findRealPath(lovePath)
  local directory = love.filesystem.getRealDirectory(lovePath)
  if not directory then
    return nil
  end
  for _, relative in ipairs({lovePath, (lovePath:gsub("^tools/", "")), (lovePath:gsub("^tools/panelAttackControlRuntime/", ""))}) do
    local path = directory .. "/" .. relative
    local handle = io.open(path, "r")
    if handle then
      handle:close()
      return path
    end
  end

  return nil
end

-- BuiltMissions.json on disk
---@return string
function PuzzleQueue.getBuiltMissionsFile()
  return assert(PuzzleQueue.findRealPath(PuzzleQueue.BUILT_MISSIONS), "cannot find " .. PuzzleQueue.BUILT_MISSIONS .. " on disk")
end

-- The queue folder on disk, in the runtime's useCases folder
---@return string
function PuzzleQueue.queueDirectory()
  local useCases = PuzzleQueue.QUEUE_DIR:gsub("/[^/]+$", "")
  return assert(PuzzleQueue.findRealPath(useCases), "cannot find " .. useCases .. " on disk") .. "/queue"
end

---@param path string
---@return string? text
local function readFile(path)
  local handle = io.open(path, "r")
  if not handle then
    return nil
  end
  local text = handle:read("*a")
  handle:close()

  return text
end

---@param path string
---@param text string
---@return boolean written
local function writeFile(path, text)
  local handle = io.open(path, "w")
  if not handle then
    return false
  end
  handle:write(text)
  handle:close()

  return true
end

---@param path string
---@return boolean
local function exists(path)
  local handle = io.open(path, "r")
  if handle then
    handle:close()
  end

  return handle ~= nil
end

---@param path string
---@return string
local function quote(path)
  return "'" .. path:gsub("'", "'\\''") .. "'"
end

-- Writes a draft as <yyyymmdd-hhmmss>-<slug>.json in the queue folder
---@param draft table PuzzleDraft
---@param directory string? the folder on disk, the queue folder by default
---@return string? path nil when it could not be written
function PuzzleQueue.writeDraft(draft, directory)
  directory = directory or PuzzleQueue.queueDirectory()
  if not exists(directory) then
    os.execute("mkdir -p " .. quote(directory))
  end
  local stem = directory .. "/" .. os.date("%Y%m%d-%H%M%S") .. "-" .. (draft.slug or "cut")
  local path = stem .. ".json"
  local copy = 2
  while exists(path) do
    path = stem .. "-" .. copy .. ".json"
    copy = copy + 1
  end
  draft.readme = PuzzleQueue.README
  local text = json.encode(draft, {indent = true, keyorder = DRAFT_KEYS})
  if not writeFile(path, text .. "\n") then
    logger.warn("cannot write the puzzle draft " .. path)
    return nil
  end

  return path
end

-- A draft file read back
---@param path string
---@return table? draft
function PuzzleQueue.readDraft(path)
  local text = readFile(path)
  local draft = text and json.decode(text)

  return type(draft) == "table" and draft or nil
end

-- Every draft in the queue folder, oldest first
---@param directory string? the folder on disk, the queue folder by default
---@return {path: string, draft: table}[]
function PuzzleQueue.listDrafts(directory)
  directory = directory or PuzzleQueue.queueDirectory()
  local drafts = {}
  local listing = io.popen("ls -1 " .. quote(directory) .. " 2>/dev/null")
  if not listing then
    return drafts
  end
  local names = {}
  for name in listing:lines() do
    if name:match("%.json$") then
      names[#names + 1] = name
    end
  end
  listing:close()
  table.sort(names)
  for _, name in ipairs(names) do
    local draft = PuzzleQueue.readDraft(directory .. "/" .. name)
    if draft then
      drafts[#drafts + 1] = {path = directory .. "/" .. name, draft = draft}
    end
  end

  return drafts
end

-- The text as JSON tokens: where a string starting at i ends
---@param text string
---@param i integer the opening quote
---@return integer close the closing quote
local function findStringEnd(text, i)
  local j = i + 1
  while true do
    local c = text:sub(j, j)
    if c == "\\" then
      j = j + 2
    elseif c == "\"" then
      return j
    elseif c == "" then
      error("unterminated string at " .. i)
    else
      j = j + 1
    end
  end
end

-- Where the bracket opening at i closes
---@param text string
---@param i integer an opening [ or {
---@return integer
local function findClosing(text, i)
  local depth, j = 0, i
  while j <= #text do
    local c = text:sub(j, j)
    if c == "\"" then
      j = findStringEnd(text, j)
    elseif c == "[" or c == "{" then
      depth = depth + 1
    elseif c == "]" or c == "}" then
      depth = depth - 1
      if depth == 0 then
        return j
      end
    end
    j = j + 1
  end
  error("unclosed bracket at " .. i)
end

---@param text string
---@param i integer
---@return integer the next character that is not white space
local function skipSpace(text, i)
  return text:find("[^%s]", i) or #text + 1
end

-- Where a value starting at i ends
---@param text string
---@param i integer
---@return integer
local function findValueEnd(text, i)
  local c = text:sub(i, i)
  if c == "\"" then
    return findStringEnd(text, i)
  elseif c == "[" or c == "{" then
    return findClosing(text, i)
  end

  return (text:find("[,%]}%s]", i) or #text + 1) - 1
end

-- The members of the object opening at i: key, where its key starts, where its value starts and ends
---@param text string
---@param i integer an opening {
---@return {key: string, keyAt: integer, from: integer, to: integer}[]
local function listMembers(text, i)
  local found = {}
  local close = findClosing(text, i)
  local j = skipSpace(text, i + 1)
  while j < close do
    local keyEnd = findStringEnd(text, j)
    local key = json.decode(text:sub(j, keyEnd))
    local from = skipSpace(text, skipSpace(text, keyEnd + 1) + 1)
    local to = findValueEnd(text, from)
    found[#found + 1] = {key = key, keyAt = j, from = from, to = to}
    j = skipSpace(text, to + 1)
    if text:sub(j, j) == "," then
      j = skipSpace(text, j + 1)
    end
  end

  return found
end

---@param text string
---@param i integer an opening {
---@param key string
---@return {key: string, keyAt: integer, from: integer, to: integer}?
local function findMember(text, i, key)
  for _, each in ipairs(listMembers(text, i)) do
    if each.key == key then
      return each
    end
  end

  return nil
end

-- The elements of the array opening at i, as {from, to}
---@param text string
---@param i integer an opening [
---@return {from: integer, to: integer}[]
local function listElements(text, i)
  local found = {}
  local close = findClosing(text, i)
  local j = skipSpace(text, i + 1)
  while j < close do
    local to = findValueEnd(text, j)
    found[#found + 1] = {from = j, to = to}
    j = skipSpace(text, to + 1)
    if text:sub(j, j) == "," then
      j = skipSpace(text, j + 1)
    end
  end

  return found
end

-- The white space a line starts with, for the line holding position i
---@param text string
---@param i integer
---@return string
local function getIndentAt(text, i)
  local lineStart = i
  while lineStart > 1 and text:sub(lineStart - 1, lineStart - 1) ~= "\n" do
    lineStart = lineStart - 1
  end

  return text:sub(lineStart, i - 1):match("^%s*")
end

-- The object of the set named setName, searched through nested sets too
---@param text string
---@param setName string
---@return integer? at its opening {
local function findSet(text, setName)
  local function search(arrayAt)
    for _, element in ipairs(listElements(text, arrayAt)) do
      local name = findMember(text, element.from, "Set Name")
      if name and json.decode(text:sub(name.from, name.to)) == setName then
        return element.from
      end
      local nested = findMember(text, element.from, "Puzzle Sets")
      local found = nested and search(nested.from)
      if found then
        return found
      end
    end
    return nil
  end
  local root = text:find("{", 1, true)
  local sets = root and findMember(text, root, "Puzzle Sets")

  return sets and search(sets.from) or nil
end

---@param value any
---@return string
local function encodeJson(value)
  return json.encode(value, {keyorder = ATTACK_KEYS})
end

-- The entry as the file's entries read: one key to a line, the cursor spread over its own lines
---@param entry table Version 3 puzzle keys
---@param indent string the indentation of the entry's braces
---@return string
function PuzzleQueue.formatEntry(entry, indent)
  local inner = indent .. "  "
  local lines = {}
  for _, key in ipairs(ENTRY_KEYS) do
    local value = entry[key]
    if value ~= nil then
      local text
      if key == "CursorStartLeft" then
        text = string.format("{\n%s  \"Column\": %d,\n%s  \"Row\": %d\n%s}", inner, value.Column, inner, value.Row, inner)
      else
        text = encodeJson(value)
      end
      lines[#lines + 1] = inner .. encodeJson(key) .. ": " .. text
    end
  end
  -- keys from another game branch's puzzles, kept so a puzzle added with --allowUnread still has them
  local known = {}
  for _, key in ipairs(ENTRY_KEYS) do
    known[key] = true
  end
  local others = {}
  for key in pairs(entry) do
    if not known[key] then
      others[#others + 1] = key
    end
  end
  table.sort(others)
  for _, key in ipairs(others) do
    lines[#lines + 1] = inner .. encodeJson(key) .. ": " .. encodeJson(entry[key])
  end

  return "{\n" .. table.concat(lines, ",\n") .. "\n" .. indent .. "}"
end

-- The text with the entry added to the end of the set, and its index in the set
---@param text string
---@param entry table
---@param setName string
---@param setDescription string? for a set that is new
---@return string text
---@return integer index
function PuzzleQueue.insertEntry(text, entry, setName, setDescription)
  local setAt = findSet(text, setName)
  if setAt then
    local puzzles = assert(findMember(text, setAt, "Puzzles"), "set " .. setName .. " has no Puzzles")
    local list = listElements(text, puzzles.from)
    if #list > 0 then
      local last = list[#list]
      local indent = getIndentAt(text, last.from)
      return text:sub(1, last.to) .. ",\n" .. indent .. PuzzleQueue.formatEntry(entry, indent) .. text:sub(last.to + 1), #list + 1
    end
    local indent = getIndentAt(text, puzzles.keyAt) .. "  "
    return text:sub(1, puzzles.from) .. "\n" .. indent .. PuzzleQueue.formatEntry(entry, indent) .. "\n"
      .. getIndentAt(text, puzzles.keyAt) .. text:sub(puzzles.to), 1
  end

  local root = assert(text:find("{", 1, true), "not a puzzle file")
  local sets = assert(findMember(text, root, "Puzzle Sets"), "the file has no Puzzle Sets")
  local list = listElements(text, sets.from)
  local last = list[#list]
  local indent = last and getIndentAt(text, last.from) or (getIndentAt(text, sets.keyAt) .. "  ")
  local setText = "{\n" .. indent .. "  \"Set Name\": " .. encodeJson(setName) .. ",\n"
    .. indent .. "  \"Description\": " .. encodeJson(setDescription or "") .. ",\n"
    .. indent .. "  \"Puzzles\": [\n" .. indent .. "    " .. PuzzleQueue.formatEntry(entry, indent .. "    ") .. "\n"
    .. indent .. "  ]\n" .. indent .. "}"
  if last then
    return text:sub(1, last.to) .. ",\n" .. indent .. setText .. text:sub(last.to + 1), 1
  end

  return text:sub(1, sets.from) .. "\n" .. indent .. setText .. "\n" .. text:sub(sets.to), 1
end

-- The text with the puzzle at index of the set given solution as its Solution
---@param text string
---@param setName string
---@param index integer the puzzle's place in the set in the file
---@param solution string
---@return string? text nil when the set or the puzzle is not there
function PuzzleQueue.insertSolution(text, setName, index, solution)
  local setAt = findSet(text, setName)
  local puzzles = setAt and findMember(text, setAt, "Puzzles")
  local entry = puzzles and listElements(text, puzzles.from)[index]
  if not entry then
    return nil
  end
  local value = encodeJson(solution)
  local existing = findMember(text, entry.from, "Solution")
  if existing then
    return text:sub(1, existing.from - 1) .. value .. text:sub(existing.to + 1)
  end
  local help = findMember(text, entry.from, "Help Description")
  if help then
    return text:sub(1, help.keyAt - 1) .. "\"Solution\": " .. value .. ",\n" .. getIndentAt(text, help.keyAt) .. text:sub(help.keyAt)
  end
  local list = listMembers(text, entry.from)
  local last = assert(list[#list], "the puzzle has no keys")

  return text:sub(1, last.to) .. ",\n" .. getIndentAt(text, last.keyAt) .. "\"Solution\": " .. value .. text:sub(last.to + 1)
end

-- Puzzle keys the game this runs in does not read, which make its loader hide the whole set
---@param data table decoded puzzle file
---@return table<string, boolean>
local function findUnreadKeys(data)
  local unread = {}
  local function walk(sets)
    for _, set in ipairs(sets or {}) do
      for _, puzzle in ipairs(set.Puzzles or {}) do
        for key in pairs(puzzle) do
          if not Puzzle.isValidPuzzleProperty(key) then
            unread[key] = true
          end
        end
      end
      walk(set["Puzzle Sets"])
    end
  end
  walk(data["Puzzle Sets"])

  return unread
end

---@param data table
---@param unread table<string, boolean>
local function dropKeys(data, unread)
  local function walk(sets)
    for _, set in ipairs(sets or {}) do
      for _, puzzle in ipairs(set.Puzzles or {}) do
        for key in pairs(unread) do
          puzzle[key] = nil
        end
      end
      walk(set["Puzzle Sets"])
    end
  end
  walk(data["Puzzle Sets"])
end

---@param sets table[] loaded PuzzleSets
---@param setName string
---@return table?
local function findLoadedSet(sets, setName)
  for _, set in ipairs(sets) do
    if set.setName == setName then
      return set
    end
    local found = findLoadedSet(set.puzzleSets, setName)
    if found then
      return found
    end
  end

  return nil
end

-- Loads text with the game's puzzle loader and returns the puzzle at index of the set; keys this game does not read
-- are left out for the check, since its loader hides a set that has any, and named in the warnings
---@param text string
---@param setName string
---@param index integer
---@return table? puzzle
---@return string? problem
---@return string[] warnings
function PuzzleQueue.loadChecked(text, setName, index)
  local data = json.decode(text)
  if type(data) ~= "table" then
    return nil, "the file is no longer JSON", {}
  end
  local warnings = {}
  local unread = findUnreadKeys(data)
  if next(unread) then
    local names = {}
    for key in pairs(unread) do
      names[#names + 1] = key
    end
    table.sort(names)
    warnings[#warnings + 1] = "this game's loader does not read " .. table.concat(names, ", ") .. "; checked without them"
    dropKeys(data, unread)
    text = json.encode(data, {indent = true})
  end
  love.filesystem.write(PuzzleQueue.CHECK_FILE, text)
  local set = findLoadedSet(PuzzleSet.loadFromFile(PuzzleQueue.CHECK_FILE), setName)
  love.filesystem.remove(PuzzleQueue.CHECK_FILE)
  if not set then
    return nil, "the game's loader does not load set " .. setName, warnings
  end
  for _, puzzle in ipairs(set.puzzles) do
    if puzzle.fileIndex == index then
      return puzzle, nil, warnings
    end
  end

  return nil, "the game's loader hides puzzle " .. index .. " of set " .. setName, warnings
end

-- The keys of one entry this game's loader does not read, sorted
---@param entry table Version 3 puzzle keys
---@return string[]
local function listUnreadEntryKeys(entry)
  local names = {}
  for key in pairs(entry) do
    if not Puzzle.isValidPuzzleProperty(key) then
      names[#names + 1] = key
    end
  end
  table.sort(names)

  return names
end

-- The puzzle as a file of this version writes it: a version 4 file lists goals where a version 3 one names a type
---@param puzzle table Version 3 puzzle keys
---@param text string the file's text
---@return table
local function toFileVersion(puzzle, text)
  local version = tonumber(string.match(text, '"Version"%s*:%s*(%d+)'))
  local puzzleType = puzzle["Puzzle Type"]
  if not version or version < 4 or type(puzzleType) ~= "string" then
    return puzzle
  end
  local written = {}
  for key, value in pairs(puzzle) do
    written[key] = value
  end
  written["Puzzle Type"] = {}
  for i, goal in ipairs(Puzzle.goalsOfLegacyType(string.lower(puzzleType))) do
    written["Puzzle Type"][i] = Puzzle.goalToFile(goal)
  end

  return written
end

-- Adds a puzzle to the named set of BuiltMissions.json, creating the set when it is new. A puzzle with a key this
-- game's loader does not read is refused unless allowUnread, since that loader then hides the whole set.
---@param puzzle table Version 3 puzzle keys
---@param setName string
---@param file string? the puzzle file on disk, BuiltMissions.json by default
---@param setDescription string? for a set that is new
---@param allowUnread boolean? add it even though this game will hide the set
---@return integer? index the puzzle's index in its set in the file, nil when it was not added
---@return string? problem why it was not added
---@return string[]? warnings
function PuzzleQueue.appendToSet(puzzle, setName, file, setDescription, allowUnread)
  local unread = listUnreadEntryKeys(puzzle)
  if #unread > 0 and not allowUnread then
    return nil, "this game's loader does not read " .. table.concat(unread, ", ") .. " and would hide all of set " .. setName
      .. " (Missions > CPU and cpu/missions); take the keys out of the draft, or allow it with --allowUnread", {}
  end
  file = file or PuzzleQueue.getBuiltMissionsFile()
  local text = readFile(file)
  if not text then
    return nil, "cannot read " .. file
  end
  local ok, updated, index = pcall(PuzzleQueue.insertEntry, text, toFileVersion(puzzle, text), setName, setDescription)
  if not ok then
    return nil, "cannot place the puzzle in " .. file .. ": " .. tostring(updated)
  end
  local loaded, problem, warnings = PuzzleQueue.loadChecked(updated, setName, index)
  if not loaded then
    return nil, problem, warnings
  end
  if loaded.stack ~= (puzzle.Stack:gsub("%s+", "")) then
    return nil, "the loaded puzzle's stack is not the one added", warnings
  end
  if not writeFile(file, updated) then
    return nil, "cannot write " .. file, warnings
  end

  return index, nil, warnings
end

-- Puts a draft's puzzle into a set of BuiltMissions.json with its help description and removes the draft
---@param draftPath string
---@param setName string
---@param description string the puzzle's Help Description
---@param file string? the puzzle file on disk, BuiltMissions.json by default
---@param setDescription string? for a set that is new
---@param allowUnread boolean? add a puzzle with keys this game's loader does not read, which hides its whole set here
---@return integer? index the puzzle's index in its set, nil when it was not added
---@return string? problem
---@return string[]? warnings
function PuzzleQueue.finish(draftPath, setName, description, file, setDescription, allowUnread)
  local draft = PuzzleQueue.readDraft(draftPath)
  if not draft or type(draft.puzzle) ~= "table" then
    return nil, "no draft at " .. draftPath
  end
  local entry = {}
  for key, value in pairs(draft.puzzle) do
    entry[key] = value
  end
  entry["Help Description"] = description
  local index, problem, warnings = PuzzleQueue.appendToSet(entry, setName, file, setDescription, allowUnread)
  if index then
    os.remove(draftPath)
  end

  return index, problem, warnings
end

-- Plays the puzzle's Solution the way cpu/missions plays one, through a computer player
---@param puzzle Puzzle loaded, with its solution
---@return string? problem nil when it solves the puzzle
local function findSolutionProblem(puzzle)
  local attempt = HeadlessMission.attempt(puzzle, function(_, stack)
    return HeadlessMission.newSolutionPlayer(puzzle, stack)
  end)
  if attempt.solved then
    return nil
  end

  return string.format("played back the way cpu/missions plays a solution, it does not solve the puzzle (%s at frame %d)",
                       tostring(attempt.reason), attempt.frames or 0)
end

-- Writes solution as the Solution of puzzle index of the named set, once it plays back solved
---@param setName string
---@param index integer the puzzle's place in the set in the file
---@param solution string puzzle Solution encoding
---@param file string? the puzzle file on disk, BuiltMissions.json by default
---@return boolean saved
---@return string? problem
function PuzzleQueue.setSolution(setName, index, solution, file)
  file = file or PuzzleQueue.getBuiltMissionsFile()
  local text = readFile(file)
  if not text then
    return false, "cannot read " .. file
  end
  local ok, updated = pcall(PuzzleQueue.insertSolution, text, setName, index, solution)
  if not ok or not updated then
    return false, "no puzzle " .. index .. " in set " .. setName .. (ok and "" or ": " .. tostring(updated))
  end
  local loaded, problem = PuzzleQueue.loadChecked(updated, setName, index)
  if not loaded then
    return false, problem
  end
  if loaded.solution ~= solution then
    return false, "the loaded puzzle's Solution is not the one written"
  end
  local unsolved = findSolutionProblem(loaded)
  if unsolved then
    return false, unsolved
  end
  if not writeFile(file, updated) then
    return false, "cannot write " .. file
  end

  return true
end

-- Writes a recorded run as the Solution of the BuiltMissions puzzle the source names; a puzzle of any other file is
-- the game's own and is not written
---@param source ItemSource
---@param solution string puzzle Solution encoding
---@return boolean saved
---@return string? problem why it was not saved
function PuzzleQueue.saveSolution(source, solution)
  local problem
  if source.puzzleFile ~= PuzzleQueue.BUILT_MISSIONS then
    problem = "only a puzzle of Missions > CPU (BuiltMissions.json) takes a saved solution; this one is the game's own"
  elseif not source.setPath or not source.puzzleIndex then
    problem = "the puzzle's set and index in BuiltMissions.json are not known"
  end
  local saved = false
  if not problem then
    saved, problem = PuzzleQueue.setSolution(source.setPath[#source.setPath], source.puzzleIndex, solution)
  end
  if not saved then
    logger.warn("the solution was not saved: " .. tostring(problem))
  end

  return saved, problem
end

return PuzzleQueue
