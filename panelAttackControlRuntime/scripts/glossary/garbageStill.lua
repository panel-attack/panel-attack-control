-- Where a garbage block is on a board of its own, and where it is in a picture of that board, for
-- the still of each block size the guide shows.
local garbageStill = {}

local PANEL = 16
local BOARD_ROWS = 12

-- every size of block the guide draws: each combo block, then the chains' full width blocks by rows
garbageStill.SIZES = {{3, 1}, {4, 1}, {5, 1}, {6, 1}, {6, 2}, {6, 3}, {6, 4}}

---@param width integer
---@param height integer
---@return string
function garbageStill.getStillName(width, height)
  return width .. "x" .. height
end

---A puzzle stack holding just the block, on the floor at the left.
---@param width integer
---@param height integer
---@return string
function garbageStill.buildStackString(width, height)
  assert(width == 6 or height == 1, "only a block as wide as the board is more than a row thick")
  return "[" .. string.rep("=", width * height - 2) .. "]" .. string.rep("0", 6 - width)
end

---The block's cells in a picture of the board, in the picture's pixels.
---@param geometry {scale: number, panelX: number, panelY: number, displacement: number} where the board's cells are, as glossary/film notes it
---@param width integer
---@param height integer
---@return number x
---@return number y
---@return number width
---@return number height
function garbageStill.getBlockBox(geometry, width, height)
  local scale = geometry.scale
  local top = geometry.panelY + (BOARD_ROWS - 1 - height) * PANEL + geometry.displacement
  return geometry.panelX * scale, top * scale, width * PANEL * scale, height * PANEL * scale
end

---A string as one single-quoted shell argument, each quote inside it closed, escaped and reopened.
---@param text string
---@return string
function garbageStill.quoteForShell(text)
  return "'" .. text:gsub("'", [['\'']]) .. "'"
end

return garbageStill
