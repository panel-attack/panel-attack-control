-- The website's glossary, as the glossary commands read it.
--
-- Two files in the website checkout. guide/glossary.js holds the terms and how each one's clip is
-- made - the swaps, what they should make, how to crop it - and is JavaScript only so the page can
-- load it from disk; everything after its = is plain JSON. guide/glossary-puzzles.json is an
-- ordinary puzzle file, one set per term named by the term's id, so the game itself can open every
-- demo board and nothing in it is anything the game does not read.
local json = require("common.lib.dkjson")
local Puzzle = require("common.engine.Puzzle")
local PuzzleSet = require("client.src.PuzzleSet")

local glossaryData = {}

glossaryData.TERMS = "guide/glossary.js"
glossaryData.PUZZLES = "guide/glossary-puzzles.json"

-- the order a puzzle file's keys are written in, so the file reads like the game's own
local KEY_ORDER = {}
for _, key in ipairs(PuzzleSet.keyOrder) do
  KEY_ORDER[#KEY_ORDER + 1] = key
end
KEY_ORDER[#KEY_ORDER + 1] = Puzzle.PUZZLE_PROPERTY.SOLUTION
KEY_ORDER[#KEY_ORDER + 1] = Puzzle.PUZZLE_PROPERTY.HELP_DESCRIPTION

---@param path string
---@return string
local function readFile(path)
  local file = assert(io.open(path, "r"), "cannot read " .. path)
  local text = file:read("*a")
  file:close()
  return text
end

---The JSON a glossary.js assigns, from the first brace after its = to the last brace in the file.
---@param text string
---@return string
function glossaryData.jsonOf(text)
  local assignment = assert(text:find("=", 1, true), "glossary.js assigns nothing")
  local first = assert(text:find("{", assignment, true), "glossary.js assigns no object")
  local last = text:match(".*()}")
  return text:sub(first, last)
end

---Every term, each carrying the name of the category it is filed under.
---@param site string the website checkout
---@return table[]
function glossaryData.terms(site)
  local glossary, _, problem = json.decode(glossaryData.jsonOf(readFile(site .. "/" .. glossaryData.TERMS)))
  assert(glossary, "guide/glossary.js is not JSON after its =: " .. tostring(problem))
  local terms = {}
  for _, category in ipairs(glossary.categories) do
    for _, term in ipairs(category.terms) do
      term.category = category.name
      terms[#terms + 1] = term
    end
  end
  return terms
end

---The glossary's puzzle file as decoded data, so a command can change a Solution and write it back.
---@param site string
---@return table
function glossaryData.puzzleFile(site)
  local data, _, problem = json.decode(readFile(site .. "/" .. glossaryData.PUZZLES))
  assert(data, glossaryData.PUZZLES .. " is not JSON: " .. tostring(problem))
  return data
end

---The set in a puzzle file that holds a term's demo, as data.
---@param data table
---@param id string
---@return table?
function glossaryData.setData(data, id)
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
function glossaryData.puzzle(data, id)
  local setData = glossaryData.setData(data, id)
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
function glossaryData.writePuzzleFile(site, data)
  local path = site .. "/" .. glossaryData.PUZZLES
  local file = assert(io.open(path, "w"), "cannot write " .. path)
  file:write(encode(data, ""), "\n")
  file:close()
end

return glossaryData
