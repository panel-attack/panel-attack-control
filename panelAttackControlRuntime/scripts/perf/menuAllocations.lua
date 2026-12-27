--- Measure how much memory each menu allocates per frame, and fail when one allocates more than its budget
--- Runs each menu on a screen of its own, first with nothing pressed and then pressing down on every other frame, and logs
--- the kilobytes a frame allocates on average in each. LuaJIT's compiler is off while it measures. With --window=none
--- nothing is drawn, so what drawing allocates is not measured.
--- @arg only  Measure only the menus whose name contains this text
local NavigationStack = require("client.src.NavigationStack")
local MainMenuScene = require("client.src.scenes.MainMenuScene")
local MenuScene = require("client.src.scenes.MenuScene")
local TrainingMenuScene = require("client.src.scenes.TrainingMenuScene")
local ChallengeModeMenuScene = require("client.src.scenes.ChallengeModeMenuScene")
local PuzzleMenuScene = require("client.src.scenes.PuzzleMenuScene")
local PuzzleGameScene = require("client.src.scenes.PuzzleGameScene")
local ReplayBrowserScene = require("client.src.scenes.ReplayBrowserScene")
local ModManagementScene = require("client.src.scenes.ModManagementScene")
local InputConfigMenuScene = require("client.src.scenes.InputConfigMenuScene")
local GameModes = require("common.data.GameModes")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local GeneratorSource = require("common.engine.GeneratorSource")
local json = require("common.lib.dkjson")
local InputSource = require("client.src.input.InputSource")
local UIKeyPress = require("client.src.input.UIKeyPress")
local inputManager = require("client.src.inputManager")
local ui = require("client.src.ui")
local consts = require("common.engine.consts")
local TestUtils = require("common.tests.TestUtils")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local TestScreen = require("client.tests.TestScreen")

local MEASURED_FRAMES_PER_SCREEN = 300
local DT = 1 / 60
local IDLE_KILOBYTES_PER_FRAME = 0.15
local NAVIGATING_KILOBYTES_PER_FRAME = 10
local MOST_SECONDS_TO_READ_REPLAYS = 10
local REPLAYS_FOLDER = "__MenuAllocationTestsReplays"
local REPLAYS_DAY_FOLDER = REPLAYS_FOLDER .. "/v049/2026/11/15"
local REPLAY_COUNT = 20

local canvasSetup = love.graphics.isActive()
  and {love.graphics.newCanvas(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT), stencil = true}

-- Runs one frame of the screen the navigation stack is on as the game runs its own: the update, in which the stack runs the
-- animations, the presses and the update of the scene on top and then its ui's update, the layout and, when there is a window,
-- the draw
---@param screen UiElement
local function runFrame(screen)
  screen:update(DT)
  screen:layOut()
  if canvasSetup then
    love.graphics.push("all")
    love.graphics.setCanvas(canvasSetup)
    local ok, err = pcall(screen.draw, screen)
    love.graphics.pop()
    assert(ok, err)
    -- hands the frame to the GPU as the game's loop does, else thousands of frames' commands pile up until Metal runs out of memory
    love.graphics.present()
  end
end

-- Writes versus replays of one day into the replay browser's folder for the test, each a minute after the one before, and returns
-- the path of the last, which the browser opens on as the game's last replay
---@return string
local function writeReplays()
  local mode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS)
  local match = Match(GeneratorSource(1, false), mode.matchRules)
  match:createStackWithSettings(LevelPresets.getModern(10), false, "controller")
  match:createStackWithSettings(LevelPresets.getModern(10), false, "controller")
  local replay = json.decode(json.encode(match:createNewReplay()))
  replay.metadata.gameModeName = "VS"
  replay.metadata.duration = 3600
  replay.metadata.winnerIndex = 1
  replay.metadata.stacks = {{stackIndex = 1, name = "Rattles", level = 10, wins = 2},
                            {stackIndex = 2, name = "Esme", level = 10, wins = 1}}
  assert(love.filesystem.createDirectory(REPLAYS_DAY_FOLDER))
  local path
  for minute = 1, REPLAY_COUNT do
    replay.metadata.timestamp = os.time({year = 2026, month = 11, day = 15, hour = 18, min = minute, sec = 0})
    path = string.format("%s/v049-2026-11-15-18-%02d-00-vs.json", REPLAYS_DAY_FOLDER, minute)
    assert(love.filesystem.write(path, json.encode(replay)))
  end
  return path
end

