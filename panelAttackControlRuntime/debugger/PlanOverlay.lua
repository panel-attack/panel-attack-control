-- Draws a paused CPU track's plan: swap arrows on its stack, the board the plan claims as a ghost,
-- and a panel with every ranked plan, the mode, the block on its way, stop time and frames in hand
local GraphicsUtil = require("client.src.graphics.graphics_util")

local PlanOverlay = {}

-- A panel is 16 units square and the panels start 4 units into the stack's frame (PlayerStack:drawPanels)
local PANEL = 16
local FRAME_INSET = 4
local TEXT_SIZE = 11
local LINE = 14

-- Panel colours by engine colour number, for the ghost board
local PANEL_COLORS = {
  [1] = {0.93, 0.25, 0.25},
  [2] = {0.30, 0.80, 0.30},
  [3] = {0.30, 0.85, 0.90},
  [4] = {0.95, 0.85, 0.25},
  [5] = {0.70, 0.35, 0.90},
  [6] = {0.25, 0.40, 0.95},
  [7] = {0.85, 0.85, 0.85},
  [8] = {0.55, 0.55, 0.60},
  [9] = {0.55, 0.55, 0.60},
}
local GARBAGE_COLOR = {0.45, 0.42, 0.40}
local ROUTE_COLOR = {1, 1, 1}
local HELD_COLOR = {1, 0.6, 0.2}
local PREVIEW_COLOR = {0.45, 0.85, 1, 1}

---Screen position of a cell's centre on a stack drawn with its frame's top left at x, y
---@param stack table engine stack, for its height and how far it has risen into the next row
---@param row integer engine row, 1 at the bottom
---@param col number
---@param x number
---@param y number
---@param scale number
---@return number
---@return number
local function cellCentre(stack, row, col, x, y, scale)
  local height = stack.height or 12
  local cx = FRAME_INSET + (col - 1) * PANEL + PANEL / 2
  local cy = FRAME_INSET + (height - 1 - row) * PANEL + (stack.displacement or 0) + PANEL / 2

  return x + cx * scale, y + cy * scale
end

---@param text string
---@param x number
---@param y number
---@param color number[]
local function label(text, x, y, color)
  love.graphics.setColor(0, 0, 0, 0.8)
  love.graphics.print(text, x + 1, y + 1)
  love.graphics.setColor(color[1], color[2], color[3], color[4] or 1)
  love.graphics.print(text, x, y)
end

