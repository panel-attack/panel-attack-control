--- Explore the game on its own from a seed: pick among the menu entries on screen, mash keys in matches, back out when stuck
--- Every choice comes from the seed and what is on screen, and the seed also seeds the game's own random numbers, so the same
--- seed on the same checkout and a fresh profile plays the same run. Each input is written to inputs.log in the results folder,
--- one line per press with its frame and scene. Fails when the game logs an ERROR or WARN line, or when a screen takes no input
--- for stuckSeconds: after a third of that it backs out with escape, x, backspace and return, or on match setup by holding the
--- player's back key, and a screen that still does not change is stuck. Once a scene has had 90 seconds in all, every step in
--- it tries to leave, so no screen takes the run.
--- A crash or the memory limit fails the run through the tool itself. Online play, quitting and opening URLs are kept out,
--- and once the run leaves the input configuration it puts back the key bindings it started with, which mashing there
--- can move off the keys it presses. It also keeps out the up and down, or left and right, that the game's grid cursor
--- loops on forever when it is off its active area, as on a character select's leave button.
--- @arg seed  the seed every choice comes from, 1 if left out
--- @arg minutes  how long to explore, in minutes of 60hz frames, 10 if left out
--- @arg stuckSeconds  how long a screen may take no input before the run fails, 30 if left out
local ScriptRunner = require("tools.panelAttackControlRuntime.ScriptRunner")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local logger = require("common.lib.logger")
local consts = require("common.engine.consts")
local TcpClient = require("client.src.network.TcpClient")

local FRAMES_PER_SECOND = 60
-- entries the bot never picks: playing online reaches the public server, and quitting closes the game under the run
local AVOIDED_ENTRIES = {"mm_2_vs_online", "mm_quit"}
-- in a match: the first player's moves, swaps and raises, raise weighted up so a mashed stack tops out and the match ends
local MATCH_KEYS = {
  {key = "up", weight = 4}, {key = "down", weight = 4}, {key = "left", weight = 4}, {key = "right", weight = 4},
  {key = "z", weight = 5}, {key = "x", weight = 5}, {key = "c", weight = 6}, {key = "v", weight = 2},
  {key = "y", weight = 1}, {key = "u", weight = 1}, {key = "escape", weight = 0.15},
}
-- on a screen without a menu the bot can read: the keys every screen takes, confirm weighted up to move forward
local SCREEN_KEYS = {
  {key = "up", weight = 3}, {key = "down", weight = 3}, {key = "left", weight = 3}, {key = "right", weight = 3},
  {key = "return", weight = 4}, {key = "z", weight = 4}, {key = "x", weight = 1}, {key = "escape", weight = 1},
  {key = "c", weight = 0.5}, {key = "space", weight = 0.5}, {key = "j", weight = 0.5}, {key = "backspace", weight = 0.3},
}
-- a match's result screen ignores presses for its first second
local RESULT_KEYS = {
  {key = "return", weight = 3}, {key = "z", weight = 3}, {key = "x", weight = 1}, {key = "escape", weight = 1},
}
-- the input device overlay claims a keyboard for a key held a quarter of a second
local CLAIM_FRAMES = 24
-- a match two local players finished leaves its result screen only on a key held half a second
local RESULT_HOLD_FRAMES = 40
-- the keys that back out of a screen, tried in turn once a screen stops taking input
local BACK_KEYS = {"escape", "x", "backspace", "return"}
-- match setup leaves only on back held for longer than half a second
local SETUP_LEAVE_FRAMES = math.ceil(menus.LEAVE_SECONDS * FRAMES_PER_SECOND)
-- frames between back out presses, long enough for a scene transition to start
local BACK_OUT_INTERVAL = 30
-- a scene the run has spent this long in, over all its visits, has had its turn: from then on every step in it tries to
-- leave, so one puzzle set or one menu does not take the whole run
local SCENE_BUDGET_FRAMES = 90 * FRAMES_PER_SECOND

-- The entries of the menu that takes input, and that menu
---@return table[]? entries
---@return table? menu
local function getMenuEntries()
  local menu = ScriptRunner.getActiveMenu(gameState.findTopScene())
  if not menu or not menu.selectedIndex then
    return nil, menu
  end
  local entries = menu.menuItems or menu.children
  if not entries or #entries == 0 then
    return nil, menu
  end

  return entries, menu
