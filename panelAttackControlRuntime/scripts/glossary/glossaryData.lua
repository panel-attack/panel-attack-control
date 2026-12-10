-- The website's pages that show clips, as the glossary commands read them.
--
-- Two files in the website checkout for each. guide/glossary.js holds the terms and how each one's
-- clip is made - the swaps, what they should make, how to crop it - and is JavaScript only so the
-- page can load it from disk; everything after its = is plain JSON. guide/glossary-puzzles.json is
-- an ordinary puzzle file, one set per term named by the term's id, so the game itself can open
-- every demo board and nothing in it is anything the game does not read. How to Play is the same
-- pair, its steps in place of terms.
local json = require("common.lib.dkjson")
local Puzzle = require("common.engine.Puzzle")
local PuzzleSet = require("client.src.PuzzleSet")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local glossaryData = {}

-- How to Play's steps share some of their ids with glossary terms, so each page has its boards in a
-- puzzle file of its own
glossaryData.PAGES = {
  glossary = {name = "glossary", entries = "guide/glossary.js", puzzles = "guide/glossary-puzzles.json"},
  howToPlay = {name = "howToPlay", entries = "guide/howToPlay.js", puzzles = "guide/howToPlay-puzzles.json"},
  -- the guide's lessons, each example of the image guide it was written from as a step
  lessons = {name = "lessons", entries = "guide/lessons.js", puzzles = "guide/lessons-puzzles.json"},
}

---@param name string? the glossary when absent
---@return {name: string, entries: string, puzzles: string}
function glossaryData.getPage(name)
  return assert(glossaryData.PAGES[name or "glossary"], "no page named " .. tostring(name))
end

-- the order a puzzle file's keys are written in, so the file reads like the game's own
local KEY_ORDER = {}
for _, key in ipairs(PuzzleSet.keyOrder) do
  KEY_ORDER[#KEY_ORDER + 1] = key
end
KEY_ORDER[#KEY_ORDER + 1] = Puzzle.PUZZLE_PROPERTY.SOLUTION
KEY_ORDER[#KEY_ORDER + 1] = Puzzle.PUZZLE_PROPERTY.HELP_DESCRIPTION

---The JSON a page's .js file assigns, from the first brace after its = to the last brace in the file.
---@param text string
---@return string
function glossaryData.extractJson(text)
  local assignment = assert(text:find("=", 1, true), "the page assigns nothing")
  local first = assert(text:find("{", assignment, true), "the page assigns no object")
  local last = text:match(".*()}")
  return text:sub(first, last)
end

---A page's entries - the glossary's terms, How to Play's steps - each carrying the name of the
---category or lesson it is filed under.
---@param document table
---@return table[]
function glossaryData.collectEntries(document)
  local entries = {}
  local function add(groups, key)
    for _, group in ipairs(groups or {}) do
      for _, entry in ipairs(group[key]) do
        entry.category = group.name
        entries[#entries + 1] = entry
      end
    end
  end
  add(document.categories, "terms")
  add(document.lessons, "steps")
  return entries
end

---Every entry of a page.
---@param site string the website checkout
---@param page string? the glossary when absent
---@return table[]
function glossaryData.readEntries(site, page)
  local path = glossaryData.getPage(page).entries
  local text = assert(diskFiles.readFile(site .. "/" .. path), "cannot read " .. site .. "/" .. path)
  local document, _, problem = json.decode(glossaryData.extractJson(text))
  assert(document, path .. " is not JSON after its =: " .. tostring(problem))
  return glossaryData.collectEntries(document)
end

---A page's puzzle file as decoded data, so a command can change a Solution and write it back.
---@param site string
---@param page string?
---@return table
function glossaryData.readPuzzleFile(site, page)
  local path = glossaryData.getPage(page).puzzles
  local text = assert(diskFiles.readFile(site .. "/" .. path), "cannot read " .. site .. "/" .. path)
  local data, _, problem = json.decode(text)
  assert(data, path .. " is not JSON: " .. tostring(problem))
  return data
end

---The set in a puzzle file that holds a term's demo, as data.
---@param data table
---@param id string
---@return table?
function glossaryData.findSetData(data, id)
  for _, set in ipairs(data["Puzzle Sets"] or {}) do
    if set["Set Name"] == id then
      return set
    end
  end
end

---A term's demo board, read by the game's own loader.
---@param data table
---@param id string
---@return Puzzle?
function glossaryData.loadPuzzle(data, id)
  local setData = glossaryData.findSetData(data, id)
  local set = setData and PuzzleSet.loadV3(setData)
  return set and set.puzzles[1]
end

local KEY_RANK = {}
for rank, key in ipairs(KEY_ORDER) do
  KEY_RANK[key] = rank
end

---A value as JSON with two spaces an indent level and a puzzle file's keys in the game's order, so
---the file stays readable for editing by hand.
---@param value any
---@param indent string
---@return string
local function encode(value, indent)
  if type(value) ~= "table" then
    return json.encode(value)
  end
  local inner = indent .. "  "
  local parts = {}
  if #value > 0 then
    for _, item in ipairs(value) do
      parts[#parts + 1] = inner .. encode(item, inner)
    end
    return "[\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "]"
  end
  local keys = {}
  for key in pairs(value) do
    keys[#keys + 1] = key
  end
  table.sort(keys, function(a, b)
    local rankA, rankB = KEY_RANK[a] or math.huge, KEY_RANK[b] or math.huge
    if rankA ~= rankB then
      return rankA < rankB
    end
    return a < b
  end)
  for _, key in ipairs(keys) do
    parts[#parts + 1] = inner .. json.encode(key) .. ": " .. encode(value[key], inner)
  end
  return "{\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "}"
end

---@param site string
---@param data table
---@param page string?
function glossaryData.writePuzzleFile(site, data, page)
  local path = site .. "/" .. glossaryData.getPage(page).puzzles
  assert(diskFiles.writeFile(path, encode(data, "") .. "\n"), "cannot write " .. path)
end

return glossaryData
