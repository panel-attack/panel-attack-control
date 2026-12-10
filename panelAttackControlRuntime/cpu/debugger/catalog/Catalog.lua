local logger = require("common.lib.logger")
local Missions = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Missions")
local Challenge = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Challenge")
local Versus = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Versus")
local Solo = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Solo")
local OnlineReplays = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.OnlineReplays")

---@alias DebuggerItemKind "puzzle"|"challenge"|"versus"|"solo"|"replay"

-- Something the debugger opens: a game or puzzle, and the tracks it is played on
---@class DebuggerItem
---@field kind DebuggerItemKind
---@field id string the id of its leaf in the tree
---@field title string
---@field tracks TrackSpec[] puzzle and solo: three one-seat tracks (player, champion, working); versus: one two-seat
--- track; replay: one track of "recorded" seats
---@field buildMatch (fun(spec: TrackSpec): MatchSetup)? builds a fresh, unstarted match for one track; nil for a replay
---@field replayPath string? absolute path of the replay file, for kind "replay"
---@field puzzle Puzzle? the puzzle a puzzle item plays, read by a cut for its type, timing and moves
---@field source ItemSource where it came from, for PuzzleCut and PuzzleQueue to say where a cut came from

-- Where an item came from, as a cut's draft records it
---@class ItemSource
---@field kind DebuggerItemKind
---@field puzzleFile string? puzzle file the puzzle was loaded from
---@field setPath string[]? names of the nested puzzle sets down to the puzzle's set
---@field puzzleIndex integer?
---@field seed integer?
---@field difficulty integer? challenge mode
---@field stage integer? challenge mode
---@field mode string? solo: "vsSelf", "timeAttack" or "training"; versus: "keepTest" or "series"
---@field series string? league results file, for a series game
---@field gameIndex integer? index into that file's games
---@field replayPath string?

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
function Catalog.getRoots()
  if not cachedRoots then
    cachedRoots = {Missions.newRootNode(), Challenge.newRootNode(), Versus.newRootNode(), Solo.newRootNode(), OnlineReplays.newRootNode()}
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
  ---@type TreeNode[]?
  local nodes = Catalog.getRoots()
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

-- Badges the leaves named in marks, and every branch above one with how many marked leaves it holds, so a list of
-- missions (failures from a cpu/missions run, say) or of challenge games can be walked in the tree
---@param marks table<string, string> badges by the mission's set name and index as cpu/missions prints it, "setName#index",
--- or by a tree id, "challenge/8/3/20"
function Catalog.markMissions(marks)
  local counts = {}
  local function walk(node, ancestors)
    if node.children then
      ancestors[#ancestors + 1] = node.id
      for _, child in ipairs(node.children()) do
        walk(child, ancestors)
      end
      ancestors[#ancestors] = nil
      return
    end
    local source = node.item and node.item.source
    if not source or source.kind ~= "puzzle" then
      return
    end
    local badge = marks[source.setPath[#source.setPath] .. "#" .. source.puzzleIndex]
    if badge then
      Catalog.setBadge(node.id, badge)
      for _, id in ipairs(ancestors) do
        counts[id] = (counts[id] or 0) + 1
      end
    end
  end
  for _, root in ipairs(Catalog.getRoots()) do
    if root.id == "missions" then
      walk(root, {})
    end
  end
  for id, badge in pairs(marks) do
    if string.find(id, "/") and Catalog.find(id) then
      Catalog.setBadge(id, badge)
      for ancestor in string.gmatch(id, "()/") do
        local above = string.sub(id, 1, ancestor - 1)
        counts[above] = (counts[above] or 0) + 1
      end
    end
  end
  for id, count in pairs(counts) do
    Catalog.setBadge(id, count .. " marked")
  end
end

return Catalog
