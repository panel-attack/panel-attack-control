local DebuggerScene = require("tools.panelAttackControlRuntime.cpu.debugger.DebuggerScene")
local TreeView = require("tools.panelAttackControlRuntime.cpu.debugger.TreeView")
local consts = require("common.engine.consts")
local input = require("client.src.inputManager")
local PuzzleQueue = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleQueue")
local PlanOverlay = require("tools.panelAttackControlRuntime.cpu.debugger.PlanOverlay")
local GraphicsUtil = require("client.src.graphics.graphics_util")

-- the working copy's CPU folder, as the debugger command's --cpu names it
local WORKING = "StateBasedCPU"

-- a track with the interface's fields that records nothing and draws nothing
local function fakeTrack(spec, recorded, result)
  local waiting = spec.seats[1] == "player" and "waiting" or "recording"
  local track = {spec = spec, participant = spec.seats[1], status = result and "ready" or waiting,
                 recordedFrames = recorded, frameCount = result and recorded or nil, result = result}
  function track:update() end
  function track:seek() end
  function track:findPlanAt() return nil end
  function track:getClientMatch() return nil end
  function track:getStacks() return {} end
  function track:deinit() self.deinits = (self.deinits or 0) + 1 end
  return track
end

local function puzzleItem()
  return {
    kind = "puzzle", id = "missions/cpu/bridge/1", title = "bridge 1", source = {kind = "puzzle"},
    tracks = {{name = "You", seats = {"player"}}, {name = "Modem-36", seats = {"champion"}},
              {name = "Working copy", seats = {"working"}}},
    buildMatch = function() return {} end,
  }
end

local function roots(item)
  local leaf = {id = item.id, label = item.title, item = item}
  return {{id = "missions", label = "Missions", children = function()
    return {{id = "missions/cpu", label = "CPU", children = function()
      return {{id = "missions/cpu/bridge", label = "bridge", children = function() return {leaf} end}}
    end}}
  end}}
end

-- a scene whose tracks come from results by participant; built counts how often each was built
local function newScene(item, results, failing)
  TreeView.forgetSession()
  local scene = DebuggerScene({roots = roots(item), treeStateFile = false, cpu = WORKING})
  local built = {}
  local recorders = {}
  scene.buildTrack = function(_, spec)
    local participant = spec.seats[1]
    built[participant] = (built[participant] or 0) + 1
    if failing and failing[participant] then
      error("no " .. participant)
    end
    local recorder = {started = false}
    function recorder:start() self.started = true end
    function recorder:getSolution() return nil end
    recorders[participant] = recorder
    return fakeTrack(spec, 100, results and results[participant]), recorder
  end
  return scene, built, recorders
end

