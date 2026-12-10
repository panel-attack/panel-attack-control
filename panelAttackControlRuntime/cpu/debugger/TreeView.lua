local class = require("common.lib.class")
local logger = require("common.lib.logger")
local GraphicsUtil = require("client.src.graphics.graphics_util")

local ROW_HEIGHT = 20
local INDENT = 14
local TEXT_OFFSET = 3
local SCROLLBAR_WIDTH = 6
local PAGE_ROWS = 10

local BADGE_COLOR = {0.6, 0.9, 0.6, 1}
local ERROR_COLOR = {1, 0.5, 0.5, 1}
local OPEN_COLOR = {1, 0.85, 0.4, 1}

-- One node of the catalog's tree
---@class TreeNode
---@field id string path from the root, segments joined by "/", e.g. "missions/cpu/bridge/1"; unique and stable across runs
---@field label string what the tree shows
---@field children (fun(): TreeNode[])? called the first time the node is expanded; nil for a leaf
---@field item DebuggerItem? what a leaf opens
---@field badge string? shown after the label, e.g. "Y+ C- W+", solved or lost per track
---@field isError boolean? a leaf standing in for children that could not be read, saying why

---@class TreeRow
---@field node TreeNode
---@field depth integer
---@field parentId string?

-- The catalog as an expandable tree on the left of the debugger; choosing a leaf opens its item.
-- Children are read the first time a node is expanded and kept; which nodes are expanded survives
-- reopening the debugger in the same game, and across games when a state file is given.
-- The debugger scene draws it and hands it the clicks inside its rect.
---@class TreeView
---@field x number the left of the tree, in canvas pixels
---@field y number the top of the tree, in canvas pixels
---@field width number
---@field height number
---@field roots TreeNode[]
---@field onOpen fun(node: TreeNode)
---@field selectedId string?
---@field openId string? the leaf whose item is open, marked in the tree
---@field expanded table<string, boolean>
---@field childrenOf table<string, TreeNode[]> children read so far, by parent id
---@field rows TreeRow[] the visible rows in draw order
---@field scrollRow integer rows scrolled off the top
---@field hasKeyboard boolean drawn with a focus outline when true
---@field touchedRow TreeRow? the row a click started on
---@field stateFile string? love.filesystem path the expansion is saved to
---@overload fun(options: TreeViewOptions): TreeView
local TreeView = class(
  ---@param self TreeView
  ---@param options TreeViewOptions
  function(self, options)
    self.x, self.y, self.width, self.height = options.x, options.y, options.width, options.height
    self.onOpen = options.onOpen
    self.selectedId = nil
    self.openId = nil
    self.expanded = {}
    self.childrenOf = {}
    self.rows = {}
    self.scrollRow = 0
    self.hasKeyboard = false
    self.stateFile = options.stateFile
    self:loadState()
    self:setRoots(options.roots or {})
  end
)
TreeView.TYPE = "TreeView"
TreeView.ROW_HEIGHT = ROW_HEIGHT

---@class TreeViewOptions
---@field x number
---@field y number
---@field width number
---@field height number
---@field roots TreeNode[]
---@field onOpen fun(node: TreeNode)
---@field stateFile string? love.filesystem path to remember expansion and selection in

-- expansion is kept per game session so reopening the debugger shows the tree as it was left
---@type {expanded: table<string, boolean>, selectedId: string?}?
local sessionState = nil

---@param roots TreeNode[]
function TreeView:setRoots(roots)
  self.roots = roots
  self.childrenOf = {}
  self:rebuildRows()
  if not self.selectedId and self.rows[1] then
    self.selectedId = self.rows[1].node.id
  end
end

-- Reads the expansion of the last session, from memory or the state file
function TreeView:loadState()
  if sessionState then
    for id in pairs(sessionState.expanded) do
      self.expanded[id] = true
    end
    self.selectedId = sessionState.selectedId
    return
  end
  if not self.stateFile or not love.filesystem.getInfo(self.stateFile) then
    return
  end
  local contents = love.filesystem.read(self.stateFile)
  for line in string.gmatch(contents or "", "[^\n]+") do
    local selected = string.match(line, "^selected=(.*)$")
    if selected then
      self.selectedId = selected
    else
      self.expanded[line] = true
    end
  end
end

