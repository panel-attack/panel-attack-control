local class = require("common.lib.class")
local logger = require("common.lib.logger")
local DebugShot = require("tools.panelAttackControlRuntime.DebugShot")
local LayoutDump = require("tools.panelAttackControlRuntime.LayoutDump")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")
local TranslationUses = require("tools.panelAttackControlRuntime.TranslationUses")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Splits a saved controller binding, "<guid>:<name>:<input>", into the pad's guid and its input
---@param binding any
---@return string? guid
---@return string? input
local function parseBinding(binding)
  if type(binding) ~= "string" then
    return nil, nil
  end

  return string.match(binding, "^([^:]+):[^:]*:(.+)$")
end

-- how long the waiting helpers wait before giving up, ten seconds at 60hz
local DEFAULT_TIMEOUT_FRAMES = 600

---@param guid string?
---@return table? joystick the connected controller with this guid
local function findConnectedJoystick(guid)
  for _, joystick in ipairs(love.joystick.getJoysticks()) do
    if joystick:getGUID() == guid then
      return joystick
    end
  end

  return nil
end

-- Runs game scripts as coroutines. Waiting and input helpers yield to the frame loop,
-- letting scripts read from top to bottom while the game continues updating.
-- Scripted input uses LÖVE's event queue and the game's normal input handlers.
---@class ScriptRunner
local ScriptRunner = {
  ---@type thread? the running script, nil when nothing is loaded
  coroutine = nil,
  ---@type string? why the script stopped early, nil while it is running or after it finished cleanly
  failure = nil,
  -- how many frames the running script has been resumed for
  frame = 0,
  ---@type string? the full path of the running job's log, where the script's log calls land
  logPath = nil,
  ---@type ScriptResult? how the last script ended, nil while one is running
  result = nil,
  ---@type integer? the status a script quit with, until the frame loop ends it
  quitStatus = nil,
  -- keys and pad buttons a script has down, let go of before the next script
  held = {keys = {}, pads = {}},
  ---@type table<string, string> values passed as --<name>=<value> after the script, read via bot:getArg
  args = {},
  ---@type fun()[] functions run once per frame for the whole run, see Bot:watch
  watchers = {},
}

-- Finds raw label text or a localization key in a menu entry's nested UI elements.
---@param element table?
---@param depth integer?
---@return string?
local function findLabelText(element, depth)
  depth = depth or 0
  if type(element) ~= "table" or depth > 6 then
    return nil
  end

  if type(element.text) == "string" and #element.text > 0 then
    return element.text
  end

  for _, child in ipairs(element.children or {}) do
    local text = findLabelText(child, depth + 1)
    if text then
      return text
    end
  end

  -- menu entries arrive as plain lists of elements, so walk those too
  for i = 1, #element do
    local text = findLabelText(element[i], depth + 1)
    if text then
      return text
    end
  end

  return findLabelText(element.label, depth + 1)
end

-- The menu that takes input in a scene. Scenes name it differently: a player's submenu wins over the
-- lobby list below it, the options menu keeps one menu per page, and the sound test names its own.
---@param scene table?
---@return table?
function ScriptRunner.getActiveMenu(scene)
  if not scene then
    return nil
  end
  local optionsPage = scene.menus and scene.activeMenuName and scene.menus[scene.activeMenuName]
  -- a game scene builds its pause menu up front and only shows it while paused
  if scene.pauseMenu then
    local isShown = scene.pauseMenu.isVisible and (not scene.pauseScreen or scene.pauseScreen.isVisible)
    return isShown and scene.pauseMenu or nil
  end

  return scene.playerSubMenu or scene.lobbyMenu or optionsPage or scene.soundTestMenu or menus.findShownRows(scene) or scene.menu
      or (scene.ui and scene.ui.menu)
end

