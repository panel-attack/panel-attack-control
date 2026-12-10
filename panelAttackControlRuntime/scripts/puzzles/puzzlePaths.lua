-- Where a puzzle lives, said the same way everywhere: by the sets it sits in and its number inside the last of them,
-- missions/advanced/shogun puzzle 3, so inserting a puzzle into one set renames nothing in any other.
--
-- It lives here rather than in the game because only the control tool needs it, and a game branch that never carried
-- it would otherwise leave the capture unable to run at all.
local puzzlePaths = {}

---A name as a file or directory name: each run of anything but letters and digits folded to one hyphen, none at
---either end, the letters' case kept.
---@param name string
---@return string
function puzzlePaths.toHyphenated(name)
  return (name:gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""))
end

---One path segment: the name lowercase and hyphenated.
---@param name string
---@return string
function puzzlePaths.toSlug(name)
  return puzzlePaths.toHyphenated(name:lower())
end

---The directory path for a set, from the set names leading to it.
---
---A classic set is called "Classic Set 1" inside a category already called "Classic", so the
---category's name is dropped off the front of its own children rather than repeated in the path.
---@param path string[] the set names from the root down to the set holding the puzzle
---@return string
function puzzlePaths.toSetPath(path)
  local parts = {}
  for i, name in ipairs(path) do
    local piece = name
    if i > 1 then
      -- "Classic Set 1" under "Classic" becomes "set-1", not "classic-set-1"
      local parent = path[i - 1]
      local trimmed = piece:gsub("^" .. parent:gsub("(%W)", "%%%1") .. "%s+", "")
      if trimmed ~= "" then
        piece = trimmed
      end
    end
    parts[#parts + 1] = puzzlePaths.toSlug(piece)
  end
  return table.concat(parts, "/")
end

---Every puzzle, flattened, each carrying its set path and its number inside that set.
---
---The order is the order the game gives them, so the nth entry here is the nth entry anywhere
---else that walks the same tree.
---@param collected table[] entries of {puzzle = Puzzle, path = string[]}
---@return table[] located each {puzzle, path, setPath, ordinal}
function puzzlePaths.locate(collected)
  local counts, located = {}, {}
  for _, entry in ipairs(collected) do
    local setPath = puzzlePaths.toSetPath(entry.path)
    counts[setPath] = (counts[setPath] or 0) + 1
    located[#located + 1] = {
      puzzle = entry.puzzle,
      path = entry.path,
      setPath = setPath,
      ordinal = counts[setPath],
    }
  end
  return located
end

---Where a puzzle's frames or animation go, without an extension.
---@param setPath string
---@param ordinal integer
---@return string
function puzzlePaths.getPuzzlePath(setPath, ordinal)
  return string.format("%s/%02d", setPath, ordinal)
end

return puzzlePaths