-- Numbered swap arrows and the cursor path over a stack drawn at x, y. Swaps pressed before the stack's clock are left out.
---@param plan PlanFrame
---@param stack table the engine stack being drawn
---@param x number screen x of the stack frame's top left (xOffset + frameOriginX * gfxScale)
---@param y number screen y of the stack frame's top left
---@param scale number the stack's gfxScale
function PlanOverlay.drawRoute(plan, stack, x, y, scale)
  if not plan or not plan.route or not stack then
    return
  end
  local elapsed = (stack.clock or plan.frame) - plan.frame
  love.graphics.push("all")
  love.graphics.setFont(GraphicsUtil.getGlobalFontWithSize(TEXT_SIZE))
  love.graphics.setLineWidth(math.max(1, scale))

  local path = plan.route.cursorPath or {}
  if #path > 1 then
    local points = {}
    for _, at in ipairs(path) do
      local px, py = cellCentre(stack, at.row, at.col + 0.5, x, y, scale)
      points[#points + 1] = px
      points[#points + 1] = py
    end
    love.graphics.setColor(1, 1, 1, 0.45)
    love.graphics.line(points)
  end

  local half = PANEL * 0.35 * scale
  for number, swap in ipairs(plan.route.swaps or {}) do
    if not swap.at or swap.at >= elapsed then
      local color = swap.held and HELD_COLOR or ROUTE_COLOR
      local cx, ly = cellCentre(stack, swap.row, swap.col + 0.5, x, y, scale)
      local lx, rx = cx - PANEL * 0.4 * scale, cx + PANEL * 0.4 * scale
      love.graphics.setColor(color[1], color[2], color[3], 0.9)
      love.graphics.line(lx, ly, rx, ly)
      love.graphics.polygon("fill", lx - 2 * scale, ly, lx + half / 2, ly - half / 2, lx + half / 2, ly + half / 2)
      love.graphics.polygon("fill", rx + 2 * scale, ly, rx - half / 2, ly - half / 2, rx - half / 2, ly + half / 2)
      label(tostring(number), cx - 3, ly - half - TEXT_SIZE, color)
    end
  end
  love.graphics.pop()
end

-- The route over a client PlayerStack, read from where it renders: the same as drawRoute with its frame's position and scale
---@param plan PlanFrame
---@param playerStack table a PlayerStack, with engine, frameOriginX/Y and gfxScale
---@param xOffset number? what was passed to its render
---@param yOffset number?
function PlanOverlay.drawRouteOn(plan, playerStack, xOffset, yOffset)
  local scale = playerStack.gfxScale or 1
  PlanOverlay.drawRoute(plan, playerStack.engine, (xOffset or 0) + playerStack.frameOriginX * scale,
                        (yOffset or 0) + playerStack.frameOriginY * scale, scale)
end

---The rows of a Board.snapshot string, top row first, each {colors, clearing}
---@param snapshot string
---@return {colors: string, clearing: string}[]
function PlanOverlay.rowsOf(snapshot)
  local colors, clearing = string.match(snapshot or "", "^(.*)|(.*)$")
  local rows = {}
  for line in string.gmatch(colors or "", "[^/]+") do
    rows[#rows + 1] = {colors = line, clearing = ""}
  end
  local index = 0
  for line in string.gmatch(clearing or "", "[^/]+") do
    index = index + 1
    if rows[index] then
      rows[index].clearing = line
    end
  end

  return rows
end

-- The garbage blocks of a ghost board drawn whole with the character's garbage and the panel set's metal
---@param blocks {top: integer, left: integer, width: integer, height: integer, metal: boolean}[]?
---@param x number
---@param y number
---@param cell number pixels per panel
---@param panelSet table?
---@param character table?
---@return boolean drawn false when there was nothing to draw them with
function PlanOverlay.drawBlocks(blocks, x, y, cell, panelSet, character)
  if not blocks or not character or not panelSet then
    return false
  end
  local scale = cell / PANEL
  love.graphics.setColor(1, 1, 1, 1)
  for _, block in ipairs(blocks) do
    local left, top = (x + (block.left - 1) * cell) / scale, (y + (block.top - 1) * cell) / scale
    if block.metal then
      panelSet:drawMetalGarbage(left + PANEL * (block.width - 1), top, block.width, scale)
    else
      character:drawGarbage(left, top, block.width, block.height, scale)
    end
  end

  return true
end

-- The plan's expected board as a ghost stack, a cell 8 * scale pixels square, its top left at x, y.
-- Panels are drawn from panelSet and garbage blocks from character when they are given, otherwise as coloured squares.
---@param plan PlanFrame
---@param x number
---@param y number
---@param scale number
---@param panelSet table? the Panels mod to draw panels and metal garbage with
---@param character table? the Character mod to draw garbage with
function PlanOverlay.drawGhost(plan, x, y, scale, panelSet, character)
  if plan and plan.noPlan then
    love.graphics.push("all")
    love.graphics.setFont(GraphicsUtil.getGlobalFontWithSize(TEXT_SIZE))
    label("No plan", x, y, ROUTE_COLOR)
    love.graphics.pop()
    return
  end
  if not plan or not plan.expectedBoard then
    return
  end
  local rows = PlanOverlay.rowsOf(plan.expectedBoard)
  local cell = PANEL / 2 * scale
  local width = rows[1] and #rows[1].colors or 6
  love.graphics.push("all")
  love.graphics.setColor(0, 0, 0, 0.55)
  love.graphics.rectangle("fill", x - 2, y - 2, width * cell + 4, #rows * cell + 4)
  local blocksDrawn = PlanOverlay.drawBlocks(plan.expectedBlocks, x, y, cell, panelSet, character)
  for index, row in ipairs(rows) do
    for col = 1, #row.colors do
      local char = string.sub(row.colors, col, col)
      local colorNumber = tonumber(char)
      local color = char == "#" and GARBAGE_COLOR or PANEL_COLORS[colorNumber or 0]
      local cx, cy = x + (col - 1) * cell, y + (index - 1) * cell
      if char == "#" and blocksDrawn then
        color = nil
      elseif panelSet and colorNumber and panelSet.sheets[colorNumber] then
        love.graphics.setColor(1, 1, 1, 1)
        panelSet:drawPanelFrame(colorNumber, "normal", cx, cy, cell)
      elseif color then
        love.graphics.setColor(color[1], color[2], color[3], 0.75)
        love.graphics.rectangle("fill", cx + 0.5, cy + 0.5, cell - 1, cell - 1)
      end
      if string.sub(row.clearing, col, col) == "c" then
        love.graphics.setColor(1, 1, 1, 0.95)
        love.graphics.rectangle("line", cx + 1, cy + 1, cell - 2, cell - 2)
      end
    end
  end
  love.graphics.setColor(1, 1, 1, 0.5)
  love.graphics.rectangle("line", x - 2, y - 2, width * cell + 4, #rows * cell + 4)
  love.graphics.pop()
end

---A ranked plan drawn as if it were the one picked: its swaps as arrows from its decision's frame, and its board as the ghost
---@param alternative PlanAlternative
---@param decision PlanFrame the decision that ranked it
---@return PlanFrame
function PlanOverlay.previewOf(alternative, decision)
  return {
    frame = decision.frame,
    seat = decision.seat,
    route = {swaps = alternative.swaps or {}, cursorPath = {}},
    expectedBoard = alternative.expectedBoard,
    expectedBlocks = alternative.expectedBlocks,
  }
end

---The panel's text, line by line
---@param plan PlanFrame
---@param decision PlanFrame? the decision a carried-over plan came from
---@param ranks boolean? whether the CPU records its ranking at all, true when a decision is given
---@return string[] lines
---@return table<integer, integer> owners the ranked plan each line describes, by line
function PlanOverlay.linesOf(plan, decision, ranks)
  local lines, owners = {}, {}
  lines[#lines + 1] = string.format("Plan of frame %d, seat %d%s", plan.frame, plan.seat or 1,
                                    plan.decided and (" (decided, read at " .. tostring(plan.readAt) .. ")") or "")
  lines[#lines + 1] = "Mode: " .. tostring(plan.mode)
  local coming = plan.coming
  if coming then
    lines[#lines + 1] = string.format("Coming: %dx%d block at column %d in %d frames%s", coming.width or 0, coming.height or 0,
                                      coming.col or 0, coming.frames or 0, coming.growing and ", growing" or "")
  else
    lines[#lines + 1] = "Coming: nothing"
  end
  lines[#lines + 1] = "Stop time: " .. tostring(plan.stopTime or 0) .. " frames"
  lines[#lines + 1] = "Frames in hand: " .. (plan.framesInHand and tostring(plan.framesInHand) or "not counting")
  if plan.noPlan then
    lines[#lines + 1] = "No plan: nothing was picked, so the CPU stands still and reads the board again"
  end
  local route = plan.route or {}
  lines[#lines + 1] = string.format("Route: %d swaps, %d cursor steps%s", #(route.swaps or {}), math.max(#(route.cursorPath or {}) - 1, 0),
                                    (route.raises or 0) > 0 and (", " .. route.raises .. " raise presses") or "")
  for _, queued in ipairs(plan.queued or {}) do
    lines[#lines + 1] = string.format("  queued (%d frames left at frame %d): %s", queued.left or 0, plan.frame, queued.description)
  end
  local ranked = plan
  if not plan.decided and decision then
    ranked = decision
  end
  if #(ranked.alternatives or {}) > 0 then
    lines[#lines + 1] = ranked == plan and "Ranked (garbage panels / chain / combo):"
                        or string.format("Ranked at frame %d, the decision this plan came from (garbage panels / chain / combo):", ranked.frame)
    for index, alternative in ipairs(ranked.alternatives) do
      local first = #lines + 1
      lines[#lines + 1] = string.format("%s%d. %s  %d moves  %d / %d / %d", alternative.picked and "*" or " ", index, alternative.name,
                                        alternative.moves, alternative.garbage, alternative.chain, alternative.combo)
      if alternative.detail and alternative.detail ~= "" then
        lines[#lines + 1] = "      " .. alternative.detail
      end
      if alternative.reason then
        lines[#lines + 1] = "      " .. alternative.reason
      end
      for line = first, #lines do
        owners[line] = index
      end
    end
  elseif ranked.decided then
    lines[#lines + 1] = ranked == plan and "Nothing ranked" or string.format("The decision at frame %d ranked nothing", ranked.frame)
  elseif ranks or decision then
    lines[#lines + 1] = "No decision yet"
  else
    lines[#lines + 1] = "No ranking: this CPU does not report its ranking"
  end

  return lines, owners
end

-- The ranked alternatives and the plan's situation as text in a box
---@param plan PlanFrame
---@param x number
---@param y number
---@param width number
---@param height number
---@param decision PlanFrame? the decision a carried-over plan came from
---@param ranks boolean? whether the CPU records its ranking at all
---@param previewIndex integer? the ranked plan being previewed, drawn highlighted
---@return {top: number, bottom: number, index: integer}[] hits where each ranked plan's lines were drawn, for clicking one
function PlanOverlay.drawPanel(plan, x, y, width, height, decision, ranks, previewIndex)
  local hits = {}
  if not plan then
    return hits
  end
  love.graphics.push("all")
  love.graphics.setColor(0, 0, 0, 0.75)
  love.graphics.rectangle("fill", x, y, width, height)
  love.graphics.setColor(1, 1, 1, 0.4)
  love.graphics.rectangle("line", x, y, width, height)
  love.graphics.setScissor(x, y, width, height)
  local font = GraphicsUtil.getGlobalFontWithSize(TEXT_SIZE)
  love.graphics.setFont(font)
  local lineY = y + 4
  local lines, owners = PlanOverlay.linesOf(plan, decision, ranks)
  for index, line in ipairs(lines) do
    local owner = owners[index]
    local picked = string.sub(line, 1, 1) == "*"
    if owner and owner == previewIndex then
      love.graphics.setColor(PREVIEW_COLOR)
    else
      love.graphics.setColor(picked and 1 or 0.92, picked and 0.85 or 0.92, picked and 0.3 or 0.92, 1)
    end
    local lineTop = lineY
    local _, wrapped = font:getWrap(line, width - 12)
    for _, part in ipairs(wrapped) do
      if lineY > y + height - LINE then
        love.graphics.pop()
        return hits
      end
      love.graphics.print(part, x + 6, lineY)
      lineY = lineY + LINE
    end
    if owner then
      hits[#hits + 1] = {top = lineTop, bottom = lineY, index = owner}
    end
  end
  love.graphics.pop()

  return hits
end

return PlanOverlay