-- Returns the kilobytes a frame of the navigation stack allocates on average, with every device starting the press on every
-- other frame when one is given. LuaJIT's compiler is off while it measures, as what it allocates for its traces depends on
-- where the system lets it put their machine code, which differs from run to run.
---@param stack NavigationStack on a screen
---@param press UIKeyPress?
---@return number
local function measureKilobytesPerFrame(stack, press)
  local screen = stack.parent --[[@as UiElement]]
  screen:layOut()
  local isDown = inputManager.everyDevice.isDown
  local isPressing = false
  jit.off()
  local ok, kilobytes = pcall(TestUtils.kilobytesAllocatedBy, MEASURED_FRAMES_PER_SCREEN, function()
    if press then
      isPressing = not isPressing
      isDown[press.keyName] = nil
      if isPressing then
        isDown[press.keyName] = 1
      end
    end
    runFrame(screen)
  end)
  jit.on()
  if press then
    isDown[press.keyName] = nil
  end
  assert(ok, kilobytes)
  return kilobytes / MEASURED_FRAMES_PER_SCREEN
end

-- Returns the first element of the type in the tree under the element, depth first
---@param element UiElement
---@param typeName string
---@return UiElement?
local function findElementOfType(element, typeName)
  if element.TYPE == typeName then
    return element
  end
  for _, child in ipairs(element.children) do
    local found = findElementOfType(child, typeName)
    if found then
      return found
    end
  end
end

-- Puts on the stack Home and Settings, and the page Settings' row at the index opens when given
---@param stack NavigationStack
---@param rowIndex integer?
local function openSettings(stack, rowIndex)
  local mainMenu = MainMenuScene()
  local settings = mainMenu:createSettingsScene()
  local rowScene
  if rowIndex then
    rowScene = menus.getRowsHolder(settings).shownRows[rowIndex].opens()
  end
  stack:push(mainMenu)
  stack:push(settings)
  if rowScene then
    stack:push(rowScene)
  end
end

---@class MeasuredScreen
---@field name string
---@field open fun(stack: NavigationStack) puts on the stack the scenes of the screen, opened where it is measured
---@field cleanUp fun()? puts back what open changed
---@field idleKilobytes number? the most a frame may allocate while nothing is pressed, IDLE_KILOBYTES_PER_FRAME when nil
---@field navigatingKilobytes number? the most a frame may allocate while pressing down, NAVIGATING_KILOBYTES_PER_FRAME when nil

-- Returns each screen to measure
---@return MeasuredScreen[]
local function listScreens()
  local list = {}
  list[#list + 1] = {name = "Home", open = function(stack)
    stack:push(MainMenuScene())
  end}
  local configuration = inputManager.inputConfigurations[1]
  local saved = {}
  for _, screen in ipairs({
    {name = "Home", open = function(stack)
      stack:push(MainMenuScene())
    end},
    {name = "Settings", open = openSettings},
    {name = "Controls", open = function(stack)
      stack:push(InputConfigMenuScene())
    end},
  }) do
    list[#list + 1] = {name = screen.name .. " after a controller was used", open = function(stack)
      saved.select, saved.back = configuration[UIKeyPress.SELECT.keyName], configuration[UIKeyPress.BACK.keyName]
      saved.deviceType, saved.configurationIndex = inputManager.lastDeviceType, inputManager.lastConfigurationIndex
      configuration[UIKeyPress.SELECT.keyName] = "allocationTestGuid:1:3"
      configuration[UIKeyPress.BACK.keyName] = "allocationTestGuid:1:4"
      inputManager.lastDeviceType, inputManager.lastConfigurationIndex = "controller", 1
      screen.open(stack)
    end, cleanUp = function()
      configuration[UIKeyPress.SELECT.keyName], configuration[UIKeyPress.BACK.keyName] = saved.select, saved.back
      inputManager.lastDeviceType, inputManager.lastConfigurationIndex = saved.deviceType, saved.configurationIndex
    end}
  end
  list[#list + 1] = {name = "Settings", open = function(stack)
    openSettings(stack)
  end}
  for i, row in ipairs(menus.getRowsHolder(MainMenuScene():createSettingsScene()).shownRows) do
    if getmetatable(row.opens()) == MenuScene then
      list[#list + 1] = {name = "Settings > " .. row.title, open = function(stack)
        openSettings(stack, i)
      end}
    end
  end
  list[#list + 1] = {name = "Settings > op_graphics with a picker open", open = function(stack)
    openSettings(stack, 2)
    stack.parent:layOut()
    local picker = findElementOfType(stack:getActiveScene().uiRoot, "PopupPicker")
    assert(picker, "Graphics has a picker")
    ---@cast picker PopupPicker
    picker:open(InputSource.anyPlayer)
  end}
  list[#list + 1] = {name = "Home with a confirm overlay open", idleKilobytes = 2 * IDLE_KILOBYTES_PER_FRAME, open = function(stack)
    local mainMenu = MainMenuScene()
    stack:push(mainMenu)
    stack.parent:layOut()
    ui.ConfirmOverlay({text = "op_renderer_warning", confirmTitle = "op_renderer_confirm", onConfirm = function() end})
      :show(mainMenu.uiRoot)
  end}
  list[#list + 1] = {name = "Training", open = function(stack)
    stack:push(TrainingMenuScene())
  end}
  list[#list + 1] = {name = "Challenge", open = function(stack)
    stack:push(ChallengeModeMenuScene())
  end}
  local battleRoom
  list[#list + 1] = {name = "Puzzles", open = function(stack)
    battleRoom = BattleRoom.createLocalFromGameMode(GameModes.getPreset(GameModes.IDs.ONE_PLAYER_PUZZLE), PuzzleGameScene)
    stack:push(PuzzleMenuScene({battleRoom = battleRoom}))
  end, cleanUp = function()
    battleRoom:shutdown()
  end}
  local lastReplayPath
  list[#list + 1] = {name = "Replays", navigatingKilobytes = 3 * NAVIGATING_KILOBYTES_PER_FRAME, open = function(stack)
    lastReplayPath = GAME.lastReplayPath
    GAME.lastReplayPath = writeReplays()
    local browser = ReplayBrowserScene({basePath = REPLAYS_FOLDER})
    stack:push(browser)
    menus.getRowsHolder(browser):openRow(browser.menus[1].rowCache.latest)
    local deadline = love.timer.getTime() + MOST_SECONDS_TO_READ_REPLAYS
    repeat
      runFrame(stack.parent --[[@as UiElement]])
      if not browser.library:isReading() and #menus.getRowsHolder(stack:getActiveScene()).shownRows > REPLAY_COUNT then
        return
      end
    until love.timer.getTime() > deadline
    error("the replay browser didn't show its replays within " .. MOST_SECONDS_TO_READ_REPLAYS .. " seconds")
  end, cleanUp = function()
    GAME.lastReplayPath = lastReplayPath
    for _, name in ipairs(love.filesystem.getDirectoryItems(REPLAYS_DAY_FOLDER)) do
      love.filesystem.remove(REPLAYS_DAY_FOLDER .. "/" .. name)
    end
    for _, folder in ipairs({REPLAYS_DAY_FOLDER, REPLAYS_FOLDER .. "/v049/2026/11", REPLAYS_FOLDER .. "/v049/2026",
                             REPLAYS_FOLDER .. "/v049", REPLAYS_FOLDER}) do
      love.filesystem.remove(folder)
    end
  end}
  list[#list + 1] = {name = "Mod management", open = function(stack)
    stack:push(ModManagementScene())
  end}
  list[#list + 1] = {name = "Controls", open = function(stack)
    stack:push(InputConfigMenuScene())
  end}
  return list
