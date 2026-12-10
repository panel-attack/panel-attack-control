-- Draws a paused CPU track's plan: swap arrows on its stack, the board the plan claims as a ghost,
-- and a panel with every ranked plan, the mode, the block on its way, stop time and frames in hand
local GraphicsUtil = require("client.src.graphics.graphics_util")

local PlanOverlay = {}

-- A panel is 16 units square and the panels start 4 units into the stack's frame (PlayerStack:drawPanels)
local PANEL = 16
local FRAME_INSET = 4
local TEXT_SIZE = 11
local ROUTE_TEXT_SIZE = 14
-- how many pixels of black surround route text, so it reads over any panel
local BORDER = 2
local LINE = 14

-- Panel colors by engine color number, for the ghost board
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

---Screen position of a cell's center on a stack drawn with its frame's top left at x, y
---@param stack table engine stack, for its height and how far it has risen into the next row
---@param row integer engine row, 1 at the bottom
---@param col number
---@param x number
---@param y number
---@param scale number
---@return number
---@return number
local function getCellCenter(stack, row, col, x, y, scale)
  local height = stack.height or 12
  local cx = FRAME_INSET + (col - 1) * PANEL + PANEL / 2
  local cy = FRAME_INSET + (height - 1 - row) * PANEL + (stack.displacement or 0) + PANEL / 2

  return x + cx * scale, y + cy * scale
end

---@param text string
---@param x number
---@param y number
---@param color number[]
local function drawLabel(text, x, y, color)
  love.graphics.setColor(0, 0, 0, 0.8)
  for dx = -BORDER, BORDER do
    for dy = -BORDER, BORDER do
      if dx ~= 0 or dy ~= 0 then
        love.graphics.print(text, x + dx, y + dy)
      end
    end
  end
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
  local font = GraphicsUtil.getGlobalFontWithSize(ROUTE_TEXT_SIZE)
  love.graphics.setFont(font)
  love.graphics.setLineWidth(math.max(1, scale))

  local path = plan.route.cursorPath or {}
  if #path > 1 then
    local points = {}
    for _, at in ipairs(path) do
      local px, py = getCellCenter(stack, at.row, at.col + 0.5, x, y, scale)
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
      local cx, ly = getCellCenter(stack, swap.row, swap.col + 0.5, x, y, scale)
      local lx, rx = cx - PANEL * 0.4 * scale, cx + PANEL * 0.4 * scale
      love.graphics.setColor(color[1], color[2], color[3], 0.9)
      love.graphics.line(lx, ly, rx, ly)
      love.graphics.polygon("fill", lx - 2 * scale, ly, lx + half / 2, ly - half / 2, lx + half / 2, ly + half / 2)
      love.graphics.polygon("fill", rx + 2 * scale, ly, rx - half / 2, ly - half / 2, rx - half / 2, ly + half / 2)
      local text = tostring(number)
      drawLabel(text, cx - font:getWidth(text) / 2, ly - half - font:getHeight(), color)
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
function PlanOverlay.parseSnapshotRows(snapshot)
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
-- Panels are drawn from panelSet and garbage blocks from character when they are given, otherwise as colored squares.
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
    drawLabel("No plan", x, y, ROUTE_COLOR)
    love.graphics.pop()
    return
  end
  if not plan or not plan.expectedBoard then
    return
  end
  local rows = PlanOverlay.parseSnapshotRows(plan.expectedBoard)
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
function PlanOverlay.toPreview(alternative, decision)
  return {
    frame = decision.frame,
    seat = decision.seat,
    route = {swaps = alternative.swaps or {}, cursorPath = {}},
    expectedBoard = alternative.expectedBoard,
    expectedBlocks = alternative.expectedBlocks,
  }
end

-- The color of each kind of line the panel draws, by the style linesOf gives it
local STYLE_COLORS = {
  title = {1, 1, 1},
  fact = {0.78, 0.80, 0.84},
  note = {1, 0.78, 0.35},
  heading = {0.45, 0.85, 1},
  picked = {1, 0.85, 0.3},
  plan = {0.95, 0.95, 0.95},
  detail = {0.62, 0.64, 0.68},
  reason = {0.72, 0.74, 0.78},
  passed = {1, 0.65, 0.35},
  cut = {1, 0.5, 0.45},
}
local PICKED_BAR = {1, 0.85, 0.3, 0.12}
local PREVIEW_BAR = {0.45, 0.85, 1, 0.18}

---@param count integer
---@param one string
---@return string
local function formatCount(count, one)
  return count .. " " .. one .. (count == 1 and "" or "s")