-- A menu entry's raw label or localization key. Entries with a control are {control, label}, so the
-- label is the last child; entries that are only a button are named by the button.
---@param entry table?
---@return string?
function ScriptRunner.getEntryLabel(entry)
  if type(entry) ~= "table" then
    return nil
  end
  -- a menu row draws its texts with a layout, which keeps the key or the text of each
  if entry.layout then
    return entry.layout.keys.title or entry.layout.valueTexts.title
  end
  -- a menu row keeps its title label, whatever parts follow it
  if type(entry.title) == "table" and type(entry.title.text) == "string" then
    return entry.title.text
  end
  local children = entry.children or {}
  local last = children[#children]
  if last and last ~= entry.textButton and type(last.text) == "string" and #last.text > 0 then
    return last.text
  end
  if entry.textButton and entry.textButton.label then
    return entry.textButton.label.text
  end

  return findLabelText(entry)
end

-- The value of the setting a menu row changes, or of the stepper, slider, toggle or button group on an older menu entry, nil for a
-- plain button. A setting row reads its setting with get; older entries put their control before the label, the input
-- configuration's slider after it.
---@param entry table?
---@return any
function ScriptRunner.getEntryValue(entry)
  if type(entry) == "table" and type(entry.get) == "function" then
    return entry.get()
  end
  local children = type(entry) == "table" and entry.children or {}
  if #children < 2 then
    return nil
  end
  for _, child in ipairs(children) do
    if child.value ~= nil then
      return child.value
    end
  end

  return nil
end

-- What a script can see of the match on a game scene: its result, the first stack and the win counts
---@param scene table?
---@return table
function ScriptRunner.getMatchState(scene)
  local snapshot = {}
  if not scene then
    return snapshot
  end
  snapshot.resultText = scene.text
  snapshot.playbackSpeed = scene.playbackSpeeds and scene.playbackSpeeds[scene.playbackSpeedIndex]
  local match = scene.match
  if not match then
    return snapshot
  end

  local engine = match.engine or {}
  snapshot.aborted = engine.aborted
  snapshot.winners = engine.winners and #engine.winners
  local stack = match.stacks and match.stacks[1] and match.stacks[1].engine
  if stack then
    snapshot.score = stack.score
    snapshot.chains = stack.chain_counter
    snapshot.swaps = stack.swapCount
    snapshot.cursorRow = stack.cur_row
    snapshot.cursorColumn = stack.cur_col
    snapshot.toppedOut = (stack.game_over_clock or 0) > 0
    if engine.timeLimit and stack.stopWatch then
      snapshot.timeLeft = engine.timeLimit - stack.stopWatch
    end
    -- a puzzle shows its result text once it is over, and a solved one never topped out
    if scene.puzzleSetIterator ~= nil or sceneNames.getName(scene) == "PuzzleGameScene" then
      snapshot.puzzleSolved = scene.text ~= nil and not snapshot.toppedOut and engine.aborted ~= true
    end
  end
  local players = match.players or {}
  snapshot.p1Wins = players[1] and players[1].wins
  snapshot.p2Wins = players[2] and players[2].wins

  return snapshot
end

-- What the old Mod Management hands its inputs to: its receiveMode field, or, where focus decides it, whichever of the
-- menu, the row cursor and the back button an input source has focused
---@param scene table
---@return ("Menu" | "Grid" | "Back")?
function ScriptRunner.getModReceiveMode(scene)
  if scene.receiveMode or sceneNames.getName(scene) ~= "ModManagementScene" or not scene.menu then
    return scene.receiveMode
  end
  local parts = {{"Menu", scene.menu}, {"Grid", scene.cursor}, {"Back", scene.backButton}}
  local InputSource = package.loaded["client.src.input.InputSource"]
  for _, part in ipairs(parts) do
    -- on the focus chain: a menu or cursor with a selection has focused it
    if part[2] and part[2].focusedFrom[InputSource.anyPlayer] then
      return part[1]
    end
  end
end

-- Whether the scene waits for a key to bind: the old input configuration menu's flag, or the key binder of the menu screen's
-- open level, as Settings > Controls has
---@param scene table
---@return boolean?
function ScriptRunner.isWaitingForKey(scene)
  if scene.settingKey ~= nil then
    return scene.settingKey
  end
  local level = scene.menuScreen and menus.getActiveLevel(scene.menuScreen)
  return level and level.binder and level.binder:isWaiting()
end

-- How many puzzle sets deep the puzzle menu is, 0 on its list of sets: how many of its menus are open above it, each set on a
-- scene of its own, or on older checkouts its menu screen's open level or the old menu's indices
---@param scene table the scene shown
---@param stack table? the navigation stack, the game's when nil
---@return integer?
function ScriptRunner.getPuzzleDepth(scene, stack)
  if scene.currentPuzzleSetIndices then
    return #scene.currentPuzzleSetIndices
  elseif scene.menuScreen then
    local level = menus.getActiveLevel(scene.menuScreen)
    return level.puzzleSetIndices and #level.puzzleSetIndices
  elseif not scene.page or sceneNames.getName(scene) ~= "PuzzleMenuScene" then
    return nil
  end
  local owner = scene:getOwner()
  local depth = 0
  local scenes = (stack or GAME.navigationStack).scenes
  for index = #scenes, 1, -1 do
    if scenes[index] == owner then
      return depth
    elseif depth > 0 or scenes[index] == scene then
      depth = depth + 1
    end
  end
  return nil
end

-- What a script can see of the battle room's own progress, which for a challenge is its stage
---@param room table?
---@return table
function ScriptRunner.getRoomState(room)
  if not room then
    return {}
  end

  local run = room.run
  if run then
    -- a run that counts its continues from its attempts also keeps the stage it is on
    if run.getContinues then
      return {challengeStage = run.stageIndex, continues = run:getContinues(), challengeComplete = run.complete}
    end
    return {challengeStage = room.stageIndex, continues = run.continues, challengeComplete = run.complete}
  end
  return {challengeStage = room.stageIndex, continues = room.continues, challengeComplete = room.challengeComplete}
end

-- The highlighted entry of the menu that has focus
---@return table?
local function getSelectedEntry()
  local menu = ScriptRunner.getActiveMenu(gameState.findTopScene())
  if not menu or not menu.selectedIndex then
    return nil
  end
  -- Menu keeps its entries in menuItems, ScrollMenu indexes its children directly
  local entries = menu.menuItems or menu.children

  return entries and entries[menu.selectedIndex]
end

-- What the runner is allowed to touch in the game, replaced wholesale by tests
---@class ScriptHost
---@field pushEvent fun(...) puts an event on love's queue
---@field getSceneName fun(): string? the name of the scene on top of the navigation stack
---@field log fun(message: string)
---@field takeShot fun(name: string?): string? writes a screenshot, returning its path
---@field hasMatchEnded fun(): boolean whether the top scene has a match that has ended
---@field findPadButton fun(gamepadButton: string): table?, integer? the first controller and the raw button a gamepad button maps to
---@field findActionButton fun(keyName: string): table?, integer? the controller and raw button a saved binding gives an action
---@field findActionKey fun(keyName: string): string? the keyboard key a saved binding gives an action
---@field getState fun(): table what a script can observe about the game, see Bot:getState
---@field getSelectedEntryLabel fun(): string? the highlighted menu entry's label or localization key
---@field getSelectedEntryIndex (fun(): integer?)? which entry of the menu that has focus is highlighted
---@field getSelectedEntryValue fun(): any the value of the highlighted entry's control
---@field getConfig fun(key: string): any a value of the game's live config
local defaultHost = {
  pushEvent = function(...)
    love.event.push(...)
  end,
  getSceneName = function()
    return sceneNames.getName(gameState.findTopScene())
  end,
  hasMatchEnded = function()
    local scene = gameState.findTopScene()

    return scene ~= nil and scene.match ~= nil and scene.match.ended == true
  end,
  -- Resolves a love gamepad button name to the connected pad and the raw button index its events
  -- carry, which is what the input configuration is keyed on, see inputManager
  findPadButton = function(gamepadButton)
    local joystick = love.joystick.getJoysticks()[1]
    if not joystick then
      return nil, nil
    end

    local inputType, inputIndex = joystick:getGamepadMapping(gamepadButton)
    if inputType ~= "button" then
      return nil, nil
    end

    return joystick, inputIndex
  end,
  -- Uses saved controller bindings, which may differ from LÖVE's standard gamepad mapping.
  findActionButton = function(keyName)
    if not GAME or not GAME.input then
      return nil, nil
    end

    for _, config in ipairs(GAME.input.inputConfigurations) do
      local guid, input = parseBinding(config[keyName])
      local buttonIndex = tonumber(input)
      local joystick = nil
      if config.deviceType == "controller" and buttonIndex then
        joystick = findConnectedJoystick(guid)
      end
      if joystick then
        return joystick, buttonIndex
      end
    end

    return nil, nil
  end,
  -- A keyboard binding is the key's name; a controller's is guid:name:input, which parseBinding reads.
  findActionKey = function(keyName)
    if not GAME or not GAME.input then
      return nil
    end

    for _, config in ipairs(GAME.input.inputConfigurations) do
      local binding = config[keyName]
      if type(binding) == "string" and binding ~= "" and not parseBinding(binding) then
        return binding
      end
    end

    return nil
  end,
  -- Reads player, menu, match, and lobby state so scripts can check the effect of their input.
  getState = function()
    local snapshot = {}
    if not GAME then
      return snapshot
    end

    local scene = gameState.findTopScene()
    snapshot.scene = sceneNames.getName(scene)
    for key, value in pairs(ScriptRunner.getMatchState(scene)) do
      snapshot[key] = value
    end
    for key, value in pairs(ScriptRunner.getRoomState(GAME.battleRoom)) do
      snapshot[key] = value
    end
    snapshot.lastReplayPath = GAME.lastReplayPath
    snapshot.fullscreen = love.window.getFullscreen()
    if scene then
      snapshot.optionsPage = scene.activeMenuName
      snapshot.modReceiveMode = ScriptRunner.getModReceiveMode(scene)
      snapshot.settingKey = ScriptRunner.isWaitingForKey(scene)
      snapshot.puzzleDepth = ScriptRunner.getPuzzleDepth(scene)
    end

    -- Online rooms can use a different player object from GAME.localPlayer.
    -- Read the room's local human player to get the current ready state and input device.
    local player = GAME.localPlayer
    local room = GAME.battleRoom
    if room and room.players then
      for _, roomPlayer in ipairs(room.players) do
        if roomPlayer.isLocal and roomPlayer.human then
          player = roomPlayer
          break
        end
      end
    end

    if player then
      snapshot.wantsReady = player.settings and player.settings.wantsReady == true
      snapshot.hasLoaded = player.hasLoaded == true
      local inputConfiguration = player.inputConfiguration
      snapshot.hasDevice = inputConfiguration ~= nil
      -- Scripts need to send input from the assigned device type.
      snapshot.deviceType = inputConfiguration and inputConfiguration.deviceType
      snapshot.inputMethod = player.settings and player.settings.inputMethod
      snapshot.playerIsRoomPlayer = player ~= GAME.localPlayer
      local settings = player.settings or {}
      snapshot.panels = settings.panelId
      snapshot.stage = settings.selectedStageId
      snapshot.character = settings.selectedCharacterId
      snapshot.level = settings.level
      snapshot.style = settings.style
      snapshot.speed = settings.speed
      snapshot.difficulty = settings.difficulty
    end

    -- Counts configured devices separately from connected controllers.
    -- A connected controller without saved bindings may not be assignable.
    if GAME.input and GAME.input.getAssignableDevices then
      local assignable, pads = 0, 0
      for _, config in ipairs(GAME.input:getAssignableDevices()) do
        assignable = assignable + 1
        if config.deviceType == "controller" then
          pads = pads + 1
        end
      end
      snapshot.assignableDevices = assignable
      snapshot.assignablePads = pads
    end

    -- Read the local player's cursor. In online rooms, the first cursor may belong to an opponent.
    local cursors = scene and scene.ui and scene.ui.cursors
    local cursor = nil
    for _, gridCursor in ipairs(cursors or {}) do
      if gridCursor.player and gridCursor.player.isLocal and gridCursor.player.human then
        cursor = gridCursor
        break
      end
    end
    cursor = cursor or (cursors and cursors[1])
    if cursor and cursor.selectedGridPos then
      snapshot.cursorX = cursor.selectedGridPos.x
      snapshot.cursorY = cursor.selectedGridPos.y

      local ok, element = pcall(cursor.getElementAt, cursor, cursor.selectedGridPos.y, cursor.selectedGridPos.x)
      if ok and element then
        snapshot.cursorElement = element.description
      end
    end

    local column = scene and gameState.findSetupColumn(scene)
    if column then
      snapshot.cursorElement = gameState.getSetupElement(column)
    end

    if scene and scene.inputDeviceOverlay then
      snapshot.overlayActive = scene.inputDeviceOverlay:isActive() == true
    end

    if scene and scene.match then
      snapshot.matchEnded = scene.match.ended == true
      snapshot.matchPaused = scene.match.isPaused == true
      -- ClientMatch keeps the simulation clock on its engine.
      snapshot.matchClock = (scene.match.engine and scene.match.engine.clock) or scene.match.clock
    end

    local netClient = GAME.netClient
    if netClient and netClient.lobbyDataV2 then
      local players, outgoing, incoming = 0, 0, 0
      for _ in pairs(netClient.lobbyDataV2.players or {}) do
        players = players + 1
      end
      for _ in pairs(netClient.lobbyDataV2.outgoingChallenges or {}) do
        outgoing = outgoing + 1
      end
      for _ in pairs(netClient.lobbyDataV2.incomingChallenges or {}) do
        incoming = incoming + 1
      end
      snapshot.lobbyPlayers = players
      snapshot.outgoingChallenges = outgoing
      snapshot.incomingChallenges = incoming
    end

    return snapshot
  end,
  getSelectedEntryIndex = function()
    local menu = ScriptRunner.getActiveMenu(gameState.findTopScene())

    return menu and menu.selectedIndex
  end,
  getSelectedEntryLabel = function()
    return ScriptRunner.getEntryLabel(getSelectedEntry())
  end,
  getSelectedEntryValue = function()
    return ScriptRunner.getEntryValue(getSelectedEntry())
  end,
  getConfig = function(key)
    return config and config[key]
  end,
  -- Draws the game as it stands and writes it into the run's evidence folder, see DebugShot, with its layout beside it, and
  -- records the translations it shows while TranslationUses records
  takeShot = function(name)
    if TranslationUses.isRecording then
      TranslationUses.beginShot()
    end
    local path = DebugShot.capture(name)
    if TranslationUses.isRecording then
      TranslationUses.endShot(path)
    end
    LayoutDump.writeBeside(path)
    return path
  end,
  -- also written to the job's log, which is where the tool reads a script's output and outcome
  log = function(message)
    logger.info("[script] " .. message)
    if ScriptRunner.logPath then
      ScriptRunner.appendLine(ScriptRunner.logPath, message)
    end
  end,
}

---@class ScriptResult
---@field status integer 0 when the script passed
---@field frames integer how many frames it ran for
---@field message string? why it failed

-- Appends one line to a file at a full path, outside love's save directory
---@param path string
---@param message string
function ScriptRunner.appendLine(path, message)
  local file = io.open(path, "a")
  if file then
    file:write(message, "\n")
    file:close()
  end
end

---@type ScriptHost
local host = defaultHost

-- Provides input, waiting, and observation helpers to a running script.
---@class ScriptBot
---@overload fun(): ScriptBot
local Bot = class(function()
end)

-- Suspends the script for the given number of game frames
---@param frames integer
function Bot:wait(frames)
  for _ = 1, math.max(0, math.floor(frames)) do
    coroutine.yield()
  end
end

-- Suspends the script for roughly the given number of seconds, counted in 60hz frames
---@param seconds number
function Bot:waitSeconds(seconds)
  self:wait(seconds * 60)
end

-- Holds a key down for a number of frames and releases it, as a person would
---@param key string a love key name such as "return", "up" or "z"
---@param holdFrames integer? how long to hold it, two frames by default
function Bot:press(key, holdFrames)
  self:sendKeyDown(key)
  self:wait(holdFrames or 2)
  self:sendKeyUp(key)
end

-- Sends a key-down event without waiting. Call once when the key should become held, then sendKeyUp to release it.
-- Repeated calls send repeated key-down events.
---@param key string a love key name
function Bot:sendKeyDown(key)
  ScriptRunner.held.keys[key] = true
  -- the key again as its scancode, since the game's love.keypressed ignores an event without one
  host.pushEvent("keypressed", key, key, false)
end

-- Lets a key up. A key still down when the script ends is let go of before the next script.
---@param key string
function Bot:sendKeyUp(key)
  ScriptRunner.held.keys[key] = nil
  host.pushEvent("keyreleased", key, key)
end

---@param joystick table
---@param index integer
local function sendPadButtonDown(joystick, index)
  ScriptRunner.held.pads[tostring(joystick) .. ":" .. index] = {joystick = joystick, index = index}
  host.pushEvent("joystickpressed", joystick, index)
end

---@param joystick table
---@param index integer
local function sendPadButtonUp(joystick, index)
  ScriptRunner.held.pads[tostring(joystick) .. ":" .. index] = nil
  host.pushEvent("joystickreleased", joystick, index)
end

-- The connected controller and raw button bound to an action, failing the script when none is
---@param keyName string one of consts.KEY_NAMES
---@return table joystick
---@return integer index
local function requireBoundButton(keyName)
  local joystick, index = host.findActionButton(keyName)
  if not joystick or not index then
    error("no controller configuration binds " .. tostring(keyName) .. " to a button the command can press", 0)
  end

  return joystick, index
end

-- Holds the controller button bound to an action. Fails if no connected controller binds it.
---@param keyName string one of consts.KEY_NAMES
function Bot:sendPadDown(keyName)
  sendPadButtonDown(requireBoundButton(keyName))
end

-- Releases the controller button bound to an action. Fails if no connected controller binds it.
---@param keyName string
function Bot:sendPadUp(keyName)
  sendPadButtonUp(requireBoundButton(keyName))
end

-- the keys the game's any-player source reads for select and back while no configuration binds them
local SELECT_FALLBACK_KEY = "return"
local BACK_FALLBACK_KEY = "escape"

-- Returns the keyboard key that presses select: the one the player's keyboard binds to Swap1
---@return string
function Bot:getSelectKey()
  return host.findActionKey("Swap1") or SELECT_FALLBACK_KEY
end

-- Returns the keyboard key that presses back: the one the player's keyboard binds to Swap2
---@return string
function Bot:getBackKey()
  return host.findActionKey("Swap2") or BACK_FALLBACK_KEY
end

-- Presses select and then waits, the way a player confirms the highlighted entry or button
---@param waitFrames integer? how long to wait after releasing, ten frames by default
function Bot:tapSelect(waitFrames)
  self:tap(self:getSelectKey(), waitFrames)
end

-- Presses back and then waits, the way a player leaves a screen
---@param waitFrames integer? how long to wait after releasing, ten frames by default
function Bot:tapBack(waitFrames)
  self:tap(self:getBackKey(), waitFrames)
end

-- Presses a key and then waits, which is what navigating a menu almost always needs
---@param key string
---@param waitFrames integer? how long to wait after releasing, ten frames by default
function Bot:tap(key, waitFrames)
  self:press(key)
  self:wait(waitFrames or 10)
end

-- Returns the name of the scene currently on top of the navigation stack
---@return string?
function Bot:getSceneName()
  return host.getSceneName()
end

-- Suspends until the named scene is on top, failing the script if it never gets there.
-- Waiting on a scene rather than a fixed number of frames is what keeps a script working on a
-- machine that loads slower than the one it was written on.
---@param name string
---@param timeoutFrames integer? how long to wait before giving up, ten seconds by default
function Bot:waitForScene(name, timeoutFrames)
  local limit = timeoutFrames or DEFAULT_TIMEOUT_FRAMES
  for _ = 1, limit do
    if host.getSceneName() == name then
      return
    end
    coroutine.yield()
  end

  -- level 0: the reason is about the game, not about where in the runner it was noticed
  error(string.format("timed out after %d frames waiting for scene %s, still in %s", limit, name,
                      tostring(host.getSceneName())), 0)
end

-- Suspends until the scene on top is no longer the named one
---@param name string
---@param timeoutFrames integer? fails after 600 frames by default
function Bot:waitForSceneToEnd(name, timeoutFrames)
  local limit = timeoutFrames or DEFAULT_TIMEOUT_FRAMES
  for _ = 1, limit do
    if host.getSceneName() ~= name then
      return
    end
    coroutine.yield()
  end

  error(string.format("timed out after %d frames waiting to leave scene %s", limit, name), 0)
end

-- Presses a button using the first connected controller's LÖVE gamepad mapping.
-- Fails if the mapping is missing or uses an axis or hat instead of a button.
---@param gamepadButton string a love gamepad button name such as "a", "start" or "dpup"
---@param holdFrames integer? two frames by default
function Bot:pressPadButton(gamepadButton, holdFrames)
  local joystick, index = host.findPadButton(gamepadButton)
  if not joystick or not index then
    error("no connected controller maps the gamepad button " .. tostring(gamepadButton), 0)
  end

  sendPadButtonDown(joystick, index)
  self:wait(holdFrames or 2)
  sendPadButtonUp(joystick, index)
end

-- Presses the controller button bound to a game action in the saved input configuration.
-- Fails if no connected controller has a button binding for the action.
---@param keyName string one of consts.KEY_NAMES, e.g. "Swap1", "Up" or "Start"
---@param holdFrames integer? two frames by default
function Bot:pressPadAction(keyName, holdFrames)
  local joystick, index = requireBoundButton(keyName)
  sendPadButtonDown(joystick, index)
  self:wait(holdFrames or 2)
  sendPadButtonUp(joystick, index)
end

-- Returns whether the player's controller configuration can drive an action by event at all
---@param keyName string
---@return boolean
function Bot:canPadDriveAction(keyName)
  return (host.findActionButton(keyName)) ~= nil
end

-- Returns whether the first connected controller maps gamepad "a" to a button.
---@return boolean
function Bot:hasPad()
  return (host.findPadButton("a")) ~= nil
end

-- Returns everything the runner can see about the game right now
---@return table
function Bot:getState()
  return host.getState()
end

-- Waits for the state to satisfy the predicate. Returns false on timeout without failing the script.
---@param predicate fun(state: table): boolean
---@param timeoutFrames integer? how long to wait before giving up, ten seconds by default
---@return boolean satisfied
function Bot:waitForState(predicate, timeoutFrames)
  local limit = timeoutFrames or DEFAULT_TIMEOUT_FRAMES
  for _ = 1, limit do
    if predicate(host.getState()) then
      return true
    end
    coroutine.yield()
  end

  return false
end

-- Repeats an action until the state satisfies the predicate or the attempts run out.
-- Checks before each attempt to avoid toggling an already-correct setting.
---@param action fun() what to do on each attempt, usually a press
---@param predicate fun(state: table): boolean
---@param attempts integer? how many times to try, ten by default
---@param waitFrames integer? frames to wait after each attempt, 30 by default
---@return boolean satisfied
function Bot:repeatUntil(action, predicate, attempts, waitFrames)
  local limit = attempts or 10
  for _ = 1, limit do
    if predicate(host.getState()) then
      return true
    end
    action()
    self:wait(waitFrames or 30)
  end

  return predicate(host.getState())
end

-- Waits for a non-nil value that differs from the initial value.
-- Use the match clock to check whether the simulation is still advancing.
---@param read fun(state: table): any
---@param timeoutFrames integer? how long to wait before calling it stalled, ten seconds by default
---@return boolean moved
function Bot:waitForChange(read, timeoutFrames)
  local limit = timeoutFrames or DEFAULT_TIMEOUT_FRAMES
  local initial = read(host.getState())
  for _ = 1, limit do
    coroutine.yield()
    local current = read(host.getState())
    if current ~= nil and current ~= initial then
      return true
    end
  end

  return false
end

-- Calls a watcher before each script update, starting with the next update.
-- Watchers keep sampling while the script waits. They stop when the script ends.
---@param watcher fun() called every frame, must not yield
function Bot:watch(watcher)
  ScriptRunner.watchers[#ScriptRunner.watchers + 1] = watcher
end

-- Ends the script. The game stays open for the next one, and nothing after this line runs.
---@param exitStatus integer? zero by default; anything else is reported as a failure
function Bot:quit(exitStatus)
  ScriptRunner.quitStatus = exitStatus or 0
  coroutine.yield()
end

-- Writes a screenshot of the game as it stands, as evidence a driver can look at after the run
---@param name string? file name or absolute path; .png is optional, numbered when omitted
---@return string? path nil if no game canvas is available or the file cannot be written
function Bot:takeShot(name)
  return host.takeShot(name)
end

-- Ends the script as a failure: logs the reason where the tool reads it. Nothing after it runs.
---@param reason string
function Bot:fail(reason)
  host.log("FAILED on frame " .. ScriptRunner.frame .. ": " .. reason)
  ScriptRunner.failure = reason
  self:quit(1)
end

-- The same state as one line, for logging when a script cannot make progress
---@return string
function Bot:summarizeState()
  local snapshot = host.getState()
  local keys = {}
  for key in pairs(snapshot) do
    keys[#keys + 1] = key
  end
  table.sort(keys)

  local parts = {}
  for i = 1, #keys do
    parts[i] = keys[i] .. "=" .. tostring(snapshot[keys[i]])
  end

  return table.concat(parts, " ")
end

-- Returns a value passed after the script as --<name>=<value>, or "true" for a --<name> flag
---@param name string
---@param default string?
---@return string?
function Bot:getArg(name, default)
  return ScriptRunner.args[name] or default
end

-- Returns the highlighted entry's raw label or localization key, or nil if none is found.
---@return string?
function Bot:getSelectedEntryLabel()
  return host.getSelectedEntryLabel()
end

---@class SelectEntryOptions
---@field exact boolean? the whole label must be the text, not only contain it
---@field maxSteps integer? checks up to maxSteps + 1 entries, pressing down after each miss; 30 by default

-- Presses down through the menu that has focus until the highlighted entry's raw label or localization
-- key matches the text. Returns false if no entry matches within the search limit, or once the menu
-- wrapped around to the entry the search started on.
---@param text string
---@param options SelectEntryOptions?
---@return boolean found
function Bot:selectEntry(text, options)
  options = options or {}
  local getSelectedEntryIndex = host.getSelectedEntryIndex
  local startIndex = getSelectedEntryIndex and getSelectedEntryIndex()
  local maxSteps = options.maxSteps or 30
  for step = 0, maxSteps do
    local selected = host.getSelectedEntryLabel()
    if selected and (selected == text or (not options.exact and string.find(selected, text, 1, true))) then
      return true
    end
    if step < maxSteps then
      self:press("down", 2)
      self:wait(8)
      if getSelectedEntryIndex and startIndex and getSelectedEntryIndex() == startIndex then
        return false
      end
    end
  end

  return false
end

-- Returns the value of the highlighted entry's stepper, slider or toggle, nil for a plain button
---@return any
function Bot:getSelectedEntryValue()
  return host.getSelectedEntryValue()
end

-- Returns a value of the game's live config, such as "name" or "theme"
---@param key string
---@return any
function Bot:getConfig(key)
  return host.getConfig(key)
end

-- Types text into the focused text field, one character a frame
---@param text string
function Bot:enterText(text)
  for character in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    host.pushEvent("textinput", character)
    coroutine.yield()
  end
end

-- Holds a key down for a number of seconds, counted in 60hz frames, and lets it go
---@param key string
---@param seconds number
function Bot:hold(key, seconds)
  self:press(key, math.ceil(seconds * 60))
end

-- Returns whether the current scene's match has ended. Returns false if there is no match.
---@return boolean
function Bot:hasMatchEnded()
  return host.hasMatchEnded()
end

-- Suspends until the match of the current scene has ended, so a script waits for the game itself
-- to decide a match is over rather than guessing at how long one takes
---@param timeoutFrames integer? how long to wait before giving up, ten minutes by default
function Bot:waitForMatchEnd(timeoutFrames)
  local limit = timeoutFrames or 36000
  for _ = 1, limit do
    if host.hasMatchEnded() then
      return
    end
    coroutine.yield()
  end

  error(string.format("timed out after %d frames waiting for the match in %s to end", limit,
                      tostring(host.getSceneName())), 0)
end

---@param message string
function Bot:log(message)
  host.log(message)
end

-- Returns the full path of a file in the run's results folder, beside its command.log, for a script
-- that writes out what it measured as well as logging it. Nil when no job is running the script.
---@param name string
---@return string?
function Bot:getResultsPath(name)
  local logPath = ScriptRunner.logPath
  local folder = logPath and logPath:match("^(.*)/[^/]*$")

  return folder and folder .. "/" .. name
end

-- Returns how many frames the script has been running for
---@return integer
function Bot:getFrame()
  return ScriptRunner.frame
end

-- Starts running a script, replacing whatever was running before
---@param script fun(bot: ScriptBot) the script body
---@param scriptHost ScriptHost? overrides what the runner is allowed to touch, used by tests
function ScriptRunner.start(script, scriptHost)
  host = scriptHost or defaultHost
  ScriptRunner.failure = nil
  ScriptRunner.result = nil
  ScriptRunner.quitStatus = nil
  ScriptRunner.frame = 0
  ScriptRunner.watchers = {}
  ScriptRunner.held = {keys = {}, pads = {}}
  ScriptRunner.coroutine = coroutine.create(function()
    script(Bot())
  end)
end

-- Loads a script file from the game directory
---@param path string a path love.filesystem can read
---@return (fun(bot: ScriptBot))? script
---@return string? loadError why it could not be loaded
function ScriptRunner.load(path)
  local chunk, loadError = love.filesystem.load(path)
  if not chunk then
    return nil, "could not load script " .. path .. ": " .. tostring(loadError)
  end

  local ok, script = pcall(chunk)
  if not ok or type(script) ~= "function" then
    return nil, "script " .. path .. " must return a function, got " .. tostring(script)
  end

  return script
end

-- Lets go of every key and pad button the last script left down
function ScriptRunner.releaseHeld()
  local keys = {}
  for key in pairs(ScriptRunner.held.keys) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  for _, key in ipairs(keys) do
    host.pushEvent("keyreleased", key, key)
  end
  for _, pad in pairs(ScriptRunner.held.pads) do
    host.pushEvent("joystickreleased", pad.joystick, pad.index)
  end
  ScriptRunner.held = {keys = {}, pads = {}}
end

-- Stops the coroutine without recording a result or releasing held input.
function ScriptRunner.stop()
  ScriptRunner.coroutine = nil
end

---@return boolean
function ScriptRunner.isRunning()
  return ScriptRunner.coroutine ~= nil and coroutine.status(ScriptRunner.coroutine) ~= "dead"
end

-- Logs and removes failing watchers so an observation error does not end the script.
function ScriptRunner.runWatchers()
  local surviving = {}
  for _, watcher in ipairs(ScriptRunner.watchers) do
    local ok, message = pcall(watcher)
    if ok then
      surviving[#surviving + 1] = watcher
    else
      host.log("watcher failed on frame " .. ScriptRunner.frame .. " and was dropped: " .. tostring(message))
    end
  end

  ScriptRunner.watchers = surviving
end

-- Ends the running script with its outcome
---@param status integer
---@param message string?
local function finish(status, message)
  ScriptRunner.coroutine = nil
  ScriptRunner.quitStatus = nil
  ScriptRunner.result = {status = status, frames = ScriptRunner.frame, message = message}
end

-- Advances the running script by one frame, called once per frame by love.update
function ScriptRunner.update()
  if not ScriptRunner.isRunning() then
    return
  end

  ScriptRunner.frame = ScriptRunner.frame + 1
  ScriptRunner.runWatchers()

  local ok, message = coroutine.resume(ScriptRunner.coroutine)
  if not ok then
    ScriptRunner.failure = tostring(message)
    -- through the script's own log so an unattended run reports why it stopped where it is watched
    host.log("FAILED on frame " .. ScriptRunner.frame .. ": " .. ScriptRunner.failure)
    finish(1, ScriptRunner.failure)
    return
  end

  local status = ScriptRunner.quitStatus
  if status == nil and coroutine.status(ScriptRunner.coroutine) ~= "dead" then
    return
  end
  status = status or 0

  if ScriptRunner.failure then
    finish(status, ScriptRunner.failure)
  elseif status == 0 then
    finish(0)
  else
    local reason = "quit with status " .. status
    host.log("FAILED on frame " .. ScriptRunner.frame .. ": " .. reason)
    finish(status, reason)
  end
end

return ScriptRunner
