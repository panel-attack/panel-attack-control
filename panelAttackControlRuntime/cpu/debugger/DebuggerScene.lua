local class = require("common.lib.class")
local consts = require("common.engine.consts")
local logger = require("common.lib.logger")
local utf8 = require("common.lib.utf8Additions")
local input = require("client.src.inputManager")
local Scene = require("client.src.scenes.Scene")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local Telegraph = require("client.src.graphics.Telegraph")
local ModController = require("client.src.mods.ModController")
local TreeView = require("tools.panelAttackControlRuntime.cpu.debugger.TreeView")
local Transport = require("tools.panelAttackControlRuntime.cpu.debugger.Transport")
local DebuggerSurface = require("tools.panelAttackControlRuntime.cpu.debugger.DebuggerSurface")
local Catalog = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Catalog")
local Timeline = require("tools.panelAttackControlRuntime.cpu.debugger.Timeline")
local Track = require("tools.panelAttackControlRuntime.cpu.debugger.Track")
local Recorder = require("tools.panelAttackControlRuntime.cpu.debugger.Recorder")
local PlayerRecorder = require("tools.panelAttackControlRuntime.cpu.debugger.PlayerRecorder")
local Champion = require("tools.panelAttackControlRuntime.cpu.debugger.Champion")
local PlanOverlay = require("tools.panelAttackControlRuntime.cpu.debugger.PlanOverlay")
local PuzzleCut = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleCut")
local PuzzleQueue = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleQueue")

local TREE_WIDTH = 300
local TRANSPORT_HEIGHT = 110
local PLAN_WIDTH = 300
local TITLE_HEIGHT = 20
local HEADER_HEIGHT = 38
local PREVIEW_COLOR = {0.45, 0.85, 1, 1}
local SEAT_LABEL_HEIGHT = 16
local PAD = 8
local STACK_GAP = 10
-- a stack's frame in unscaled pixels, ClientStack.baseWidth and baseHeight
local STACK_WIDTH = 104
local STACK_HEIGHT = 204
-- stacks are drawn the way the game draws them, at its scale and in its places, then cut out and shrunk into their slots
local GAME_SCALE = 3
-- PlanOverlay.drawGhost draws 8 * scale pixel cells, 6 wide and 12 or more rows tall
local GHOST_SCALE = 2
local GHOST_HEIGHT = 14 * 8 * GHOST_SCALE + PAD
local GHOST_WIDTH = 6 * 8 * GHOST_SCALE + PAD
local NOTE_HEIGHT = 30
local NOTE_LIMIT = 200
local WHEEL_ROWS = 3
local TREE_STATE_FILE = "debuggerTree.txt"

-- keys that repeat while held, the rest fire once per press
local REPEATING_KEYS = {"up", "down", "left", "right", "pageup", "pagedown", "[", "]", "backspace"}

local CPU_PARTICIPANTS = {champion = true, working = true, entry = true}
local PARTICIPANT_LETTERS = {player = "Y", champion = "C", working = "W", recorded = "R", entry = "E"}
local OUTCOME_MARKS = {solved = "+", won = "+", lost = "-", draw = "=", timeout = "?"}

local TEXT_COLOR = {1, 1, 1, 1}
local DIM_COLOR = {0.7, 0.7, 0.7, 1}
local FAIL_COLOR = {1, 0.5, 0.5, 1}
local LIVE_COLOR = {0.5, 1, 0.6, 1}
local NOTE_FIELD_COLOR = {0.3, 0.3, 0.3, 0.7}
local NOTE_PLACEHOLDER = "Note for the cut: return saves it, escape cancels"
local NOTE_CURSOR_PERIOD = 0.5

---@class DebuggerSlotRect
---@field seat integer
---@field boxX number the stack and its multibar together, as cut from the game's drawing
---@field boxY number
---@field boxWidth number
---@field boxHeight number
---@field x number the stack's frame
---@field y number
---@field scale number the stack's scale on screen

-- One column of the stage: a track of the open item, or why it could not be built
---@class DebuggerSlot
---@field spec TrackSpec
---@field track Track?
---@field recorder (Recorder|PlayerRecorder)?
---@field failure string? why the track could not be built
---@field drawFailure string? why its stacks could not be drawn; they are not drawn again
---@field x number
---@field width number
---@field rects DebuggerSlotRect[] where each seat's stack is drawn

-- The CPU debugger's one screen: the catalog tree on the left, up to three tracks of the open item side
-- by side, the plan of a paused CPU track, and the transport bar underneath.
-- The scene lays out and draws all of it itself and takes the keys, the wheel and typed text straight from the input
-- manager and LÖVE; its only ui element is the surface that hands it the touches (see DebuggerSurface).
---@class DebuggerScene : Scene
---@field tree TreeView
---@field transport Transport
---@field timeline Timeline?
---@field item DebuggerItem?
---@field tracks Track[] the tracks the timeline follows, in slot order
---@field slots DebuggerSlot[]
---@field selectedSlot integer?
---@field selectedSeat integer
---@field keyboardFocus "tree"|"transport" which one gets the keys first
---@field note string the one-line note a cut is saved with, as typed so far
---@field noteOpen boolean
---@field badge string? the open item's badge as last set
---@field timelineError string? set when the timeline raised; it is not updated again until another item opens
---@field pendingOpen string? a tree id to open once the scene is shown
---@field previousLoveCallbacks table<string, function|false>? love.wheelmoved and love.textinput before the scene took
--- them, false for one there was none of; nil while the scene has not taken them
---@field touchedPane ("tree"|"transport"|"stage")? the pane the touch in progress landed in
---@field hasLeft boolean set once leave popped the scene
---@field championName string? the champion's entry, read once per opened item
---@field workingCpu string the folder under common/engine/computerPlayers the working copy plays
---@field modUsers table[] stacks whose characters the scene loaded, released when the item closes
---@overload fun(options: DebuggerSceneOptions): DebuggerScene
local DebuggerScene = class(
  ---@param self DebuggerScene
  ---@param options DebuggerSceneOptions
  function(self, options)
    options = options or {}
    self.workingCpu = assert(options.cpu, "the debugger needs the working copy's CPU, a folder under common/engine/computerPlayers")
    self.music = "none"
    self.item = nil
    self.timeline = nil
    self.tracks = {}
    self.slots = {}
    self.selectedSlot = nil
    self.selectedSeat = 1
    self.keyboardFocus = "tree"
    self.note = ""
    self.noteOpen = false
    self.pendingOpen = options.open
    self.previousLoveCallbacks = nil
    self.hasLeft = false
    self.modUsers = {}

    self.tree = TreeView({
      x = 0, y = 0, width = TREE_WIDTH, height = consts.CANVAS_HEIGHT,
      roots = options.roots or Catalog.roots(),
      stateFile = options.treeStateFile ~= false and (options.treeStateFile or TREE_STATE_FILE) or nil,
      onOpen = function(node)
        if node.item then
          self:openItem(node.item)
        end
      end,
    })

    self.transport = Transport({
      x = TREE_WIDTH, y = consts.CANVAS_HEIGHT - TRANSPORT_HEIGHT,
      width = consts.CANVAS_WIDTH - TREE_WIDTH, height = TRANSPORT_HEIGHT,
      onRerun = function() self:rerunWorkingCopy() end,
      onCut = function() self:beginCut() end,
      onSaveSolution = function() self:savePlayerSolution() end,
    })

    self.uiRoot:addChild(DebuggerSurface.create({
      onTouch = function(x, y) self:onTouch(x, y) end,
      onDrag = function(x, y) self:onDrag(x, y) end,
      onRelease = function(x, y) self:onRelease(x, y) end,
    }))
    self:setKeyboardFocus("tree")
  end,
  Scene
)
DebuggerScene.name = "DebuggerScene"

