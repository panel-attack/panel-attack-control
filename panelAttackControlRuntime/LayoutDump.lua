-- Writes where the layout put every element of the scene on top, one line per element, next to a screenshot, so two
-- checkouts' layouts can be compared without animations in the way
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local LayoutDump = {}

-- Appends one line per element under element: its kind, its rect on screen, whether it is visible and its text
local function addLines(lines, element, x, y, depth)
  local rect = element.layoutRect
  local indent = string.rep("  ", depth)
  if not rect then
    lines[#lines + 1] = indent .. tostring(element.styleName or element.TYPE) .. " not laid out"
    return
  end
  x, y = x + rect.x, y + rect.y
  local text = type(element.text) == "string" and (" \"" .. element.text .. "\"") or ""
  lines[#lines + 1] = string.format("%s%s %g,%g %gx%g%s%s", indent, tostring(element.styleName or element.TYPE), x, y,
    rect.width, rect.height, element.isVisible and "" or " hidden", text)
  for _, child in ipairs(element.children or {}) do
    addLines(lines, child, x, y, depth + 1)
  end
end

-- Writes the layout of the scene on top next to the screenshot at shotPath, as <name>.layout.txt
---@param shotPath string?
function LayoutDump.writeBeside(shotPath)
  local stack = GAME and GAME.navigationStack
  local scene = stack and stack.scenes and stack.scenes[#stack.scenes]
  if not shotPath or not scene or not scene.uiRoot or not scene.uiRoot.layOut then
    return
  end
  -- a scene's root is a child of the game's root where the game has one, and only a tree's root is laid out
  local root = scene.uiRoot.getRoot and scene.uiRoot:getRoot() or scene.uiRoot
  root:layOut()
  local lines = {}
  addLines(lines, scene.uiRoot, 0, 0, 0)
  -- the hint bar the stack draws over the scene, on a checkout whose stack has one
  if stack.hintBar and stack.getScreenPos then
    local stackX, stackY = stack:getScreenPos()
    addLines(lines, stack.hintBar, stackX, stackY, 0)
  end
  diskFiles.writeFile((shotPath:gsub("%.png$", ".layout.txt")), table.concat(lines, "\n") .. "\n")
end

return LayoutDump
