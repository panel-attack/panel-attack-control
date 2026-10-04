local logger = require("common.lib.logger")
local Missions = require("tools.panelAttackControlRuntime.debugger.catalog.Missions")
local Challenge = require("tools.panelAttackControlRuntime.debugger.catalog.Challenge")
local Versus = require("tools.panelAttackControlRuntime.debugger.catalog.Versus")
local Solo = require("tools.panelAttackControlRuntime.debugger.catalog.Solo")
local OnlineReplays = require("tools.panelAttackControlRuntime.debugger.catalog.OnlineReplays")

-- Everything the debugger can open, as a tree of nodes whose children are read when first expanded and kept after that
local Catalog = {}

---@type table<string, string> badges by node id, kept for the session
local badges = {}
---@type table<string, TreeNode> every node handed out since the last reload, by id
local known = {}
---@type TreeNode[]?
local cachedRoots = nil

local decorate

-- Reads a node's children once, decorating each; a branch that cannot be read shows why as a single leaf
---@param node TreeNode
---@param read fun(): TreeNode[]
---@return TreeNode[]
local function readChildren(node, read)
  local ok, children = pcall(read)
  if not ok then
    logger.warn("debugger catalog: could not read " .. node.id .. ": " .. tostring(children))
    children = {{id = node.id .. "/unreadable", label = "could not read: " .. tostring(children)}}
  end
  for _, child in ipairs(children) do
    decorate(child)
  end
  return children
end

-- Registers a node, gives it its badge and makes its children read once
---@param node TreeNode
---@return TreeNode
decorate = function(node)
  known[node.id] = node
  node.badge = badges[node.id]
  local read = node.children
  if read then
    local children = nil
    node.children = function()
      children = children or readChildren(node, read)
      return children
    end
  end
  return node
end

-- The top-level branches in the order the tree shows them
---@return TreeNode[]
function Catalog.roots()
  if not cachedRoots then
    cachedRoots = {Missions.node(), Challenge.node(), Versus.node(), Solo.node(), OnlineReplays.node()}
    for _, root in ipairs(cachedRoots) do
      decorate(root)
    end
  end
  return cachedRoots
end

-- Forgets every node read so far, so the next roots() reads the puzzle files, league results and replays again
function Catalog.reload()
  cachedRoots = nil
  known = {}
end

-- The node with this id, found by expanding down its path; nil if any segment is missing
---@param id string
---@return TreeNode?
function Catalog.find(id)
  local nodes = Catalog.roots()
  while nodes do
    local deeper = nil
    for _, node in ipairs(nodes) do
      if node.id == id then
        return node
      end
      if node.children and string.sub(id, 1, #node.id + 1) == node.id .. "/" then
        deeper = node.children()
        break
      end
    end
    nodes = deeper
  end
  return nil
end

-- Remembers a node's badge for the session and shows it on the node if it has been read
---@param id string
---@param badge string?
function Catalog.setBadge(id, badge)
  badges[id] = badge
  if known[id] then
    known[id].badge = badge
  end
end

return Catalog