end

-- Opens the screen on a navigation stack of its own, which stands in for the game's, and measures what its frames allocate
---@param screen MeasuredScreen
---@return number idleKilobytes
---@return number navigatingKilobytes
local function measureScreen(screen)
  local gameNavigationStack = GAME.navigationStack
  local stack = NavigationStack({})
  TestScreen.put(stack)
  rawset(GAME, "navigationStack", stack)
  local idleKilobytes, navigatingKilobytes
  local ok, err = pcall(function()
    screen.open(stack)
    idleKilobytes = measureKilobytesPerFrame(stack)
    navigatingKilobytes = measureKilobytesPerFrame(stack, UIKeyPress.DOWN)
  end)
  rawset(GAME, "navigationStack", gameNavigationStack)
  local cleanUp = screen.cleanUp
  if cleanUp then
    cleanUp()
  end
  if not ok then
    error(screen.name .. ": " .. tostring(err), 0)
  end
  return idleKilobytes, navigatingKilobytes
end

-- Measures the screens whose name contains the text, all of them without one, and logs each
---@param bot ScriptBot
---@param only string?
---@return integer measured
---@return string[] failures the screens over their budget, with what they allocate
local function measureScreens(bot, only)
  local measured, failures = 0, {}
  for _, screen in ipairs(listScreens()) do
    if not only or string.find(screen.name, only, 1, true) then
      local idleKilobytes, navigatingKilobytes = measureScreen(screen)
      local result = string.format("%s: %.3f KB a frame idle, %.3f KB navigating", screen.name, idleKilobytes, navigatingKilobytes)
      bot:log(result)
      measured = measured + 1
      if idleKilobytes > (screen.idleKilobytes or IDLE_KILOBYTES_PER_FRAME)
        or navigatingKilobytes > (screen.navigatingKilobytes or NAVIGATING_KILOBYTES_PER_FRAME) then
        failures[#failures + 1] = result
      end
    end
  end
  return measured, failures
end

return function(bot)
  local only = bot:getArg("only")
  menus.waitForMainMenu(bot)
  -- without the wait for the display each frame presents, the thousands of frames take seconds rather than minutes
  local vsync = love.window.getVSync()
  love.window.setVSync(0)
  local ok, measured, failures = pcall(measureScreens, bot, only)
  love.window.setVSync(vsync)
  if not ok then
    error(measured, 0)
  end
  if measured == 0 then
    bot:fail("no menu's name contains " .. only)
  end
  if #failures > 0 then
    bot:fail("menus allocating more than they should each frame:\n" .. table.concat(failures, "\n"))
  end
  bot:quit()
end