local function testOpeningAnItemBuildsOneSlotPerTrackAndKeepsAFailureInItsSlot()
  local scene = newScene(puzzleItem(), nil, {champion = true})
  scene:openItem(puzzleItem())
  assert(#scene.slots == 3, #scene.slots)
  assert(scene.slots[2].failure and string.find(scene.slots[2].failure, "no champion", 1, true), tostring(scene.slots[2].failure))
  assert(#scene.tracks == 2, "the timeline follows the tracks that were built, got " .. #scene.tracks)
  assert(scene.timeline and scene.timeline.tracks == scene.tracks)
  local status = scene:getSlotStatus(scene.slots[2])
  assert(string.find(status, "failed", 1, true), status)
end

local function testOpenPathExpandsTheTreeAndOpensTheLeaf()
  local item = puzzleItem()
  local scene = newScene(item)
  assert(scene:openPath("missions/cpu/bridge/1"))
  assert(scene.item == item)
  assert(scene.tree.openId == item.id)
  assert(not scene:openPath("missions/cpu/nothing"))
end

local function testThreeSlotsShareTheStageWithoutOverlapping()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  local stageX, _, stageWidth, stageHeight = scene:getStageArea()
  assert(stageX + stageWidth <= consts.CANVAS_WIDTH - 300, "the plan panel keeps its room for a CPU item")
  local previousRight = stageX
  for _, slot in ipairs(scene.slots) do
    local rect = slot.rects[1]
    assert(rect.boxX >= previousRight and rect.boxX + rect.boxWidth <= slot.x + slot.width, "a stack's box leaves its slot")
    assert(rect.x >= rect.boxX and rect.x + 104 * rect.scale <= rect.boxX + rect.boxWidth, "the stack is inside its box")
    assert(rect.boxY + rect.boxHeight <= stageHeight, "a stack runs under the transport")
    previousRight = rect.boxX + rect.boxWidth
  end
end

local function testTheStacksFillTheStageEdgeToEdge()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  local stageX, _, stageWidth = scene:getStageArea()
  local first, last = scene.slots[1].rects[1], scene.slots[3].rects[1]
  local left, right = first.boxX - stageX, stageX + stageWidth - (last.boxX + last.boxWidth)
  assert(math.abs(left - right) < 0.01 and left <= 8, string.format("margins left %.1f right %.1f", left, right))
  for _, slot in ipairs(scene.slots) do
    assert(slot.rects[1].boxY == first.boxY and slot.rects[1].boxHeight == first.boxHeight, "every box has the same top and bottom")
  end
end

local function testThePlanPanelRunsTheFullHeightBesideTheTransport()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  local planX = consts.CANVAS_WIDTH - 300
  local transport = scene.transport
  assert(transport.x + transport.width <= planX, "the transport stops at the plan panel: right edge " .. transport.x + transport.width)
  assert(transport.scrubber.x + transport.scrubber.width <= transport.x + transport.width, "the scrubber stays inside the transport")
  assert(scene:getPaneAt(planX + 20, consts.CANVAS_HEIGHT - 20) == "stage", "the plan panel's bottom is the plan panel's to click")
end

local function testATwoSeatTrackFitsBothStacksInItsSlot()
  local item = puzzleItem()
  item.kind = "versus"
  item.tracks = {{name = "Working copy vs Modem-36", seats = {"working", "champion"}}}
  local scene = newScene(item)
  scene:openItem(item)
  local slot = scene.slots[1]
  assert(#slot.rects == 2)
  local first, second = slot.rects[1], slot.rects[2]
  assert(first.boxX + first.boxWidth < second.boxX, "the two stacks overlap")
  assert(second.boxX + second.boxWidth <= slot.x + slot.width)
end

local function testKeysGoToTheFocusedPaneFirstAndTabSwapsIt()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  assert(scene.keyboardFocus == "transport", "opening an item gives the keys to the transport")
  scene:handleKey("right", false)
  assert(scene.timeline.frame == 1, "right steps a frame, at " .. scene.timeline.frame)
  scene:handleKey("right", true)
  assert(scene.timeline.frame == 11, "shift right steps ten, at " .. scene.timeline.frame)
  scene.tree:expand("missions")
  scene.tree:select("missions")
  scene:handleKey("down", false)
  assert(scene.tree.selectedId == "missions/cpu", "a key the transport does not use goes to the tree")
  scene:handleKey("tab", false)
  assert(scene.keyboardFocus == "tree")
  scene:handleKey("space", false)
  assert(not scene.timeline.paused, "space still plays from the tree")
end

local function testSettledTracksBadgeTheItemInTheTree()
  local item = puzzleItem()
  local results = {player = {outcome = "solved", frame = 40}, champion = {outcome = "lost", frame = 90},
                   working = {outcome = "solved", frame = 60}}
  local scene = newScene(item, results)
  scene.tree:expand(item.id)
  scene:openItem(item)
  scene:updateBadge()
  assert(scene.badge == "Y+ C- W+", tostring(scene.badge))
  local index = scene.tree:findRowIndex(item.id)
  assert(scene.tree.rows[index].node.badge == "Y+ C- W+")
  assert(scene:getSlotStatus(scene.slots[2]) == "lost f90", scene:getSlotStatus(scene.slots[2]))
end

local function testAVersusResultNamesTheWinner()
  local item = puzzleItem()
  item.kind = "versus"
  item.tracks = {{name = "Working copy vs Modem-36", seats = {"working", "champion"}}}
  local scene = newScene(item, {working = {outcome = "won", frame = 900, winnerSeat = 1}})
  scene:openItem(item)
  assert(scene:getBadgeText() == "W won", tostring(scene:getBadgeText()))
  assert(scene:getSlotStatus(scene.slots[1]) == "Working copy won f900", scene:getSlotStatus(scene.slots[1]))
end

local function testRerunRebuildsOnlyTheWorkingCopysTracks()
  local scene, built = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  local champion = scene.slots[2].track
  scene:rerunWorkingCopy()
  assert(built.working == 2 and built.champion == 1 and built.player == 1)
  assert(scene.slots[2].track == champion)
  assert(scene.tracks[3] == scene.slots[3].track, "the timeline follows the new working track")
end

local function testEscapeWhileWritingANoteCancelsTheCutInsteadOfLeaving()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  scene.timeline:play()
  scene:beginCut()
  assert(scene.noteOpen and scene.timeline.paused, "a cut pauses and asks for a note")
  scene:handleKey("space", false)
  assert(scene.timeline.paused, "keys go to the note while it is open")
  scene:handleKey("escape", false)
  assert(not scene.noteOpen and not scene.hasLeft)
end

local function testACutWithNothingOpenSaysSo()
  local scene = newScene(puzzleItem())
  assert(scene:cutPuzzle("note") == nil)
  assert(scene.transport.status and string.find(scene.transport.status, "stack", 1, true), tostring(scene.transport.status))
  assert(not scene:savePlayerSolution())
end

local function testClickingYourWaitingStackStartsItAndLivePlayKeepsTheKeys()
  local scene, _, recorders = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  scene.slots[1].track.status = "waiting"
  local rect = scene.slots[1].rects[1]
  scene:clickStage(rect.x + 10, rect.y + 10)
  assert(scene.selectedSlot == 1)
  assert(recorders.player.started, "the click did not start your track")
  scene.slots[1].track.status = "live"
  scene:handleKey("right", false)
  assert(scene.timeline.frame == 0, "the transport took a key while you were playing")
end

local function testEscapeWhileYouPlayStopsYourRunInsteadOfLeaving()
  local scene, _, recorders = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  local track = scene.slots[1].track
  track.status = "live"
  function recorders.player:stop() self.stopped = true end
  function track:readSource() self.status = "ready" end
  scene:handleKey("escape", false)
  assert(recorders.player.stopped, "escape did not stop your run")
  assert(not scene.hasLeft, "escape left the debugger while you were playing")
end

local function testTheWorkingCopyIsSelectedForThePlanPanel()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  assert(scene.selectedSlot == 3 and scene.selectedSeat == 1, tostring(scene.selectedSlot))
  assert(scene:hasPlanPanel())
end

local function testTheWheelScrollsTheTreeUnderTheMouseAndStepsFramesElsewhere()
  local scene = newScene(puzzleItem())
  scene.tree:expand("missions/cpu/bridge/1")
  scene.tree.height = 2 * TreeView.ROW_HEIGHT
  scene.tree:scroll(-10)
  local mouseX = input.mouse.x
  input.mouse.x = 10
  scene:onWheel(-1)
  assert(scene.tree.scrollRow == 2, "wheel down over the tree scrolls it, at " .. scene.tree.scrollRow)
  scene:openItem(puzzleItem())
  input.mouse.x = 800
  scene:onWheel(-1)
  assert(scene.timeline.frame == 1, "wheel down over the stage steps forward, at " .. scene.timeline.frame)
  input.mouse.x = mouseX
end

-- Runs saving with PuzzleQueue.saveSolution answering saved, problem; returns whether the scene saved and what it was asked to save
local function saveWith(scene, saved, problem)
  local original = PuzzleQueue.saveSolution
  local asked = nil
  PuzzleQueue.saveSolution = function(_, solution)
    asked = solution
    return saved, problem
  end
  local ok, result = pcall(scene.savePlayerSolution, scene)
  PuzzleQueue.saveSolution = original
  assert(ok, tostring(result))
  return result, asked
end

-- a scene with your run over: status and outcome as given, the recorder handing back a solution
local function sceneWithYourRun(status, outcome)
  local scene, built, recorders = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  local track = scene.slots[1].track
  track.status = status
  track.result = outcome and {outcome = outcome, frame = 50} or nil
  function recorders.player:getSolution() return "Q1A6C1A2" end
  return scene, built, recorders
end

local function testARunThatIsNotSolvedIsNotSavedAsTheSolution()
  for _, outcome in ipairs({"timeout", "lost"}) do
    local scene = sceneWithYourRun("ready", outcome)
    local saved, asked = saveWith(scene, true)
    assert(not saved and asked == nil, outcome .. " was saved")
    assert(string.find(scene.transport.status, outcome, 1, true), tostring(scene.transport.status))
  end
end

local function testARunStillBeingPlayedIsNotSavedAsTheSolution()
  local scene = sceneWithYourRun("live", nil)
  local saved, asked = saveWith(scene, true)
  assert(not saved and asked == nil, "a live run was saved")
end

local function testASolvedRunIsSavedAndARefusalSaysWhy()
  local scene = sceneWithYourRun("ready", "solved")
  local saved, asked = saveWith(scene, true)
  assert(saved and asked == "Q1A6C1A2", "a solved run was not saved")
  saved = saveWith(scene, false, "no puzzle 9 in set bridge")
  assert(not saved and string.find(scene.transport.status, "no puzzle 9 in set bridge", 1, true), tostring(scene.transport.status))
end

local function testCutAndRerunAreRefusedWhileYouPlay()
  local scene, built = sceneWithYourRun("live", nil)
  scene:beginCut()
  assert(not scene.noteOpen, "the cut note opened while you play")
  scene:rerunWorkingCopy()
  assert(built.working == 1, "the working copy was re-run while you play")
end

local function testClosingAnItemReleasesEveryPlayback()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  local first = scene.slots[3].track
  scene:rerunWorkingCopy()
  assert(first.deinits == 1, "the re-run did not release the working copy's old playback")
  local tracks = {scene.slots[1].track, scene.slots[2].track, scene.slots[3].track}
  scene:openItem(puzzleItem())
  for _, track in ipairs(tracks) do
    assert(track.deinits == 1, "opening another item did not release " .. track.spec.name)
  end
  local open = {scene.slots[1].track, scene.slots[2].track, scene.slots[3].track}
  local navigationStack = GAME.navigationStack
  GAME.navigationStack = {pop = function() end}
  scene:leave()
  GAME.navigationStack = navigationStack
  assert(scene.item == nil, "leaving did not close the item")
  for _, track in ipairs(open) do
    assert(track.deinits == 1, "leaving did not release " .. track.spec.name)
  end
end

local function testClickingYourFinishedStackPlaysItAgain()
  local scene, built, recorders = sceneWithYourRun("ready", "lost")
  local finished = scene.slots[1].track
  local rect = scene.slots[1].rects[1]
  scene:clickStage(rect.x + 10, rect.y + 10)
  assert(built.player == 2 and built.champion == 1 and built.working == 1, "only your track is built again")
  assert(scene.slots[1].track ~= finished and finished.deinits == 1)
  assert(recorders.player.started, "the new run did not start")
  assert(scene.tracks[1] == scene.slots[1].track, "the timeline follows the new run")
end

local function testClickingARankedPlanPreviewsItAndClickingItAgainStops()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  scene.planHits = {slot = 3, seat = 1, frame = 189, hits = {{top = 400, bottom = 428, index = 2}}}
  scene:clickStage(consts.CANVAS_WIDTH - 20, 410)
  local preview = scene.preview
  assert(preview and preview.index == 2 and preview.frame == 189 and preview.slot == 3, "the clicked plan is previewed")
  assert(scene.selectedSlot == 3, "previewing keeps the stack selected")
  scene:clickStage(consts.CANVAS_WIDTH - 20, 410)
  assert(scene.preview == nil, "a second click goes back to the plan picked")
end

local function testTypedTextAndBackspaceEditTheOpenNoteOnly()
  local scene = newScene(puzzleItem())
  scene:openItem(puzzleItem())
  scene:onTextInput("x")
  assert(scene.note == "", "text typed with no note open went into it")
  scene:beginCut()
  scene:onTextInput("why ")
  scene:onTextInput("é?")
  scene:handleKey("backspace", false)
  assert(scene.note == "why é", scene.note)
  scene:handleKey("backspace", false)
  assert(scene.note == "why ", "backspace removes a whole character, left " .. scene.note)
  scene:onTextInput(string.rep("a", 300))
  assert(scene.note == "why ", "text past the note's limit was taken")
  scene:handleKey("escape", false)
end

local function testTouchesGoToThePaneTheyLandIn()
  local scene = newScene(puzzleItem())
  scene.tree:expand("missions")
  local y = TreeView.ROW_HEIGHT + 5
  scene:onTouch(50, y)
  scene:onRelease(50, y)
  assert(scene.tree.selectedId == "missions/cpu", tostring(scene.tree.selectedId))
  scene:openItem(puzzleItem())
  local scrubber = scene.transport.scrubber
  scene:onTouch(scrubber.x + scrubber.width / 2, scrubber.y + 2)
  scene:onDrag(scrubber.x + scrubber.width, scrubber.y + 2)
  scene:onRelease(scrubber.x + scrubber.width, scrubber.y + 2)
  assert(scene.timeline.frame == 100, "the scrubber did not take the drag, at " .. scene.timeline.frame)
  local rect = scene.slots[2].rects[1]
  scene:onTouch(rect.x + 10, rect.y + 10)
  scene:onRelease(rect.x + 10, rect.y + 10)
  assert(scene.selectedSlot == 2, "a touch on a stack selects it, selected " .. tostring(scene.selectedSlot))
end

local function testTheSceneRefusesToOpenWithoutTheWorkingCopysCpu()
  local withoutCpu = {roots = roots(puzzleItem()), treeStateFile = false}
  local ok = pcall(DebuggerScene, withoutCpu --[[@as DebuggerSceneOptions]])
  assert(not ok, "a debugger with no --cpu is refused rather than given a default working copy")
end

-- a stack that records the order it is drawn in, already at the game's scale
local function drawnStack(order)
  local stack = {gfxScale = 3, engine = {}}
  function stack:render() order[#order + 1] = "render" end
  function stack:renderEffects() order[#order + 1] = "effects" end
  function stack:drawMultibar() order[#order + 1] = "multibar" end
  return stack
end

local function testAStackIsDrawnWithItsCardsAndTheRouteOverThem()
  local scene = newScene(puzzleItem())
  local order = {}
  scene.findPausedPlan = function() return {route = {}} end
  scene.findRanking = function() return nil end
  scene.findPreview = function() return nil end
  local drawRouteOn = PlanOverlay.drawRouteOn
  PlanOverlay.drawRouteOn = function() order[#order + 1] = "route" end
  local slot, rect = {}, {seat = 1}
  local ok, err = pcall(scene.drawStack, scene, slot --[[@as DebuggerSlot]], rect --[[@as DebuggerSlotRect]], drawnStack(order), false)
  PlanOverlay.drawRouteOn = drawRouteOn
  assert(ok, err)
  local drawn = table.concat(order, ",")
  assert(string.find(drawn, "render,effects", 1, true), "the cards and pop effects are drawn over the stack: " .. drawn)
  assert(order[#order] == "route", "the route is drawn over everything: " .. drawn)
end

-- the text drawn over a route of one swap, each print with the color and font size it was drawn in
local function routePrints()
  local prints = {}
  local graphics = love.graphics
  local print, setColor, setFont = graphics.print, graphics.setColor, graphics.setFont
  local fontWithSize = GraphicsUtil.getGlobalFontWithSize
  local color, size, sizes = {1, 1, 1}, nil, {}
  GraphicsUtil.getGlobalFontWithSize = function(fontSize)
    local font = fontWithSize(fontSize)
    sizes[font] = fontSize
    return font
  end
  graphics.setColor = function(r, g, b, a) color = {r, g, b, a}; setColor(r, g, b, a) end
  graphics.setFont = function(font) size = sizes[font]; setFont(font) end
  graphics.print = function(text, x, y) prints[#prints + 1] = {text = text, x = x, y = y, color = color, size = size} end
  local plan = {frame = 0, route = {swaps = {{row = 2, col = 3}}, cursorPath = {}}}
  local ok, err = pcall(PlanOverlay.drawRoute, plan, {height = 12, clock = 0}, 0, 0, 3)
  graphics.print, graphics.setColor, graphics.setFont = print, setColor, setFont
  GraphicsUtil.getGlobalFontWithSize = fontWithSize
  assert(ok, err)
  return prints
end

local function testARouteNumberIsLargerThanThePanelText()
  for _, drawn in ipairs(routePrints()) do
    assert(drawn.size and drawn.size > 11, "the swap's number is drawn larger than the 11 point panel text, at " .. tostring(drawn.size))
  end
end

local function testARouteNumberHasABlackBorderTwoPixelsThickAllRound()
  local white, offsets = nil, {}
  local prints = routePrints()
  for _, drawn in ipairs(prints) do
    if drawn.color[1] == 1 and drawn.color[2] == 1 then
      white = drawn
    end
  end
  assert(white, "the number is drawn in the route's color")
  for _, drawn in ipairs(prints) do
    if drawn.color[1] == 0 and drawn.color[2] == 0 and drawn.color[3] == 0 then
      offsets[(drawn.x - white.x) .. "," .. (drawn.y - white.y)] = true
    end
  end
  for _, offset in ipairs({"-2,-2", "0,-2", "2,-2", "-2,0", "2,0", "-2,2", "0,2", "2,2"}) do
    assert(offsets[offset], "black is drawn " .. offset .. " from the number")
  end
end

testClickingARankedPlanPreviewsItAndClickingItAgainStops()
testAStackIsDrawnWithItsCardsAndTheRouteOverThem()
testARouteNumberIsLargerThanThePanelText()
testARouteNumberHasABlackBorderTwoPixelsThickAllRound()
testTheSceneRefusesToOpenWithoutTheWorkingCopysCpu()
testOpeningAnItemBuildsOneSlotPerTrackAndKeepsAFailureInItsSlot()
testTheWheelScrollsTheTreeUnderTheMouseAndStepsFramesElsewhere()
testOpenPathExpandsTheTreeAndOpensTheLeaf()
testThreeSlotsShareTheStageWithoutOverlapping()
testATwoSeatTrackFitsBothStacksInItsSlot()
testKeysGoToTheFocusedPaneFirstAndTabSwapsIt()
testSettledTracksBadgeTheItemInTheTree()
testAVersusResultNamesTheWinner()
testRerunRebuildsOnlyTheWorkingCopysTracks()
testEscapeWhileWritingANoteCancelsTheCutInsteadOfLeaving()
testACutWithNothingOpenSaysSo()
testClickingYourWaitingStackStartsItAndLivePlayKeepsTheKeys()
testTheWorkingCopyIsSelectedForThePlanPanel()
testEscapeWhileYouPlayStopsYourRunInsteadOfLeaving()
testARunThatIsNotSolvedIsNotSavedAsTheSolution()
testARunStillBeingPlayedIsNotSavedAsTheSolution()
testASolvedRunIsSavedAndARefusalSaysWhy()
testCutAndRerunAreRefusedWhileYouPlay()
testClosingAnItemReleasesEveryPlayback()
testClickingYourFinishedStackPlaysItAgain()
testThePlanPanelRunsTheFullHeightBesideTheTransport()
testTheStacksFillTheStageEdgeToEdge()
testTypedTextAndBackspaceEditTheOpenNoteOnly()
testTouchesGoToThePaneTheyLandIn()
TreeView.forgetSession()