---@class DebuggerSceneOptions
---@field cpu string the folder under common/engine/computerPlayers the working copy plays
---@field open string? a TreeNode id to open once the scene is shown
---@field roots TreeNode[]? the tree's roots, Catalog.roots() when nil; for tests
---@field treeStateFile string|false? where the tree remembers its expansion; false for none

---@param focus "tree"|"transport"
function DebuggerScene:setKeyboardFocus(focus)
  self.keyboardFocus = focus
  self.tree.hasKeyboard = focus == "tree"
  self.transport.hasKeyboard = focus == "transport"
end

-- What a seat's player is called: an entry seat by the league entry it plays
---@param spec TrackSpec
---@param seat integer
---@return string
function DebuggerScene:participantName(spec, seat)
  local participant = spec.seats[seat]
  if participant == "entry" or participant == "recorded" then
    return spec.entries and spec.entries[seat] or (participant == "entry" and "Entry" or "Recorded")
  elseif participant == "player" then
    return "You"
  elseif participant == "working" then
    return "Working copy"
  elseif participant == "champion" then
    if not self.championName then
      local ok, champion = pcall(Champion.current)
      self.championName = ok and champion and champion.entry or "Champion"
    end
    return self.championName
  end
  return "Recorded"
end

-- A fresh track for one spec of the item: the replay file, the player live, or a CPU recording
---@param item DebuggerItem
---@param spec TrackSpec
---@param working string the folder under common/engine/computerPlayers the working copy plays
---@return Track track
---@return (Recorder|PlayerRecorder)? recorder
function DebuggerScene.buildTrack(item, spec, working)
  if item.kind == "replay" then
    return Track(spec, item.replayPath), nil
  end
  assert(item.buildMatch, "item " .. tostring(item.id) .. " has no buildMatch")
  local setup = item.buildMatch(spec)
  local recorder
  if spec.seats[1] == "player" then
    recorder = PlayerRecorder(spec, setup)
  else
    recorder = Recorder(spec, setup, nil, working)
  end
  return Track(spec, recorder), recorder
end

-- Builds one slot through self.buildTrack, which tests replace, keeping an error as its failure
---@param item DebuggerItem
---@param spec TrackSpec
---@return DebuggerSlot
function DebuggerScene:buildSlot(item, spec)
  local slot = {spec = spec, rects = {}, x = 0, width = 0}
  local ok, track, recorder = pcall(self.buildTrack, item, spec, self.workingCpu)
  if ok then
    slot.track = track
    slot.recorder = recorder
  else
    slot.failure = tostring(track)
    logger.error("debugger: track " .. tostring(spec.name) .. " of " .. tostring(item.id) .. " failed: " .. slot.failure)
  end
  return slot
end