end

---@param label string?
---@return boolean
local function isAvoided(label)
  if type(label) ~= "string" then
    return false
  end
  for _, avoided in ipairs(AVOIDED_ENTRIES) do
    if label == avoided then
      return true
    end
  end

  return string.find(string.lower(label), "online", 1, true) ~= nil
end

-- Picks a key from a weighted list with the run's own generator
---@param rng love.RandomGenerator
---@param keys {key: string, weight: number}[]
---@return string
local function pickKey(rng, keys)
  local total = 0
  for _, choice in ipairs(keys) do
    total = total + choice.weight
  end
  local roll = rng:random() * total
  for _, choice in ipairs(keys) do
    roll = roll - choice.weight
    if roll <= 0 then
      return choice.key
    end
  end

  return keys[#keys].key
end

-- The direction keys that would hang the game: a grid cursor off its active area, as back leaves a character select's
-- cursor on the leave button below it, makes GridCursor:move wrap inside the area waiting to come back to the cursor's row
-- or column, so a move along that axis with nothing selectable in the area never ends
---@return table<string, boolean>
local function getHangingDirectionKeys()
  local scene = gameState.findTopScene()
  local hanging = {}
  for _, cursor in ipairs(scene and scene.ui and scene.ui.cursors or {}) do
    local position, area = cursor.selectedGridPos, cursor.activeArea
    if position and area then
      if position.y < area.y1 or position.y > area.y2 then
        hanging.up, hanging.down = true, true
      end
      if position.x < area.x1 or position.x > area.x2 then
        hanging.left, hanging.right = true, true
      end
    end
  end

  return hanging
end

-- A weighted key list without the keys left out
---@param keys {key: string, weight: number}[]
---@param leftOut table<string, boolean>
---@return {key: string, weight: number}[]
local function getKeysWithout(keys, leftOut)
  local kept = {}
  for _, choice in ipairs(keys) do
    if not leftOut[choice.key] then
      kept[#kept + 1] = choice
    end
  end

  return kept
end

-- The highlight on a screen built of parts that take the presses in turn, which no menu the bot reads shows: the input
-- configuration's row of configurations, its key rows and its row of buttons
---@return string?
local function getFocusedPartSelection()
  local scene = gameState.findTopScene()
  if not (scene and scene.getPart and scene.focusedPart) then
    return nil
  end
  local part = scene:getPart(scene.focusedPart)
  local group = part.buttonGroup

  return table.concat({tostring(scene.focusedPart), tostring(part.selectedIndex or part.selectedButtonIndex
                       or (group and group.selectedIndex)), tostring(scene.configIndex)}, ":")
end

-- Whether the screen is the input configuration with its picked configuration partly bound, whose back stays shut until the
-- configuration is finished, cleared or reset
---@return boolean
local function isInputConfigurationPartlyBound()
  local scene = gameState.findTopScene()
  local configuration = scene and scene.configIndex and GAME.input.inputConfigurations[scene.configIndex]

  return configuration ~= nil and not configuration:isEmpty() and not configuration:isFullyConfigured()
end

-- Whether two saved key maps, as inputManager:getSaveKeyMap gives them, bind every key name of every configuration alike
---@param first table<integer, table<string, string>>
---@param second table<integer, table<string, string>>
---@return boolean
local function isSameKeyMap(first, second)
  for i, configuration in ipairs(first) do
    for _, keyName in ipairs(consts.KEY_NAMES) do
      if configuration[keyName] ~= (second[i] or {})[keyName] then
        return false
      end
    end
  end

  return #first == #second
end

-- Puts every configuration's bindings back to a saved key map, as inputManager:getSaveKeyMap gives it, and saves them
---@param keyMap table<integer, table<string, string>>
local function restoreKeyMap(keyMap)
  local input = GAME.input
  for i, configuration in ipairs(input.inputConfigurations) do
    for _, keyName in ipairs(consts.KEY_NAMES) do
      configuration[keyName] = keyMap[i] and keyMap[i][keyName]
    end
    input:updateInputConfiguration(configuration)
  end
  input:updateUnconfiguredJoysticksCache()
  input:writeKeyConfigurationToFile()
end

-- The key that is back for the first player with a column on match setup, which takes no other device's keys. Nil on another
-- screen, and while the player has no device.
---@return string?
local function getSetupBackKey()
  local scene = gameState.findTopScene()
  local column = scene and gameState.findSetupColumn(scene)
  local configuration = column and column.player.inputConfiguration

  return configuration and configuration.Swap2
end

-- Everything the bot can see change when an input takes effect: the scene stack, the menu and its highlighted entry and
-- value, the highlight on a screen of parts or in match setup's columns, and the whole state summary, which carries the
-- match clock, the cursors and the overlay
---@param bot ScriptBot
---@return string
local function getScreenFingerprint(bot)
  local scenes = GAME and GAME.navigationStack and GAME.navigationStack.scenes or {}
  local _, menu = getMenuEntries()
  local topScene = gameState.findTopScene()

  return table.concat({tostring(#scenes), tostring(menu), tostring(menu and menu.selectedIndex),
                       tostring(bot:getSelectedEntryLabel()), tostring(bot:getSelectedEntryValue()),
                       tostring(getFocusedPartSelection()),
                       tostring(topScene and gameState.describeSetupSelections(topScene)), bot:summarizeState()}, "|")
end

-- Replaces what would reach outside the game while the bot explores, and returns how to put each back. A blocked call is
-- written to the input log so a run that reached one shows where.
---@param note fun(message: string)
---@return fun() restore
local function blockOutsideEffects(note)
  local originals = {
    openURL = love.system.openURL,
    showMessageBox = love.window.showMessageBox,
    quit = love.event.quit,
    connectToServer = TcpClient.connectToServer,
  }
  love.system.openURL = function(url)
    note("blocked openURL " .. tostring(url))
    return false
  end
  love.window.showMessageBox = function(title)
    note("blocked showMessageBox " .. tostring(title))
    return true
  end
  love.event.quit = function()
    note("blocked quit")
  end
  TcpClient.connectToServer = function(_, ip, port)
    note("blocked connectToServer " .. tostring(ip) .. ":" .. tostring(port))
    return false
  end

  return function()
    love.system.openURL = originals.openURL
    love.window.showMessageBox = originals.showMessageBox
    love.event.quit = originals.quit
    TcpClient.connectToServer = originals.connectToServer
  end
end

-- Catches the first ERROR or WARN line the game logs while the bot explores, and returns how to stop catching
---@param caught {message: string?, frame: integer?}
---@param frame fun(): integer
---@return fun() restore
local function catchLoggedProblems(caught, frame)
  local warn, error = logger.warn, logger.error
  local function wrapToCatch(level, original)
    return function(message)
      if caught.message == nil then
        caught.message = level .. ": " .. tostring(message)
        caught.frame = frame()
      end
      return original(message)
    end
  end
  logger.warn = wrapToCatch("WARN", warn)
  logger.error = wrapToCatch("ERROR", error)

  return function()
    logger.warn, logger.error = warn, error
  end
end

return function(bot)
  local seed = tonumber(bot:getArg("seed", "1"))
  local minutes = tonumber(bot:getArg("minutes", "10"))
  local stuckSeconds = tonumber(bot:getArg("stuckSeconds", "30"))
  if not seed or not minutes or not stuckSeconds then
    bot:fail("seed, minutes and stuckSeconds must be numbers")
    return
  end
  local endFrame = math.floor(minutes * 60 * FRAMES_PER_SECOND)
  local stuckFrames = math.floor(stuckSeconds * FRAMES_PER_SECOND)
  local backOutFrames = math.floor(stuckFrames / 3)

  local rng = love.math.newRandomGenerator(seed)
  -- the game draws its match seeds from these, so matches repeat with the run
  math.randomseed(seed)
  love.math.setRandomSeed(seed)

  local inputsPath = bot:getResultsPath("inputs.log")
  local inputs = inputsPath and io.open(inputsPath, "w")
  if inputs then
    inputs:setvbuf("line")
    inputs:write(string.format("# explore/monkey seed=%d minutes=%s stuckSeconds=%s\n", seed, tostring(minutes),
                               tostring(stuckSeconds)))
  end
  local function note(message)
    if inputs then
      inputs:write(string.format("%d\t%s\t%s\n", bot:getFrame(), tostring(bot:getSceneName()), message))
    end
  end

  local caught = {}
  local restoreLogger = catchLoggedProblems(caught, function()
    return bot:getFrame()
  end)
  local restoreOutside = blockOutsideEffects(note)
  local function restore()
    restoreLogger()
    restoreOutside()
    if inputs then
      inputs:close()
      inputs = nil
    end
  end

  -- the bindings the run started with: mashing on the input configuration can rebind the keys the bot presses, and a
  -- keyboard whose select and directions moved elsewhere leaves every other screen taking none of its presses
  ---@type table<integer, table<string, string>>?
  local startingKeyMap

  local framesInScene, scenesInOrder = {}, {}
  local lastFingerprint, lastChangeFrame, lastCountedFrame = nil, bot:getFrame(), bot:getFrame()
  local backOutPresses = 0

  -- Counts the frames since the last look against the scene now on top
  local function countSceneFrames()
    local scene = tostring(bot:getSceneName())
    if not framesInScene[scene] then
      framesInScene[scene] = 0
      scenesInOrder[#scenesInOrder + 1] = scene
    end
    framesInScene[scene] = framesInScene[scene] + bot:getFrame() - lastCountedFrame
    lastCountedFrame = bot:getFrame()
  end

  local function press(key, holdFrames, waitFrames)
    note(key .. " " .. holdFrames .. " " .. waitFrames)
    bot:press(key, holdFrames)
    bot:wait(waitFrames)
  end

  local function summarizeScenes()
    local parts = {}
    for _, scene in ipairs(scenesInOrder) do
      parts[#parts + 1] = string.format("%s %.0fs", scene, framesInScene[scene] / FRAMES_PER_SECOND)
    end

    return table.concat(parts, ", ")
  end

  local function failWith(reason)
    countSceneFrames()
    note("FAILED " .. reason)
    bot:takeShot("failure")
    bot:log("seed " .. seed .. " visited: " .. summarizeScenes())
    restore()
    bot:fail(reason)
  end

  -- Moves the highlight of the menu that takes input onto an entry and opens or changes it
  -- Walks the highlight to the target entry, and says whether the menu is still up with that entry highlighted
  local function highlight(entries, menu, target)
    local direction = target < menu.selectedIndex and "up" or "down"
    local turned = false
    for _ = 1, #entries do
      if menu.selectedIndex == target or ScriptRunner.getActiveMenu(gameState.findTopScene()) ~= menu then
        break
      end
      local before = menu.selectedIndex
      press(direction, 2, 6)
      -- a key the run rebound no longer moves the highlight, so the other way round the menu is the way to the entry
      if menu.selectedIndex == before and not turned then
        direction, turned = direction == "up" and "down" or "up", true
      end
    end
    return ScriptRunner.getActiveMenu(gameState.findTopScene()) == menu and not isAvoided(bot:getSelectedEntryLabel())
  end

  local function useMenu(entries, menu, target)
    if isAvoided(ScriptRunner.getEntryLabel(entries[target])) then
      press("x", 2, 20)
      return
    end
    if not highlight(entries, menu, target) then
      return
    end
    local roll = rng:random()
    if bot:getSelectedEntryValue() ~= nil and roll < 0.5 then
      local key = rng:random() < 0.5 and "left" or "right"
      for _ = 1, rng:random(1, 4) do
        press(key, 2, 8)
      end
    elseif roll < 0.9 then
      press(rng:random() < 0.7 and "return" or "z", 2, 20)
    else
      press(rng:random() < 0.5 and "escape" or "x", 2, 20)
    end
  end

  -- Takes one step of exploring the screen as it stands
  local function explore(state)
    if state.overlayActive then
      press(rng:random() < 0.8 and "z" or "j", CLAIM_FRAMES, 10)
    elseif state.matchEnded then
      press(pickKey(rng, RESULT_KEYS), RESULT_HOLD_FRAMES, rng:random(20, 60))
    elseif state.matchClock ~= nil and not state.matchPaused then
      press(pickKey(rng, MATCH_KEYS), rng:random(1, 6), rng:random(0, 6))
    else
      local entries, menu = getMenuEntries()
      if entries and menu and rng:random() < 0.85 then
        useMenu(entries, menu, rng:random(1, #entries))
      else
        local holdFrames = rng:random() < 0.1 and rng:random(10, 40) or 2
        press(pickKey(rng, getKeysWithout(SCREEN_KEYS, getHangingDirectionKeys())), holdFrames, rng:random(4, 20))
      end
    end
  end

  -- Tries to leave the scene: a menu's last entry is its back, leave or abort, match setup has back held, and escape leaves or
  -- pauses everything else. A menu whose last entry is one the run avoids, such as the main menu's quit, is explored instead, and so is the device
  -- overlay, which takes no back until a device is claimed, and the input configuration while its picked configuration is
  -- partly bound.
  local function leave(state)
    local entries, menu = getMenuEntries()
    local setupBackKey = getSetupBackKey()
    if state.overlayActive or isInputConfigurationPartlyBound() then
      explore(state)
    elseif setupBackKey then
      press(setupBackKey, SETUP_LEAVE_FRAMES, 20)
    elseif not (entries and menu) then
      press("escape", 2, 20)
    elseif isAvoided(ScriptRunner.getEntryLabel(entries[#entries])) then
      explore(state)
    elseif highlight(entries, menu, #entries) then
      press("return", 2, 20)
    else
      press("escape", 2, 20)
    end
  end

  bot:log(string.format("exploring with seed %d for %s minutes, stuck after %ss", seed, tostring(minutes),
                        tostring(stuckSeconds)))
  local function exploreUntilTheEnd()
    while bot:getFrame() < endFrame do
      if caught.message then
        failWith(string.format("the game logged %s (frame %d)", caught.message, caught.frame))
        return
      end
      local stepStartFrame = bot:getFrame()
      if startingKeyMap == nil and bot:getSceneName() ~= nil then
        startingKeyMap = GAME.input:getSaveKeyMap()
      end
      if startingKeyMap and bot:getSceneName() ~= "InputConfigMenuScene"
         and not isSameKeyMap(GAME.input:getSaveKeyMap(), startingKeyMap) then
        restoreKeyMap(startingKeyMap)
        note("restored the key bindings the run started with")
      end
      local fingerprint = getScreenFingerprint(bot)
      if fingerprint ~= lastFingerprint then
        lastFingerprint, lastChangeFrame, backOutPresses = fingerprint, bot:getFrame(), 0
      end
      countSceneFrames()
      local overstayed = framesInScene[tostring(bot:getSceneName())] > SCENE_BUDGET_FRAMES
      local unchanged = bot:getFrame() - lastChangeFrame
      if unchanged > stuckFrames then
        failWith(string.format("%s took no input for %ds: %s", tostring(bot:getSceneName()), stuckSeconds, bot:summarizeState()))
        return
      end
      if unchanged > backOutFrames then
        backOutPresses = backOutPresses + 1
        local state = bot:getState()
        local setupBackKey = getSetupBackKey()
        if backOutPresses == 1 and isInputConfigurationPartlyBound() then
          note("configuration " .. tostring(gameState.getTopScene().configIndex) .. " is partly bound, so back stays shut")
        end
        if state.overlayActive or isInputConfigurationPartlyBound() then
          -- the device overlay takes no back until a device is claimed, nor the input configuration until its picked
          -- configuration is whole or empty
          explore(state)
        elseif setupBackKey then
          press(setupBackKey, SETUP_LEAVE_FRAMES, BACK_OUT_INTERVAL)
        else
          press(BACK_KEYS[(backOutPresses - 1) % #BACK_KEYS + 1], state.matchEnded and RESULT_HOLD_FRAMES or 2,
                BACK_OUT_INTERVAL)
        end
      elseif bot:getSceneName() == nil then
        bot:wait(10)
      elseif overstayed then
        leave(bot:getState())
      else
        explore(bot:getState())
      end
      -- the script runs inside the game's frame, so a step that pressed nothing would spin forever and freeze the game
      if bot:getFrame() == stepStartFrame then
        bot:wait(1)
      end
    end
  end

  -- the logger and the blocked calls belong to the game again even when the script itself fails
  local ok, problem = pcall(exploreUntilTheEnd)
  if not ok then
    restore()
    error(problem, 0)
  end

  countSceneFrames()
  bot:log("seed " .. seed .. " visited: " .. summarizeScenes())
  restore()
  bot:quit()
end
