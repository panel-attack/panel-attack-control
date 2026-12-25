-- Finds a puzzle set by name inside a tree of them, as the indices the menu addresses it by.
--
-- Separate from the script that uses it because it is the one part of getting into a puzzle that can
-- be wrong without the run visibly failing: a wrong index path opens a different set, and a version
-- then plays a hundred puzzles nobody asked it to. A pure function over a set tree is cheap to hold
-- to that, which is the whole reason it does not live in the script.
--
-- The name is the set's own `setName`, not its `localizedSetName`. A script that matched on the
-- displayed text would find the mission set in English and nowhere else.
---@class PuzzleSetPath
local puzzleSetPath = {}

---Where a named set sits under this one, as indices into `puzzleSets` from the root down.
---
---The first match in depth first order, which for two sets sharing a name means the one under the
---earlier sibling - even where that one is deeper. Worth knowing rather than relying on: the answer
---is stable across runs, but a tree with a repeated name has no obviously right answer.
---@param set table a PuzzleSet, or anything with a puzzleSets list of the same shape
---@param name string the setName to look for
---@param indices integer[]? the path already walked, empty when starting from the root
---@return integer[]? indices nil when no set under this one carries that name
function puzzleSetPath.findSetIndices(set, name, indices)
  indices = indices or {}

  for index, child in ipairs(set.puzzleSets or {}) do
    local path = {unpack(indices)}
    path[#path + 1] = index
    if child.setName == name then
      return path
    end

    local found = puzzleSetPath.findSetIndices(child, name, path)
    if found then
      return found
    end
  end

  return nil
end

---The indices findSetIndices finds, for a set the checkout is known to have.
---@param set table
---@param name string
---@return integer[] indices
function puzzleSetPath.getSetIndices(set, name)
  return assert(puzzleSetPath.findSetIndices(set, name), "no puzzle set named " .. name)
end

return puzzleSetPath