-- The tracks of the slots that were built, in slot order
function DebuggerScene:collectTracks()
  local tracks = self.tracks
  for i = #tracks, 1, -1 do
    tracks[i] = nil
  end
  for _, slot in ipairs(self.slots) do
    if slot.track then
      tracks[#tracks + 1] = slot.track
    end
  end
end

-- The first slot and seat a CPU plays, for the plan panel to follow until the player picks another
function DebuggerScene:selectFirstCpuSeat()
  self.selectedSlot = #self.slots > 0 and 1 or nil
  self.selectedSeat = 1
  for slotIndex, slot in ipairs(self.slots) do
    for seat, participant in ipairs(slot.spec.seats) do
      if participant == "working" then
        self.selectedSlot = slotIndex
        self.selectedSeat = seat
        return
      end
    end
  end
  for slotIndex, slot in ipairs(self.slots) do
    for seat, participant in ipairs(slot.spec.seats) do
      if CPU_PARTICIPANTS[participant] then
        self.selectedSlot = slotIndex
        self.selectedSeat = seat
        return
      end
    end
  end
end

-- Builds the item's tracks, a recorder for each CPU track and a live one for the player, and a timeline over them
---@param item DebuggerItem
function DebuggerScene:openItem(item)
  self:closeItem()
  self.item = item
  for _, spec in ipairs(item.tracks or {}) do
    self.slots[#self.slots + 1] = self:buildSlot(item, spec)
  end
  self:collectTracks()
  self.timeline = Timeline(self.tracks)
  self.transport:setTimeline(self.timeline)
  self.transport:setStatus(nil)
  self.tree:setOpen(item.id)
  self:selectFirstCpuSeat()
  self:setKeyboardFocus("transport")
  self:layout()
end

-- Expands the tree down to id and opens its item
---@param id string
---@return boolean opened
function DebuggerScene:openPath(id)
  local node = self.tree:expand(id)
  if node and node.item then
    self:openItem(node.item)
    return true
  end
  self.transport:setStatus("Nothing in the tree at " .. id)
  return false
end

-- Closes the open item: releases every slot's playback match and the characters loaded for it
function DebuggerScene:closeItem()
  for _, slot in ipairs(self.slots) do
    if slot.track then
      slot.track:deinit()
    end
  end
  self.item = nil
  self.slots = {}
  self.tracks = {}
  self.timeline = nil
  self.timelineError = nil
  self.badge = nil
  self.championName = nil
  self.selectedSlot = nil
  self:releaseCharacters()
  self.transport:setTimeline(nil)
  self.tree:setOpen(nil)
end

---@param slot DebuggerSlot
---@return boolean
local function playsWorkingCopy(slot)
  for _, participant in ipairs(slot.spec.seats) do
    if participant == "working" then
      return true
    end
  end
  return false
end

-- Says so and returns true while the player is playing, for the actions that would take their keys or their board
---@param action string what was refused, for the status line
---@return boolean refused
function DebuggerScene:refuseWhilePlaying(action)
  if not self:isPlayingLive() then
    return false
  end
  self.transport:setStatus(action .. " waits until your run is over; escape stops it")
  return true
end

-- Replaces the slot at index with a fresh build of its spec, releasing the old one's playback
---@param index integer
---@return DebuggerSlot
function DebuggerScene:rebuildSlot(index)
  local old = self.slots[index]
  if old.track then
    old.track:deinit()
  end
  self.slots[index] = self:buildSlot(self.item, old.spec)
  self:collectTracks()
  return self.slots[index]
end

-- Reloads the working copy's Lua and records its tracks again
function DebuggerScene:rerunWorkingCopy()
  if self:refuseWhilePlaying("Re-running the working copy") then
    return
  end
  if not self.item or self.item.kind == "replay" then
    self.transport:setStatus("Nothing open that the working copy plays")
    return
  end
  local ok, err = pcall(Champion.reloadWorkingCopy, self.workingCpu)
  if not ok then
    self.transport:setStatus("Reloading the working copy failed: " .. tostring(err))
    return
  end
  local count = 0
  for i, slot in ipairs(self.slots) do
    if playsWorkingCopy(slot) then
      self:rebuildSlot(i)
      count = count + 1
    end
  end
  self.timelineError = nil
  self.badge = nil
  if self.timeline then
    self.timeline:seek(self.timeline.frame)
  end
  self:layout()
  self.transport:setStatus(string.format("Recording the working copy again (%d track%s)", count, count == 1 and "" or "s"))
end

-- Reads the catalog again, so puzzles added to BuiltMissions.json since it was read show in the tree
function DebuggerScene:reloadCatalog()
  local ok, err = pcall(function()
    Catalog.reload()
    self.tree:setRoots(Catalog.roots())
  end)
  self.transport:setStatus(ok and "Catalog read again" or ("Reading the catalog failed: " .. tostring(err)))
end

-- Pauses and opens the note field for a cut
function DebuggerScene:beginCut()
  if self:refuseWhilePlaying("Cutting a puzzle") then
    return
  end
  if not self.item or not self.timeline then
    self.transport:setStatus("Open something before cutting a puzzle")
    return
  end
  self.timeline:pause()
  self.noteOpen = true
  self.note = ""
  love.keyboard.setTextInput(true)
end

-- Hides the cut note and gives the keys back
function DebuggerScene:closeNote()
  if self.noteOpen then
    self.noteOpen = false
    love.keyboard.setTextInput(false)
  end
end

-- Adds typed text to the open note, up to its limit
---@param text string
function DebuggerScene:onTextInput(text)
  if self.noteOpen and not self.hasLeft and utf8.len(self.note) + utf8.len(text) <= NOTE_LIMIT then
    self.note = self.note .. text
  end
end

-- Writes a draft of the paused board of the selected track and seat to the agent's puzzle queue
---@param note string
---@return string? path
function DebuggerScene:cutPuzzle(note)
  local slot = self.selectedSlot and self.slots[self.selectedSlot]
  if not self.item or not self.timeline or not slot or not slot.track then
    self.transport:setStatus("Select a stack to cut a puzzle from")
    return nil
  end
  self.timeline:pause()
  local frame = self.timeline.frame
  local ok, draft = pcall(PuzzleCut.cut, self.item, slot.track, frame, self.selectedSeat, note or "")
  if not ok or not draft then
    self.transport:setStatus("Cut failed: " .. tostring(draft))
    return nil
  end
  local written, path = pcall(PuzzleQueue.writeDraft, draft)
  if not written or not path then
    self.transport:setStatus("Writing the cut failed: " .. tostring(path))
    return nil
  end
  self.transport:setStatus(string.format("Cut frame %d of %s to %s", frame, slot.spec.name, string.match(path, "[^/]+$") or path))
  logger.info("debugger: cut " .. path)
  return path
end

---@return DebuggerSlot?
function DebuggerScene:playerSlot()
  for _, slot in ipairs(self.slots) do
    if slot.spec.seats[1] == "player" then
      return slot
    end
  end
  return nil
end

-- Saves the player's recorded run as the open puzzle's solution, only once it is over and solved the puzzle
---@return boolean saved
function DebuggerScene:savePlayerSolution()
  local slot = self:playerSlot()
  if not self.item or self.item.kind ~= "puzzle" or not slot or not slot.recorder or not slot.track then
    self.transport:setStatus("Only a puzzle you played here can be saved as a solution")
    return false
  end
  if slot.track.status ~= "ready" then
    self.transport:setStatus(slot.track.status == "live" and "Finish or stop your run before saving it" or "Play the puzzle first")
    return false
  end
  local outcome = slot.track.result and slot.track.result.outcome
  if outcome ~= "solved" then
    self.transport:setStatus("Only a solved run is saved; this one ended " .. tostring(outcome))
    return false
  end
  local ok, solution = pcall(slot.recorder.solution, slot.recorder)
  if not ok or not solution then
    self.transport:setStatus(ok and "Play the puzzle first" or ("Reading your run failed: " .. tostring(solution)))
    return false
  end
  local called, saved, problem = pcall(PuzzleQueue.saveSolution, self.item.source, solution)
  if not called or not saved then
    self.transport:setStatus("The solution was not saved: " .. tostring(called and problem or saved))
    return false
  end
  self.transport:setStatus("Saved your run as the solution of " .. tostring(self.item.title))
  return true
end

-- Gives love.wheelmoved and love.textinput back to whoever had them before the scene took them
function DebuggerScene:restoreLoveCallbacks()
  if self.previousLoveCallbacks then
    love.wheelmoved = self.previousLoveCallbacks.wheelmoved or nil
    love.textinput = self.previousLoveCallbacks.textinput or nil
    self.previousLoveCallbacks = nil
  end
end

-- Closes the open item and pops the scene
function DebuggerScene:leave()
  self:closeNote()
  self:closeItem()
  self:restoreLoveCallbacks()
  self.hasLeft = true
  GAME.navigationStack:pop()
end

-- Sets love[name] to run the handler and then whatever love[name] was
---@param name string
---@param handler function
---@return function|false previous what love[name] was, false for nothing
local function wrapLoveCallback(name, handler)
  local previous = love[name]
  love[name] = function(...)
    handler(...)
    if previous then
      previous(...)
    end
  end
  return previous or false
end

-- Takes love.wheelmoved and love.textinput while the scene is up: the wheel scrolls the tree or steps frames, and
-- typed text goes into the cut's note
function DebuggerScene:takeLoveCallbacks()
  if self.previousLoveCallbacks then
    return
  end
  self.previousLoveCallbacks = {
    wheelmoved = wrapLoveCallback("wheelmoved", function(_, y) self:onWheel(y) end),
    textinput = wrapLoveCallback("textinput", function(text) self:onTextInput(text) end),
  }
end

---@param amount number positive when the wheel turns up
function DebuggerScene:onWheel(amount)
  if self.hasLeft then
    return
  end
  if input.mouse.x < TREE_WIDTH then
    self.tree:scroll(-amount * WHEEL_ROWS)
  elseif self.timeline then
    self.timeline:step(amount > 0 and -1 or 1)
  end
end

---@return boolean
function DebuggerScene:isPlayingLive()
  for _, slot in ipairs(self.slots) do
    if slot.track and slot.track.status == "live" then
      return true
    end
  end
  return false
end

-- Ends the player's live run where it is, keeping what they played so far
function DebuggerScene:stopPlaying()
  for _, slot in ipairs(self.slots) do
    if slot.track and slot.track.status == "live" and slot.recorder and slot.recorder.stop then
      slot.recorder:stop()
      slot.track:readSource()
    end
  end
  self.transport:setStatus("Stopped your run; escape again leaves the debugger")
end

---@return string[] the keys that fire this frame, held keys repeating
local function firedKeys()
  local keys = {}
  local seen = {}
  for key in pairs(input.allKeys.isDown) do
    keys[#keys + 1] = key
    seen[key] = true
  end
  for _, key in ipairs(REPEATING_KEYS) do
    if not seen[key] and input.allKeys.isPressed[key] and input:isPressedWithRepeat(key, nil, nil, input.allKeys) then
      keys[#keys + 1] = key
    end
  end
  return keys
end

---@param key string
---@return boolean used
function DebuggerScene:handleNoteKey(key)
  if key == "return" or key == "kpenter" then
    local note = self.note
    self:closeNote()
    self:cutPuzzle(note)
  elseif key == "backspace" then
    local lastCharacter = utf8.offset(self.note, -1)
    if lastCharacter then
      self.note = string.sub(self.note, 1, lastCharacter - 1)
    end
  elseif key == "escape" then
    self:closeNote()
    self.transport:setStatus("Cut cancelled")
  end
  return true
end

-- Routes one key: the note while it is open, escape leaves, tab swaps focus, f5 rereads the catalog,
-- then the focused pane first
---@param key string a love key name
---@param shift boolean? whether shift is held, read from the input manager when nil
function DebuggerScene:handleKey(key, shift)
  if self.noteOpen then
    self:handleNoteKey(key)
    return
  end
  if self:isPlayingLive() then
    if key == "escape" then
      self:stopPlaying()
    end
    return
  end
  if key == "escape" then
    self:leave()
    return
  end
  if key == "tab" then
    self:setKeyboardFocus(self.keyboardFocus == "tree" and "transport" or "tree")
    return
  end
  if key == "f5" then
    self:reloadCatalog()
    return
  end
  if self.keyboardFocus == "tree" then
    if not self.tree:handleKey(key) then
      self.transport:handleKey(key, shift)
    end
  elseif not self.transport:handleKey(key, shift) then
    self.tree:handleKey(key)
  end
end

-- Hands each key fired this frame to handleKey
function DebuggerScene:handleKeys()
  for _, key in ipairs(firedKeys()) do
    self:handleKey(key)
    if self.hasLeft then
      return
    end
  end
end

-- The pane a canvas point is in: the tree, the transport, or the stage around them, which holds the plan panel
---@param x number
---@param y number
---@return "tree"|"transport"|"stage"
function DebuggerScene:paneAt(x, y)
  if x < TREE_WIDTH then
    return "tree"
  end
  local transport = self.transport
  if x >= transport.x and x < transport.x + transport.width and y >= transport.y and y < transport.y + transport.height then
    return "transport"
  end
  return "stage"
end

-- Hands a touch to the pane it lands in, which also gets its drags and its release
---@param x number
---@param y number
function DebuggerScene:onTouch(x, y)
  self.touchedPane = self:paneAt(x, y)
  if self.touchedPane == "tree" then
    self.tree:onTouch(x, y)
  elseif self.touchedPane == "transport" then
    self.transport:onTouch(x, y)
  else
    self:clickStage(x, y)
  end
end

---@param x number
---@param y number
function DebuggerScene:onDrag(x, y)
  if self.touchedPane == "transport" then
    self.transport:onDrag(x, y)
  end
end

---@param x number
---@param y number
function DebuggerScene:onRelease(x, y)
  if self.touchedPane == "tree" then
    self.tree:onRelease(x, y)
  elseif self.touchedPane == "transport" then
    self.transport:onRelease(x, y)
  end
  self.touchedPane = nil
end

-- A click gives the keys to the pane it lands in
function DebuggerScene:followMouseFocus()
  if input.mouse.isDown[1] and not self.noteOpen then
    self:setKeyboardFocus(input.mouse.x < TREE_WIDTH and "tree" or "transport")
  end
end

---@return boolean
function DebuggerScene:showsPlanPanel()
  for _, slot in ipairs(self.slots) do
    for _, participant in ipairs(slot.spec.seats) do
      if CPU_PARTICIPANTS[participant] then
        return true
      end
    end
  end
  return false
end

-- The stage's area: right of the tree, above the transport, left of the plan panel when there is one
---@return number x
---@return number y
---@return number width
---@return number height
function DebuggerScene:stageArea()
  local width = consts.CANVAS_WIDTH - TREE_WIDTH
  if self:showsPlanPanel() then
    width = width - PLAN_WIDTH
  end
  return TREE_WIDTH, 0, width, consts.CANVAS_HEIGHT - TRANSPORT_HEIGHT
end

-- The cut before any stack is drawn: a stack and a multibar as wide as the theme's offset, on the first player's side
---@return DebuggerCut
local function defaultCut()
  local bar = math.abs(themes[config.theme].healthbar_frame_Pos[1])
  return {width = STACK_WIDTH * GAME_SCALE + bar, height = STACK_HEIGHT * GAME_SCALE, stackX = {bar}, stackY = 0}
end

-- Where the stack's frame is inside its box, for clicks, the selection and its name
---@param rect DebuggerSlotRect
---@param stackX number game pixels from the cut's left to the stack frame
---@param stackY number
---@param factor number screen pixels per game pixel
local function placeStack(rect, stackX, stackY, factor)
  rect.x, rect.y, rect.scale = rect.boxX + stackX * factor, rect.boxY + stackY * factor, factor * GAME_SCALE
end

---@class DebuggerCut what is cut out of the game's drawing for each stack, in game pixels
---@field width number
---@field height number
---@field stackX number[] by seat, from the cut's left to the stack frame
---@field stackY number

-- Splits the stage edge to edge into one column per slot and fits each slot's stacks side by side in it, each with
-- its multibar, at the size the game draws them (self.cut, measured when they are first drawn)
function DebuggerScene:layout()
  local stageX, stageY, stageWidth, stageHeight = self:stageArea()
  self.transport:setWidth(stageWidth)
  local cut = self.cut or defaultCut()
  local count = math.max(1, #self.slots)
  local slotWidth = (stageWidth - PAD * 2 - (count - 1) * STACK_GAP) / count
  for i, slot in ipairs(self.slots) do
    slot.x = stageX + PAD + (i - 1) * (slotWidth + STACK_GAP)
    slot.width = slotWidth
    local seats = #slot.spec.seats
    local seatLabel = seats > 1 and SEAT_LABEL_HEIGHT or 0
    local top = stageY + TITLE_HEIGHT + HEADER_HEIGHT + PAD
    local availableHeight = stageHeight - TITLE_HEIGHT - HEADER_HEIGHT - seatLabel - PAD * 2
    local factor = math.min(availableHeight / cut.height, (slotWidth - (seats - 1) * STACK_GAP) / (seats * cut.width))
    local boxWidth = cut.width * factor
    local x = slot.x + (slotWidth - seats * boxWidth - (seats - 1) * STACK_GAP) / 2
    slot.rects = {}
    for seat = 1, seats do
      local rect = {seat = seat, boxX = x, boxY = top, boxWidth = boxWidth, boxHeight = cut.height * factor}
      placeStack(rect, cut.stackX[seat] or cut.stackX[1], cut.stackY, factor)
      slot.rects[seat] = rect
      x = x + boxWidth + STACK_GAP
    end
  end
end

-- The slot index and seat whose stack column contains the point
---@param x number
---@param y number
---@return integer? slotIndex
---@return integer? seat
function DebuggerScene:hitStack(x, y)
  for slotIndex, slot in ipairs(self.slots) do
    if x >= slot.x and x < slot.x + slot.width then
      for _, rect in ipairs(slot.rects) do
        if x >= rect.boxX and x <= rect.boxX + rect.boxWidth then
          return slotIndex, rect.seat
        end
      end
      return slotIndex, 1
    end
  end
  return nil, nil
end

-- Selects the stack clicked; a click on the player's track starts it, built again first when their last run is over
---@param x number
---@param y number
function DebuggerScene:clickStage(x, y)
  self:setKeyboardFocus("transport")
  if x >= consts.CANVAS_WIDTH - PLAN_WIDTH then
    self:clickPlanPanel(y)
    return
  end
  if y >= consts.CANVAS_HEIGHT - TRANSPORT_HEIGHT then
    return
  end
  local slotIndex, seat = self:hitStack(x, y)
  if not slotIndex then
    return
  end
  self.selectedSlot = slotIndex
  self.selectedSeat = seat or 1
  local slot = self.slots[slotIndex]
  if slot.spec.seats[1] ~= "player" then
    return
  end
  if slot.track and (slot.track.status == "ready" or slot.track.status == "failed") then
    slot = self:rebuildSlot(slotIndex)
    self.timelineError = nil
  end
  if slot.recorder and slot.track and slot.track.status == "waiting" then
    local ok, err = pcall(slot.recorder.start, slot.recorder)
    self.transport:setStatus(ok and "Playing: your keys drive the stack, escape stops" or ("Starting failed: " .. tostring(err)))
  end
end

-- Previews the ranked plan clicked in the plan panel, or goes back to the plan picked when it is clicked again
---@param y number
function DebuggerScene:clickPlanPanel(y)
  local shown = self.planHits
  if not shown then
    return
  end
  for _, hit in ipairs(shown.hits) do
    if y >= hit.top and y < hit.bottom then
      local preview = self.preview
      if preview and preview.slot == shown.slot and preview.seat == shown.seat and preview.frame == shown.frame
         and preview.index == hit.index then
        self.preview = nil
      else
        self.preview = {slot = shown.slot, seat = shown.seat, frame = shown.frame, index = hit.index}
      end
      return
    end
  end
end

---@param result TrackResult
---@param slot DebuggerSlot
---@return string
function DebuggerScene:resultText(result, slot)
  if result.winnerSeat and #slot.spec.seats > 1 then
    return string.format("%s won f%d", self:participantName(slot.spec, result.winnerSeat), result.frame or 0)
  end
  return string.format("%s f%d", tostring(result.outcome), result.frame or 0)
end

-- The status line under a slot's name and its colour
---@param slot DebuggerSlot
---@return string
---@return number[]
function DebuggerScene:slotStatus(slot)
  if slot.failure then
    return "failed: " .. slot.failure, FAIL_COLOR
  end
  local track = slot.track
  if not track then
    return "", DIM_COLOR
  end
  if track.status == "failed" then
    return "failed: " .. tostring(track.failure), FAIL_COLOR
  elseif track.status == "waiting" then
    if slot.spec.seats[1] == "player" then
      return "click the stack to play", LIVE_COLOR
    end
    return "waiting", DIM_COLOR
  elseif track.status == "recording" then
    if track.expectedFrames and track.expectedFrames > 0 then
      return string.format("recording %d%%", math.floor(100 * track.recordedFrames / track.expectedFrames)), DIM_COLOR
    end
    return string.format("recording f%d", track.recordedFrames), DIM_COLOR
  elseif track.status == "live" then
    return string.format("playing f%d", track.recordedFrames), LIVE_COLOR
  elseif track.result then
    return self:resultText(track.result, slot), TEXT_COLOR
  end
  return string.format("ready, %d frames", track.frameCount or track.recordedFrames), TEXT_COLOR
end

-- The open item's badge from its settled tracks, e.g. "Y+ C- W+", or "W won" for a two-seat track
---@return string?
function DebuggerScene:badgeText()
  local parts = {}
  for _, slot in ipairs(self.slots) do
    local result = slot.track and slot.track.result
    if result then
      local seats = slot.spec.seats
      if #seats > 1 then
        local winner = result.winnerSeat and seats[result.winnerSeat]
        if winner == "entry" or winner == "recorded" then
          parts[#parts + 1] = self:participantName(slot.spec, result.winnerSeat) .. " won"
        else
          parts[#parts + 1] = winner and ((PARTICIPANT_LETTERS[winner] or "?") .. " won") or tostring(result.outcome)
        end
      else
        parts[#parts + 1] = (PARTICIPANT_LETTERS[seats[1]] or "?") .. (OUTCOME_MARKS[result.outcome] or "?")
      end
    end
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, " ")
end

-- Sets the open item's badge in the catalog and the tree when its tracks settle differently
function DebuggerScene:updateBadge()
  if not self.item then
    return
  end
  local badge = self:badgeText()
  if badge and badge ~= self.badge then
    self.badge = badge
    Catalog.setBadge(self.item.id, badge)
    self.tree:setBadge(self.item.id, badge)
  end
end

-- Advances the timeline; an error pauses it and is shown instead of ending the game
---@param dt number
function DebuggerScene:updateTimeline(dt)
  if not self.timeline or self.timelineError then
    return
  end
  local ok, err = pcall(self.timeline.update, self.timeline, dt)
  if not ok then
    self.timelineError = tostring(err)
    logger.error("debugger: timeline failed: " .. self.timelineError)
    self.transport:setStatus("Playback stopped: " .. self.timelineError)
  end
end

-- Opens a pending item, routes the mouse and keys, then advances the timeline and lays out the panes
---@param dt number
function DebuggerScene:update(dt)
  self:takeLoveCallbacks()
  if self.pendingOpen then
    local id = self.pendingOpen
    self.pendingOpen = nil
    self:openPath(id)
  end
  self:followMouseFocus()
  self:handleKeys()
  if self.hasLeft then
    return
  end
  self:updateTimeline(dt)
  self:updateBadge()
  self:layout()
  self.transport:update()
end

---@param slot DebuggerSlot
---@param seat integer
---@return boolean
local function isCpuSeat(slot, seat)
  return CPU_PARTICIPANTS[slot.spec.seats[seat]] == true
end

-- The plan to show for a seat: only while paused, only for a CPU seat
---@param slot DebuggerSlot
---@param seat integer
---@return PlanFrame?
function DebuggerScene:pausedPlan(slot, seat)
  if not self.timeline or not self.timeline.paused or not slot.track or not isCpuSeat(slot, seat) then
    return nil
  end
  local ok, plan = pcall(slot.track.planAt, slot.track, self.timeline.frame, seat)
  return ok and plan or nil
end

-- The decision whose ranking the panel lists for a plan: the plan itself when it was decided, else the last one before it
---@param slot DebuggerSlot
---@param seat integer
---@param plan PlanFrame
---@return PlanFrame? ranking
---@return boolean ranks whether this CPU records its ranking at all
function DebuggerScene:rankingFor(slot, seat, plan)
  if plan.decided then
    return plan, true
  end
  local ok, decision, ranks = pcall(slot.track.decisionAt, slot.track, self.timeline.frame, seat)

  return ok and decision or nil, ok and ranks or false
end

-- The ranked plan the player clicked, drawn as a plan, while the ranking it came from is still the one shown
---@param slotIndex integer
---@param seat integer
---@param ranking PlanFrame?
---@return PlanFrame? preview
---@return integer? index
function DebuggerScene:previewFor(slotIndex, seat, ranking)
  local preview = self.preview
  if not preview or not ranking or preview.slot ~= slotIndex or preview.seat ~= seat or preview.frame ~= ranking.frame then
    return nil, nil
  end
  local alternative = ranking.alternatives and ranking.alternatives[preview.index]

  return alternative and PlanOverlay.previewOf(alternative, ranking), alternative and preview.index
end

-- Loads a stack's character before its first draw; a match built outside a battle room has not loaded it
---@param stack table PlayerStack
function DebuggerScene:loadCharacter(stack)
  if stack.character and not stack.character.fullyLoaded then
    ModController:loadModFor(stack.character, stack, true)
    self.modUsers[#self.modUsers + 1] = stack
  end
end

function DebuggerScene:releaseCharacters()
  for _, stack in ipairs(self.modUsers) do
    ModController:releaseModsFor(stack)
  end
  self.modUsers = {}
end

-- Draws one stack of a slot where layout put it, with its cards and pop effects, and the plan's route over all of it while paused
---@param slot DebuggerSlot
---@param rect DebuggerSlotRect
---@param stack table PlayerStack
---@param matchEnded boolean
function DebuggerScene:drawStack(slot, rect, stack, matchEnded)
  self:loadCharacter(stack)
  if stack.gfxScale ~= GAME_SCALE then
    stack.gfxScale = GAME_SCALE
    stack:moveForRenderIndex(stack.renderIndex or rect.seat)
  end
  stack:render(matchEnded, 0, 0)
  stack:renderEffects()
  stack:drawMultibar()
  if stack.garbageTarget then
    Telegraph:render(stack, stack.garbageTarget)
  end
  local plan = self:pausedPlan(slot, rect.seat)
  if plan then
    local preview = self:previewFor(self:slotIndexOf(slot), rect.seat, self:rankingFor(slot, rect.seat, plan))
    PlanOverlay.drawRouteOn(preview or plan, stack)
  end
end

-- The box around a stack and its multibar as the game draws them, from the same offsets the game draws them at
---@param stack table PlayerStack at the game's scale and place
---@return number x
---@return number y
---@return number width
---@return number height
local function cutOf(stack)
  local theme = themes[config.theme]
  local frame = stack.assets.multibar.frameAbsolute
  local frameScale = theme.healthbar_frame_Scale * (stack.gfxScale / GAME_SCALE)
  local shift = stack.multiplication > 0 and 1 or 0
  local barX = stack:labelOriginXWithOffset(theme.healthbar_frame_Pos, frameScale, false, frame:getWidth(), shift, false)
  local barY = stack:elementOriginYWithOffset(theme.healthbar_frame_Pos, false)
  local stackX, stackY = stack.frameOriginX * stack.gfxScale, stack.frameOriginY * stack.gfxScale
  local left, top = math.min(stackX, barX), math.min(stackY, barY)
  local right = math.max(stackX + stack:canvasWidth(), barX + frame:getWidth() * frameScale)
  local bottom = math.max(stackY + stack:canvasHeight(), barY + frame:getHeight() * frameScale)
  return left, top, right - left, bottom - top
end

-- Cuts a stack and its multibar out of the game-sized canvas and draws them shrunk into the rect's box; a cut of a
-- new size lays the stage out again for it
---@param rect DebuggerSlotRect
---@param stack table PlayerStack
function DebuggerScene:blitStack(rect, stack)
  local x, y, width, height = cutOf(stack)
  local cut = self.cut or defaultCut()
  local index = rect.seat
  local stackX, stackY = stack.frameOriginX * GAME_SCALE - x, stack.frameOriginY * GAME_SCALE - y
  if cut.width ~= width or cut.height ~= height or cut.stackX[index] ~= stackX or cut.stackY ~= stackY then
    cut.width, cut.height, cut.stackX[index], cut.stackY = width, height, stackX, stackY
    self.cut = cut
    self:layout()
  end
  local quad = love.graphics.newQuad(x, y, width, height, self.stackCanvas:getDimensions())
  love.graphics.draw(self.stackCanvas, quad, rect.boxX, rect.boxY, 0, rect.boxWidth / width)
  quad:release()
  placeStack(rect, stackX, stackY, rect.boxWidth / width)
end

-- Draws a slot's stacks; a drawing error is kept as the slot's drawFailure and the graphics state put back
---@param slot DebuggerSlot
function DebuggerScene:drawSlotStacks(slot)
  if slot.drawFailure or not slot.track then
    return
  end
  local clientMatch = slot.track:clientMatch()
  if not clientMatch or not clientMatch.stacks then
    return
  end
  local depth = love.graphics.getStackDepth()
  self.stackCanvas = self.stackCanvas or love.graphics.newCanvas(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT)
  local previousCanvas = love.graphics.getCanvas()
  local ok, err = pcall(function()
    local matchEnded = clientMatch.engine and clientMatch.engine.ended or false
    local drawn = {}
    love.graphics.setCanvas(self.stackCanvas)
    love.graphics.clear(0, 0, 0, 0)
    for _, rect in ipairs(slot.rects) do
      local stack = clientMatch.stacks[rect.seat]
      if stack and (stack.player or stack.engine.healthEngine) then
        self:drawStack(slot, rect, stack, matchEnded)
        drawn[#drawn + 1] = {rect, stack}
      end
    end
    love.graphics.setCanvas(previousCanvas)
    GraphicsUtil.setColor(1, 1, 1, 1)
    for _, pair in ipairs(drawn) do
      self:blitStack(pair[1], pair[2])
    end
  end)
  love.graphics.setCanvas(previousCanvas)
  if not ok then
    while love.graphics.getStackDepth() > depth do
      love.graphics.pop()
    end
    love.graphics.setScissor()
    slot.drawFailure = tostring(err)
    logger.error("debugger: drawing " .. slot.spec.name .. " failed: " .. slot.drawFailure)
  end
  GraphicsUtil.setColor(1, 1, 1, 1)
end

---@param slot DebuggerSlot
---@param slotIndex integer
function DebuggerScene:drawSlot(slot, slotIndex)
  local headerY = TITLE_HEIGHT
  local limit = slot.width - PAD * 2
  GraphicsUtil.printf(slot.spec.name, slot.x + PAD, headerY, limit, "center", TEXT_COLOR)
  local status, color = self:slotStatus(slot)
  if slot.drawFailure then
    status, color = "drawing failed: " .. slot.drawFailure, FAIL_COLOR
  end
  GraphicsUtil.printf(status, slot.x + PAD, headerY + 16, limit, "center", color)
  self:drawSlotStacks(slot)
  for _, rect in ipairs(slot.rects) do
    if #slot.spec.seats > 1 then
      local name = self:participantName(slot.spec, rect.seat)
      GraphicsUtil.printf(name, rect.boxX, rect.boxY + rect.boxHeight + 2, rect.boxWidth, "center", DIM_COLOR)
    end
    if slotIndex == self.selectedSlot and rect.seat == self.selectedSeat then
      GraphicsUtil.drawRectangle("line", rect.boxX - 2, rect.boxY - 2, rect.boxWidth + 4, rect.boxHeight + 4, 0.4, 0.6, 1, 1)
    end
  end
  GraphicsUtil.setColor(1, 1, 1, 1)
end

---@param slot DebuggerSlot
---@return integer?
function DebuggerScene:slotIndexOf(slot)
  for index, candidate in ipairs(self.slots) do
    if candidate == slot then
      return index
    end
  end
  return nil
end

-- The client stack of the selected seat in a slot, nil until its match is built
---@param slot DebuggerSlot
---@return table?
function DebuggerScene:selectedStack(slot)
  local clientMatch = slot.track and slot.track:clientMatch()

  return clientMatch and clientMatch.stacks and clientMatch.stacks[self.selectedSeat]
end

-- The plan panel on the right: the selected CPU seat's plan while paused
function DebuggerScene:drawPlanPanel()
  local x = consts.CANVAS_WIDTH - PLAN_WIDTH
  local height = consts.CANVAS_HEIGHT
  GraphicsUtil.drawRectangle("fill", x, 0, PLAN_WIDTH, height, 0, 0, 0, 0.45)
  local slot = self.selectedSlot and self.slots[self.selectedSlot]
  local textX, limit = x + PAD, PLAN_WIDTH - PAD * 2
  if not slot or not isCpuSeat(slot, self.selectedSeat) then
    GraphicsUtil.printf("Click a CPU stack to read its plan", textX, PAD, limit, "left", DIM_COLOR)
    return
  end
  local title = slot.spec.name
  if #slot.spec.seats > 1 then
    title = title .. ": " .. self:participantName(slot.spec, self.selectedSeat)
  end
  GraphicsUtil.printf("Plan of " .. title, textX, PAD, limit, "left", TEXT_COLOR)
  if not self.timeline.paused then
    GraphicsUtil.printf("Pause to read the plan", textX, PAD + 20, limit, "left", DIM_COLOR)
    return
  end
  local plan = self:pausedPlan(slot, self.selectedSeat)
  if not plan then
    GraphicsUtil.printf("No plan recorded by frame " .. self.timeline.frame, textX, PAD + 20, limit, "left", DIM_COLOR)
    return
  end
  local top = PAD + 44
  local ranking, ranks = self:rankingFor(slot, self.selectedSeat, plan)
  local preview, previewIndex = self:previewFor(self.selectedSlot, self.selectedSeat, ranking)
  if preview then
    GraphicsUtil.printf("Previewing plan " .. previewIndex .. ", click it again for the plan picked", textX, PAD + 20, limit, "left",
                        PREVIEW_COLOR)
  end
  -- garbage on a stack is drawn as its sender's, as PlayerStack:render does
  local stack = self:selectedStack(slot)
  local source = stack and (stack.garbageSource or stack)
  -- the lines run down the column's whole height, beside the board the plan claims and then under it
  local hits = PlanOverlay.drawPanel(plan, textX, top, limit, height - top - PAD, ranking ~= plan and ranking or nil, ranks,
                                     previewIndex, {width = GHOST_WIDTH + PAD, bottom = top + GHOST_HEIGHT})
  PlanOverlay.drawGhost(preview or plan, textX + PAD, top + PAD, GHOST_SCALE,
                        panels[stack and stack.panels_dir or config.panels], source and source.character)
  self.planHits = ranking and {slot = self.selectedSlot, seat = self.selectedSeat, frame = ranking.frame, hits = hits} or nil
  GraphicsUtil.setColor(1, 1, 1, 1)
end

-- The note field over the stage, above the transport, with the text typed so far and a blinking cursor
function DebuggerScene:drawNote()
  local x, y = TREE_WIDTH + PAD, consts.CANVAS_HEIGHT - TRANSPORT_HEIGHT - NOTE_HEIGHT - PAD
  local width = consts.CANVAS_WIDTH - TREE_WIDTH - PLAN_WIDTH - PAD * 2
  GraphicsUtil.drawRectangle("fill", x - PAD, y - PAD, width + PAD * 2, NOTE_HEIGHT + PAD * 2, 0, 0, 0, 0.8)
  local field = NOTE_FIELD_COLOR
  GraphicsUtil.drawRectangle("fill", x, y, width, NOTE_HEIGHT, field[1], field[2], field[3], field[4])
  local font = love.graphics.getFont()
  local textY = y + (NOTE_HEIGHT - font:getHeight()) / 2
  if self.note == "" then
    GraphicsUtil.print(NOTE_PLACEHOLDER, x + PAD, textY, DIM_COLOR)
  else
    GraphicsUtil.print(self.note, x + PAD, textY, TEXT_COLOR)
  end
  if math.floor(love.timer.getTime() / NOTE_CURSOR_PERIOD) % 2 == 0 then
    local cursorX = x + PAD + font:getWidth(self.note)
    GraphicsUtil.drawRectangle("fill", cursorX, textY, 1, font:getHeight(), 1, 1, 1, 1)
  end
end

function DebuggerScene:drawSelf()
  GraphicsUtil.drawRectangle("fill", 0, 0, consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT, 0.08, 0.08, 0.1, 1)
  if self.item then
    local stageX, _, stageWidth = self:stageArea()
    GraphicsUtil.printf(tostring(self.item.title), stageX + PAD, 2, stageWidth - PAD * 2, "left", DIM_COLOR)
    for slotIndex, slot in ipairs(self.slots) do
      self:drawSlot(slot, slotIndex)
    end
    if self:showsPlanPanel() then
      self:drawPlanPanel()
    end
  else
    GraphicsUtil.print("Choose something from the tree", TREE_WIDTH + 20, 20)
  end
  self.tree:draw()
  self.transport:draw()
  if self.noteOpen then
    self:drawNote()
  end
  GraphicsUtil.setColor(1, 1, 1, 1)
end

return DebuggerScene