-- Remembers the expansion for this session and in the state file
function TreeView:saveState()
  sessionState = {expanded = {}, selectedId = self.selectedId}
  local lines = {}
  for id in pairs(self.expanded) do
    sessionState.expanded[id] = true
    lines[#lines + 1] = id
  end
  table.sort(lines)
  if self.selectedId then
    lines[#lines + 1] = "selected=" .. self.selectedId
  end
  if self.stateFile then
    local ok, err = pcall(love.filesystem.write, self.stateFile, table.concat(lines, "\n"))
    if not ok then
      logger.warn("debugger tree state not saved: " .. tostring(err))
    end
  end
end

-- Forgets the expansion kept for the session, for tests
function TreeView.forgetSession()
  sessionState = nil
end

-- The node's children, read through node.children() the first time; an error becomes one unopenable row
---@param node TreeNode
---@return TreeNode[]
function TreeView:getChildren(node)
  local children = self.childrenOf[node.id]
  if children then
    return children
  end
  local ok, result = pcall(node.children)
  if ok and type(result) == "table" then
    children = result
  else
    logger.warn("debugger tree: children of " .. node.id .. " failed: " .. tostring(result))
    children = {{id = node.id .. "/error", label = "could not read: " .. tostring(result), isError = true}}
  end
  self.childrenOf[node.id] = children
  return children
end

---@param node TreeNode
---@return boolean
local function isBranch(node)
  return node.children ~= nil
end

-- Lists the rows that show: the roots and the children of every expanded branch, depth first
function TreeView:rebuildRows()
  local rows = {}
  local function add(nodes, depth, parentId)
    for _, node in ipairs(nodes) do
      rows[#rows + 1] = {node = node, depth = depth, parentId = parentId}
      if isBranch(node) and self.expanded[node.id] then
        add(self:getChildren(node), depth + 1, node.id)
      end
    end
  end
  add(self.roots, 0, nil)
  self.rows = rows
  self:clampScroll()
end

---@param id string?
---@return integer?
function TreeView:findRowIndex(id)
  for i, row in ipairs(self.rows) do
    if row.node.id == id then
      return i
    end
  end
  return nil
end

---@return integer
function TreeView:countVisibleRows()
  return math.max(1, math.floor(self.height / ROW_HEIGHT))
end

function TreeView:clampScroll()
  local maxScroll = math.max(0, #self.rows - self:countVisibleRows())
  self.scrollRow = math.max(0, math.min(self.scrollRow, maxScroll))
end

-- Scrolls just enough to show the selected row
function TreeView:scrollToSelection()
  local index = self:findRowIndex(self.selectedId)
  if not index then
    return
  end
  local visible = self:countVisibleRows()
  if index - 1 < self.scrollRow then
    self.scrollRow = index - 1
  elseif index > self.scrollRow + visible then
    self.scrollRow = index - visible
  end
  self:clampScroll()
end

---@param rows number positive scrolls down
function TreeView:scroll(rows)
  self.scrollRow = self.scrollRow + rows
  self:clampScroll()
end

-- Expands every ancestor of id and the node itself, reading children on the way
---@param id string
---@return TreeNode?
function TreeView:expand(id)
  local nodes = self.roots
  local found = nil
  local path = nil
  for segment in string.gmatch(id, "[^/]+") do
    path = path and (path .. "/" .. segment) or segment
    found = nil
    for _, node in ipairs(nodes) do
      if node.id == path then
        found = node
        break
      end
    end
    if not found then
      self:rebuildRows()
      return nil
    end
    if isBranch(found) then
      self.expanded[found.id] = true
      nodes = self:getChildren(found)
    else
      nodes = {}
    end
  end
  self:rebuildRows()
  if found then
    self:select(found.id)
  end
  self:saveState()
  return found
end

---@param id string
function TreeView:collapse(id)
  self.expanded[id] = nil
  self:rebuildRows()
  self:saveState()
end

---@param node TreeNode
function TreeView:toggle(node)
  if self.expanded[node.id] then
    self:collapse(node.id)
  else
    self.expanded[node.id] = true
    self:rebuildRows()
    self:saveState()
  end
end

---@param id string
function TreeView:select(id)
  self.selectedId = id
  self:scrollToSelection()
end

-- Marks the leaf whose item is open
---@param id string?
function TreeView:setOpen(id)
  self.openId = id
end

-- Sets a node's badge on the node the tree already holds, wherever it is
---@param id string
---@param badge string?
function TreeView:setBadge(id, badge)
  for _, children in pairs(self.childrenOf) do
    for _, node in ipairs(children) do
      if node.id == id then
        node.badge = badge
      end
    end
  end
  for _, node in ipairs(self.roots) do
    if node.id == id then
      node.badge = badge
    end
  end
end

-- Re-reads labels and badges and which rows show
function TreeView:refresh()
  self:rebuildRows()
end

---@param row TreeRow
function TreeView:activate(row)
  local node = row.node
  self:select(node.id)
  if node.isError then
    return
  end
  if isBranch(node) then
    self:toggle(node)
  elseif node.item and self.onOpen then
    self.onOpen(node)
  end
  self:saveState()
end

-- Moves the selection by delta rows, stopping at either end
---@param delta integer
function TreeView:moveSelection(delta)
  if #self.rows == 0 then
    return
  end
  local index = self:findRowIndex(self.selectedId) or 1
  index = math.max(1, math.min(#self.rows, index + delta))
  self:select(self.rows[index].node.id)
end

-- Right expands a closed branch or steps into an open one; left closes an open branch or steps to the parent
---@param key string
---@return boolean used
function TreeView:handleHorizontal(key)
  local index = self:findRowIndex(self.selectedId)
  if not index then
    return false
  end
  local row = self.rows[index]
  if key == "right" then
    if not isBranch(row.node) then
      return false
    end
    if self.expanded[row.node.id] then
      self:moveSelection(1)
    else
      self:toggle(row.node)
    end
    return true
  end
  if isBranch(row.node) and self.expanded[row.node.id] then
    self:collapse(row.node.id)
    return true
  end
  if row.parentId then
    self:select(row.parentId)
    return true
  end
  return false
end

-- Moves the selection, expands, collapses or opens
---@param key string a love key name
---@return boolean used
function TreeView:handleKey(key)
  if key == "up" then
    self:moveSelection(-1)
  elseif key == "down" then
    self:moveSelection(1)
  elseif key == "pageup" then
    self:moveSelection(-PAGE_ROWS)
  elseif key == "pagedown" then
    self:moveSelection(PAGE_ROWS)
  elseif key == "left" or key == "right" then
    return self:handleHorizontal(key)
  elseif key == "return" or key == "kpenter" then
    local index = self:findRowIndex(self.selectedId)
    if not index then
      return false
    end
    self:activate(self.rows[index])
  else
    return false
  end
  return true
end

-- The row under a canvas point, or nil
---@param x number
---@param y number
---@return TreeRow?
function TreeView:findRowAt(x, y)
  if x < self.x or x > self.x + self.width or y < self.y then
    return nil
  end
  local index = math.floor((y - self.y) / ROW_HEIGHT) + 1 + self.scrollRow
  return self.rows[index]
end

---@param x number
---@param y number
function TreeView:onTouch(x, y)
  self.touchedRow = self:findRowAt(x, y)
end

---@param x number
---@param y number
function TreeView:onRelease(x, y)
  local row = self:findRowAt(x, y)
  if row and row == self.touchedRow then
    self:activate(row)
  end
  self.touchedRow = nil
end

---@param node TreeNode
---@param expanded boolean?
---@return string
local function formatRow(node, expanded)
  local marker = "  "
  if isBranch(node) then
    marker = expanded and "- " or "+ "
  end
  return marker .. tostring(node.label)
end

---@param row TreeRow
---@param x number
---@param y number
function TreeView:drawRow(row, x, y)
  local node = row.node
  if node.id == self.selectedId then
    local alpha = self.hasKeyboard and 0.35 or 0.2
    GraphicsUtil.drawRectangle("fill", x, y, self.width, ROW_HEIGHT, 0.4, 0.6, 1, alpha)
  end
  local text = formatRow(node, self.expanded[node.id])
  local textX = x + TEXT_OFFSET + row.depth * INDENT
  local color = nil
  if node.isError then
    color = ERROR_COLOR
  elseif node.id == self.openId then
    color = OPEN_COLOR
  end
  GraphicsUtil.print(text, textX, y + TEXT_OFFSET, color)
  if node.badge then
    local font = love.graphics.getFont()
    GraphicsUtil.print(node.badge, textX + font:getWidth(text) + 8, y + TEXT_OFFSET, BADGE_COLOR)
  end
end

function TreeView:drawScrollbar()
  local visible = self:countVisibleRows()
  if #self.rows <= visible then
    return
  end
  local barHeight = math.max(20, self.height * visible / #self.rows)
  local barY = self.y + (self.height - barHeight) * self.scrollRow / (#self.rows - visible)
  GraphicsUtil.drawRectangle("fill", self.x + self.width - SCROLLBAR_WIDTH, barY, SCROLLBAR_WIDTH, barHeight, 1, 1, 1, 0.35)
end

function TreeView:draw()
  GraphicsUtil.drawRectangle("fill", self.x, self.y, self.width, self.height, 0, 0, 0, 0.6)
  -- the scissor rather than the game's clip stack, which checkouts from before the layout solver lack
  local scissorX, scissorY, scissorWidth, scissorHeight = love.graphics.getScissor()
  love.graphics.intersectScissor(self.x, self.y, self.width, self.height)
  local visible = self:countVisibleRows()
  for index = self.scrollRow + 1, math.min(#self.rows, self.scrollRow + visible + 1) do
    self:drawRow(self.rows[index], self.x, self.y + (index - 1 - self.scrollRow) * ROW_HEIGHT)
  end
  love.graphics.setScissor(scissorX, scissorY, scissorWidth, scissorHeight)
  self:drawScrollbar()
  if self.hasKeyboard then
    GraphicsUtil.drawRectangle("line", self.x + 1, self.y + 1, self.width - 2, self.height - 2, 0.4, 0.6, 1, 0.8)
  end
  GraphicsUtil.setColor(1, 1, 1, 1)
end

return TreeView
