local TreeView = require("tools.panelAttackControlRuntime.cpu.debugger.TreeView")

---@return TreeNode[] roots
---@return table<string, integer> reads how often each branch's children were read
local function catalog()
  local reads = {}
  local function branch(id, label, children)
    return {id = id, label = label, children = function()
      reads[id] = (reads[id] or 0) + 1
      return children
    end}
  end
  local leafA = {id = "missions/cpu/bridge/1", label = "bridge 1", item = {id = "missions/cpu/bridge/1"}}
  local leafB = {id = "missions/cpu/bridge/2", label = "bridge 2", item = {id = "missions/cpu/bridge/2"}}
  local bridge = branch("missions/cpu/bridge", "bridge", {leafA, leafB})
  local cpu = branch("missions/cpu", "CPU", {bridge})
  local missions = branch("missions", "Missions", {cpu})
  local challenge = branch("challenge", "Challenge mode", {{id = "challenge/1", label = "Difficulty 1"}})
  return {missions, challenge}, reads
end

---@param options table?
---@return TreeView
---@return table<string, integer>
---@return TreeNode[] opened
local function newTree(options)
  TreeView.forgetSession()
  local roots, reads = catalog()
  local opened = {}
  local tree = TreeView({x = 0, y = 0, width = 300, height = (options and options.height) or 400, roots = roots,
                         onOpen = function(node) opened[#opened + 1] = node end})
  return tree, reads, opened
end

local function ids(tree)
  local list = {}
  for _, row in ipairs(tree.rows) do
    list[#list + 1] = row.node.id
  end
  return table.concat(list, ",")
end

local function testOnlyTheRootsShowAndNoChildrenAreReadUntilExpanded()
  local tree, reads = newTree()
  assert(ids(tree) == "missions,challenge", ids(tree))
  assert(next(reads) == nil, "children were read before anything was expanded")
  assert(tree.selectedId == "missions", tostring(tree.selectedId))
end

local function testRightExpandsThenStepsInAndLeftClosesThenStepsOut()
  local tree, reads = newTree()
  assert(tree:handleKey("right"))
  assert(ids(tree) == "missions,missions/cpu,challenge", ids(tree))
  assert(tree:handleKey("right"))
  assert(tree.selectedId == "missions/cpu", tostring(tree.selectedId))
  assert(tree:handleKey("left"), "left on a closed branch steps to its parent")
  assert(tree.selectedId == "missions", tostring(tree.selectedId))
  assert(tree:handleKey("left"))
  assert(ids(tree) == "missions,challenge", ids(tree))
  tree:handleKey("right")
  assert(reads["missions"] == 1, "children are read once and kept, read " .. tostring(reads["missions"]))
end

local function testUpAndDownStopAtTheEnds()
  local tree = newTree()
  tree:handleKey("up")
  assert(tree.selectedId == "missions")
  tree:handleKey("down")
  tree:handleKey("down")
  tree:handleKey("down")
  assert(tree.selectedId == "challenge", tostring(tree.selectedId))
end

local function testReturnOnALeafOpensItAndOnABranchTogglesIt()
  local tree, _, opened = newTree()
  local node = tree:expand("missions/cpu/bridge/2")
  assert(node and node.id == "missions/cpu/bridge/2", "expand finds the leaf down its path")
  assert(tree.selectedId == "missions/cpu/bridge/2")
  assert(#opened == 0, "expanding does not open")
  assert(tree:handleKey("return"))
  assert(#opened == 1 and opened[1].id == "missions/cpu/bridge/2")
  tree:select("missions/cpu/bridge")
  tree:handleKey("return")
  assert(not tree.expanded["missions/cpu/bridge"], "return closes an open branch")
  assert(#opened == 1)
end

local function testExpandOfAMissingIdIsNil()
  local tree = newTree()
  assert(tree:expand("missions/cpu/nothing") == nil)
  assert(tree:expand("nowhere") == nil)
end

local function testKeysTheTreeDoesNotUseAreLeftForOthers()
  local tree = newTree()
  assert(not tree:handleKey("space"))
  assert(not tree:handleKey("["))
  tree:select("challenge")
  assert(not tree:handleKey("left"), "left on a root that is closed has nowhere to go")
end

local function testExpansionIsRememberedForTheNextTreeInTheSession()
  local tree = newTree()
  tree:expand("missions/cpu/bridge")
  local roots = catalog()
  local again = TreeView({x = 0, y = 0, width = 300, height = 400, roots = roots, onOpen = function() end})
  assert(again.expanded["missions/cpu/bridge"] and again.expanded["missions"], "expansion was not kept")
  assert(ids(again) == ids(tree), ids(again))
  TreeView.forgetSession()
end

local function testTheSelectionScrollsIntoView()
  local tree = newTree({height = 3 * TreeView.ROW_HEIGHT})
  tree:expand("missions/cpu/bridge/2")
  -- rows: missions, cpu, bridge, bridge 1, bridge 2, challenge; three fit
  assert(tree.scrollRow == 2, "scrolled " .. tree.scrollRow)
  tree:handleKey("down")
  assert(tree.scrollRow == 3, "scrolled " .. tree.scrollRow)
  tree:scroll(-10)
  assert(tree.scrollRow == 0)
  tree:scroll(10)
  assert(tree.scrollRow == 3, "scrolling stops at the last full page, " .. tree.scrollRow)
end

local function testAClickOnARowSelectsAndActivatesIt()
  local tree, _, opened = newTree()
  tree:expand("missions/cpu/bridge")
  local y = 3 * TreeView.ROW_HEIGHT + 5
  tree:onTouch(50, y)
  tree:onRelease(50, y)
  assert(tree.selectedId == "missions/cpu/bridge/1", tostring(tree.selectedId))
  assert(#opened == 1)
  tree:onTouch(50, 5)
  tree:onRelease(50, 5)
  assert(ids(tree) == "missions,challenge", "a click on an open branch closes it")
end

local function testChildrenThatFailBecomeOneErrorRow()
  TreeView.forgetSession()
  local roots = {{id = "broken", label = "Broken", children = function() error("no file") end}}
  local tree = TreeView({x = 0, y = 0, width = 300, height = 400, roots = roots, onOpen = function() end})
  tree:handleKey("right")
  assert(#tree.rows == 2 and tree.rows[2].node.isError, ids(tree))
  tree:select(tree.rows[2].node.id)
  assert(tree:handleKey("return"), "return on the error row is used and does nothing")
end

local function testABadgeIsShownOnTheNodeTheTreeHolds()
  local tree = newTree()
  tree:expand("missions/cpu/bridge/1")
  tree:setBadge("missions/cpu/bridge/1", "Y+ C- W+")
  local index = tree:findRowIndex("missions/cpu/bridge/1")
  assert(tree.rows[index].node.badge == "Y+ C- W+")
end

testOnlyTheRootsShowAndNoChildrenAreReadUntilExpanded()
testRightExpandsThenStepsInAndLeftClosesThenStepsOut()
testUpAndDownStopAtTheEnds()
testReturnOnALeafOpensItAndOnABranchTogglesIt()
testExpandOfAMissingIdIsNil()
testKeysTheTreeDoesNotUseAreLeftForOthers()
testExpansionIsRememberedForTheNextTreeInTheSession()
testTheSelectionScrollsIntoView()
testAClickOnARowSelectsAndActivatesIt()
testChildrenThatFailBecomeOneErrorRow()
testABadgeIsShownOnTheNodeTheTreeHolds()
TreeView.forgetSession()
