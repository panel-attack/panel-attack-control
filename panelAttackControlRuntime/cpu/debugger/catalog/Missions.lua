-- The Missions branch: the game's puzzle sets as it nests them, and the CPU sets of BuiltMissions.json
local PuzzleSet = require("client.src.PuzzleSet")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local Setups = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Setups")

local Missions = {}

Missions.GAME_FILE = HeadlessMission.PUZZLE_FILE
Missions.CPU_FILE = cpuRun.BUILT_MISSIONS

-- The puzzle sets of a file, read with the game's loader once the localization table it names sets with is loaded
---@param file string a path the game's filesystem can read
---@return PuzzleSet[]
local function loadSets(file)
  if type(Localization.init) == "function" then
    Localization:init()
  end
  return PuzzleSet.loadFromFile(file) or {}
end

-- A set's name as the tree shows it: localized where the game has a text for it, the file's name otherwise
---@param set PuzzleSet
---@return string
local function setLabel(set)
  local localized = set.localizedSetName
  if not localized or string.sub(localized, 1, 1) == "#" then
    return set.setName
  end
  return localized
end

---@param path string[]
---@param name string
---@return string[]
local function copyWithSegment(path, name)
  local copy = {}
  for i, segment in ipairs(path) do
    copy[i] = segment
  end
  copy[#copy + 1] = name
  return copy
end

-- A leaf for one puzzle, numbered by its entry in the file so the id survives a hidden puzzle before it
---@param puzzle Puzzle
---@param position integer
---@param setNodeId string
---@param setPath string[]
---@param setTitle string
---@param file string
---@return TreeNode
local function newPuzzleLeaf(puzzle, position, setNodeId, setPath, setTitle, file)
  local index = puzzle.fileIndex or position
  local id = setNodeId .. "/" .. index
  local item = {
    kind = "puzzle",
    id = id,
    title = setTitle .. " #" .. index,
    puzzle = puzzle,
    tracks = Setups.listSoloTracks(),
    buildMatch = function()
      return Setups.buildPuzzleMatch(puzzle)
    end,
    source = {kind = "puzzle", puzzleFile = file, setPath = setPath, puzzleIndex = index},
  }
  return {id = id, label = string.format("%d  %s", index, tostring(puzzle.puzzleType)), item = item}
end

-- A node for a set: its puzzles, then the sets nested in it
---@param set PuzzleSet
---@param parentId string
---@param parentPath string[]
---@param file string
---@return TreeNode
local function setNode(set, parentId, parentPath, file)
  local id = parentId .. "/" .. string.gsub(set.setName, "^puzzle_set_name_", "")
  local path = copyWithSegment(parentPath, set.setName)
  local label = setLabel(set)
  return {
    id = id,
    label = label,
    children = function()
      local nodes = {}
      for position, puzzle in ipairs(set.puzzles) do
        nodes[#nodes + 1] = newPuzzleLeaf(puzzle, position, id, path, label, file)
      end
      for _, subset in ipairs(set.puzzleSets) do
        nodes[#nodes + 1] = setNode(subset, id, path, file)
      end
      return nodes
    end,
  }
end

---@param sets PuzzleSet[]
---@param names table<string, boolean>
---@return table<string, boolean>
local function collectLoadedNames(sets, names)
  for _, set in ipairs(sets) do
    names[set.setName] = true
    collectLoadedNames(set.puzzleSets, names)
  end
  return names
end

-- Leaves for the sets the file names that the game's loader hid, so a missing category shows as hidden instead of gone;
-- the loader logs why (a key it does not read, a value it refuses)
---@param id string
---@param file string
---@param sets PuzzleSet[]
---@return TreeNode[]
local function listHiddenSetLeaves(id, file, sets)
  local text = love.filesystem.read(file) or ""
  local loaded = collectLoadedNames(sets, {})
  local leaves = {}
  for name in string.gmatch(text, '"Set Name"%s*:%s*"([^"]+)"') do
    if not loaded[name] then
      leaves[#leaves + 1] = {
        id = id .. "/" .. name,
        label = name .. "  (hidden by the game's loader)",
      }
    end
  end
  return leaves
end

-- A node for every set of a puzzle file
---@param id string
---@param label string
---@param file string
---@return TreeNode
local function newFileNode(id, label, file)
  return {
    id = id,
    label = label,
    children = function()
      local nodes = {}
      local sets = loadSets(file)
      for _, set in ipairs(sets) do
        nodes[#nodes + 1] = setNode(set, id, {}, file)
      end
      for _, leaf in ipairs(listHiddenSetLeaves(id, file, sets)) do
        nodes[#nodes + 1] = leaf
      end
      return nodes
    end,
  }
end

-- The "missions" node, its children read lazily from the puzzle files
---@return TreeNode
function Missions.newRootNode()
  return {
    id = "missions",
    label = "Missions",
    children = function()
      return {
        newFileNode("missions/builtin", "Built In", Missions.GAME_FILE),
        newFileNode("missions/cpu", "CPU", Missions.CPU_FILE),
      }
    end,
  }
end

return Missions