end

---The panel's text, line by line, with the style each line is drawn in: the situation, the ranked plans best first, then
---the plans a rule cut before the ranking with why
---@param plan PlanFrame
---@param decision PlanFrame? the decision a carried-over plan came from
---@param ranks boolean? whether the CPU records its ranking at all, true when a decision is given
---@return string[] lines
---@return table<integer, integer> owners the plan each line describes, by line: its index in the decision's alternatives
---@return table<integer, string> styles each line's style, a key of STYLE_COLORS
function PlanOverlay.buildPanelLines(plan, decision, ranks)
  local lines, owners, styles = {}, {}, {}
  local function add(text, style, owner)
    lines[#lines + 1] = text
    styles[#lines] = style
    owners[#lines] = owner
  end
  add(string.format("Plan of frame %d, seat %d%s", plan.frame, plan.seat or 1,
                    plan.decided and (", decided on the board read at " .. tostring(plan.readAt)) or ""), "title")
  local coming = plan.coming
  add(string.format("Mode: %s   Stop time: %d   Frames in hand: %s", tostring(plan.mode), plan.stopTime or 0,
                    plan.framesInHand and tostring(plan.framesInHand) or "not counting"), "fact")
  if plan.modeWhy then
    add("Why " .. tostring(plan.mode) .. ": " .. plan.modeWhy, "fact")
  end
  add(coming and string.format("Coming: %dx%d block at column %d in %d frames%s", coming.width or 0, coming.height or 0,
                               coming.col or 0, coming.frames or 0, coming.growing and ", growing" or "")
      or "Coming: nothing", "fact")
  if plan.noPlan then
    add("No plan: nothing was picked, so the CPU stands still and reads the board again", "note")
  end
  local route = plan.route or {}
  add(string.format("Route: %s, %s%s", formatCount(#(route.swaps or {}), "swap"),
                    formatCount(math.max(#(route.cursorPath or {}) - 1, 0), "cursor step"),
                    (route.raises or 0) > 0 and (", " .. formatCount(route.raises, "raise press")) or ""), "fact")
  for _, queued in ipairs(plan.queued or {}) do
    add(string.format("  queued (%d frames left at frame %d): %s", queued.left or 0, plan.frame, queued.description), "detail")
  end
  local ranked = plan
  if not plan.decided and decision then
    ranked = decision
  end
  if ranked.decided and ranked.live ~= nil then
    add(ranked.live and "Planned on the live board" or "Planned on the board the queue leaves", "fact")
    if not ranked.live then
      add("Standing still is offered only on the live board", "note")
    end
  end
  local inRanking, cut = {}, {}
  for index, alternative in ipairs(ranked.alternatives or {}) do
    local into = alternative.cut and cut or inRanking
    into[#into + 1] = index
  end
  local function addPlan(index, marker, style)
    local alternative = ranked.alternatives[index]
    local lasts = ""
    if alternative.diesPressing then
      lasts = string.format("  dies pressing, on %d", alternative.diesOn)
    elseif alternative.lasts then
      lasts = string.format("  lasts %d, dies on %d", alternative.lasts, alternative.diesOn)
    end
    add(string.format("%s %s  %s  %d / %d / %d%s", marker, alternative.name, formatCount(alternative.moves, "move"), alternative.garbage,
                      alternative.chain, alternative.combo, lasts), style, index)
    if alternative.detail and alternative.detail ~= "" then
      add("      " .. alternative.detail, "detail", index)
    end
    local why = alternative.cut or alternative.reason
    if why then
      local whyStyle = alternative.cut and "cut" or alternative.picked and "picked" or "passed"
      add("      " .. why, whyStyle, index)
    end
  end
  if #inRanking > 0 then
    add(ranked == plan and string.format("Ranked (%d, garbage panels / chain / combo):", #inRanking)
        or string.format("Ranked at frame %d, the decision this plan came from (garbage panels / chain / combo):", ranked.frame),
        "heading")
    for rank, index in ipairs(inRanking) do
      local picked = ranked.alternatives[index].picked
      addPlan(index, string.format("%s%d.", picked and "*" or " ", rank), picked and "picked" or "plan")
    end
  elseif ranked.decided then
    add(ranked == plan and "Nothing ranked" or string.format("The decision at frame %d ranked nothing", ranked.frame), "note")
  elseif ranks or decision then
    add("No decision yet", "note")
  else
    add("No ranking: this CPU does not report its ranking", "note")
  end
  if #cut > 0 then
    add(string.format("Cut before ranking (%d):", #cut), "heading")
    for _, index in ipairs(cut) do
      addPlan(index, "  x", "plan")
    end
  end

  return lines, owners, styles
end

---Where each of the panel's lines goes. Lines start 6 below the top; a line that starts beside the inset is wrapped to
---the width right of it, and one that starts below takes the whole width. Lines that would pass the bottom are left off.
---@param lines string[]
---@param styles string[]
---@param x number
---@param y number
---@param width number
---@param height number
---@param inset {width: number, bottom: number}? the board drawn at the panel's top left
---@param wrap fun(text: string, width: number): string[] how a line breaks at a width
---@return {index: integer, x: number, width: number, top: number, bottom: number, parts: string[]}[]
function PlanOverlay.placeLines(lines, styles, x, y, width, height, inset, wrap)
  local placed = {}
  local lineY = y + 6
  for index, line in ipairs(lines) do
    if styles[index] == "heading" and index > 1 then
      lineY = lineY + 4
    end
    local left, across = x, width
    if inset and lineY < inset.bottom then
      left, across = x + inset.width, width - inset.width
    end
    local parts = {}
    for _, part in ipairs(wrap(line, across - 16)) do
      if lineY > y + height - LINE then
        if #parts > 0 then
          placed[#placed + 1] = {index = index, x = left, width = across, top = lineY - #parts * LINE, bottom = lineY,
                                 parts = parts}
        end
        return placed
      end
      parts[#parts + 1] = part
      lineY = lineY + LINE
    end
    placed[#placed + 1] = {index = index, x = left, width = across, top = lineY - #parts * LINE, bottom = lineY, parts = parts}
  end

  return placed
end

-- The plan's situation, its ranked plans and the ones cut before the ranking as text in a box, each kind of line in its
-- color, the picked plan and the one previewed on a bar
---@param plan PlanFrame
---@param x number
---@param y number
---@param width number
---@param height number
---@param decision PlanFrame? the decision a carried-over plan came from
---@param ranks boolean? whether the CPU records its ranking at all
---@param previewIndex integer? the plan being previewed, drawn highlighted
---@param inset {width: number, bottom: number}? the board drawn at the panel's top left, which the lines flow around
---@return {top: number, bottom: number, index: integer}[] hits where each plan's lines were drawn, for clicking one
function PlanOverlay.drawPanel(plan, x, y, width, height, decision, ranks, previewIndex, inset)
  local hits = {}
  if not plan then
    return hits
  end
  love.graphics.push("all")
  love.graphics.setColor(0.04, 0.05, 0.07, 0.88)
  love.graphics.rectangle("fill", x, y, width, height, 4, 4)
  love.graphics.setColor(1, 1, 1, 0.25)
  love.graphics.rectangle("line", x, y, width, height, 4, 4)
  love.graphics.setScissor(x, y, width, height)
  local font = GraphicsUtil.getGlobalFontWithSize(TEXT_SIZE)
  love.graphics.setFont(font)
  local lines, owners, styles = PlanOverlay.buildPanelLines(plan, decision, ranks)
  local function wrap(text, across)
    local _, wrapped = font:getWrap(text, across)
    return wrapped
  end
  for _, line in ipairs(PlanOverlay.placeLines(lines, styles, x, y, width, height, inset, wrap)) do
    local index = line.index
    local owner, style = owners[index], styles[index]
    if style == "heading" and index > 1 then
      love.graphics.setColor(STYLE_COLORS.heading[1], STYLE_COLORS.heading[2], STYLE_COLORS.heading[3], 0.35)
      love.graphics.line(line.x + 6, line.top - 2, line.x + line.width - 6, line.top - 2)
    end
    local bar = owner and owner == previewIndex and PREVIEW_BAR or style == "picked" and PICKED_BAR or nil
    if bar then
      love.graphics.setColor(bar)
      love.graphics.rectangle("fill", line.x + 3, line.top - 1, line.width - 6, line.bottom - line.top)
    end
    local color = owner and owner == previewIndex and PREVIEW_COLOR or STYLE_COLORS[style] or STYLE_COLORS.plan
    love.graphics.setColor(color[1], color[2], color[3], 1)
    for part, text in ipairs(line.parts) do
      love.graphics.print(text, line.x + 8, line.top + (part - 1) * LINE)
    end
    if owner then
      hits[#hits + 1] = {top = line.top, bottom = line.bottom, index = owner}
    end
  end
  love.graphics.pop()

  return hits
end

return PlanOverlay
