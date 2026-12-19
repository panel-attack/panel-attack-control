--- Photograph every kind of art the art filtering touches, in the scene that draws it, as each first appears
--- --source=replay plays a saved replay and photographs the board, a chain card, a combo card and a telegraph icon.
--- --source=training plays training's Armageddon Mode and photographs the metal telegraph icon and metal garbage landing.
--- --source=puzzle plays the puzzle set "artTest Metal" from the profile's puzzles folder, swaps once at the start cursor
--- and photographs metal garbage flashing as the match under it clears it.
--- Logs the filter and pixel size of every texture behind those shots, and each shot's canvas rectangle for cropping.
--- A replay draws its own panel set, characters and stage, so edit a copy to choose them; training and puzzles use --panels.
--- @required source  replay, training or puzzle
--- @arg file  Part of the replay's file name under this profile's replays folder, for --source=replay
--- @arg panels  id of the panel set to play training and the puzzle with
--- @arg character  id of the character to play training with
--- @arg stage  id of the stage to play training on
--- @arg moments  comma separated moments to photograph instead of the source's own
--- @arg scale  canvas scale the run has to be at, fails otherwise; any scale if left out
local fileUtils = require("client.src.FileUtils")
local save = require("client.src.save")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- a card is fully risen this many frames into its animation
local CARD_RISEN_FRAME = 12
-- a telegraph icon only shows once the attack sprite has reached it
local TELEGRAPH_SHOWN_FRAME = GARBAGE_TRANSIT_TIME + 2
-- the panel set's metal ends, middle and flash are 16 canvas units tall
local PANEL = 16
-- how long the board keeps drawing after a match is decided
local AFTER_END_FRAMES = 120
local TRAINING_PATTERN = "Armageddon Mode"
-- a custom clear puzzle in the profile's puzzles folder: its first swap matches three panels under a row of metal
local METAL_PUZZLE_SET = "artTest Metal"

local function describe(name, texture)
  if not texture then
    return name .. ": none"
  end
  return string.format("%s: %s, %dx%d pixels at dpi scale %g", name, texture:getFilter(), texture:getPixelWidth(),
                       texture:getPixelHeight(), texture:getDPIScale())
end

local function logRect(bot, name, stack, x, y, width, height)
  local scale = stack.gfxScale
  bot:log(string.format("rect %s %d %d %d %d", name, x * scale, y * scale, width * scale, height * scale))
end

local function logTextures(bot)
  local player = gameState.getCurrentMatch().players[1]
  local panelSet = panels[player.settings.panelId]
  local character = characters[player.settings.characterId]
  local stage = stages[gameState.getCurrentMatch().stageId]
  bot:log("panels " .. panelSet.id .. ", character " .. character.id .. ", stage " .. tostring(stage and stage.id) .. ", theme "
    .. config.theme)
  bot:log(describe("panel sheet", panelSet.sheets[1]))
  bot:log(describe("metal end", panelSet.images.metals.left))
  bot:log(describe("metal middle", panelSet.images.metals.mid))
  bot:log(describe("garbage flash", panelSet.images.metals.flash))
  bot:log(describe("telegraph 1-wide", character.telegraph_garbage_images[1][1]))
  bot:log(describe("telegraph 3-tall", character.telegraph_garbage_images[3][6]))
  bot:log(describe("telegraph metal", character.telegraph_garbage_images["metal"]))
  bot:log(describe("telegraph attack", character.telegraph_garbage_images["attack"]))
  bot:log(describe("stage background", stage and stage.images.background))
  bot:log(describe("chain card 2", GAME.theme.images.IMG_cards[true][2]))
  bot:log(describe("combo card 4", GAME.theme.images.IMG_cards[false][4]))
end

local function findRisenCard(stack, isChain)
  if not stack.card_q then
    return
  end
  for i = stack.card_q.first, stack.card_q.last do
    local card = stack.card_q[i]
    if card.chain == isChain and card.frame == CARD_RISEN_FRAME then
      return card
    end
  end
end

local function findShownTelegraph(sender, isMetal)
  if not sender.engine.outgoingGarbage then
    return
  end
  for _, garbage in ipairs(sender.engine.outgoingGarbage.stagedGarbage) do
    if sender.engine.stopWatch - garbage.frameEarned >= TELEGRAPH_SHOWN_FRAME and not garbage.isChain
        and (garbage.isMetal or false) == isMetal then
      return garbage
    end
  end
end

local function findMetalPanel(stack, state)
  local engine = stack.engine
  if not engine.panels then
    return
  end
  for row = 1, math.min(engine.height, #engine.panels) do
    for col = 1, engine.width do
      local panel = engine.panels[row][col]
      if panel.metal and panel.isGarbage and (state == nil or panel.state == state) then
        return row, col
      end
    end
  end
end

-- Each moment is checked every frame on both stacks and photographed the first time it holds.
-- check returns the canvas rectangle of what it found, or nothing.
local MOMENTS = {
  {name = "chain-card", check = function(stack)
    local card = findRisenCard(stack, true)
    if card then
      return stack.panelOriginX + (card.x - 1) * PANEL, stack.panelOriginY + (11 - card.y) * PANEL + stack.engine.displacement - 10,
             PANEL, PANEL
    end
  end},
  {name = "combo-card", check = function(stack)
    local card = findRisenCard(stack, false)
    if card then
      return stack.panelOriginX + (card.x - 1) * PANEL, stack.panelOriginY + (11 - card.y) * PANEL + stack.engine.displacement - 10,
             PANEL, PANEL
    end
  end},
  {name = "telegraph", check = function(stack)
    if findShownTelegraph(stack, false) then
      -- the icons sit in a strip above the stack the garbage is headed for
      local receiver = stack.garbageTarget or stack
      return receiver.frameOriginX, receiver.frameOriginY - 20, receiver:canvasWidth() / receiver.gfxScale, 20
    end
  end},
  {name = "telegraph-metal", check = function(stack)
    if findShownTelegraph(stack, true) then
      local receiver = stack.garbageTarget or stack
      return receiver.frameOriginX, receiver.frameOriginY - 20, receiver:canvasWidth() / receiver.gfxScale, 20
    end
  end},
  {name = "metal-garbage", check = function(stack)
    local row, col = findMetalPanel(stack, "normal")
    if row then
      return stack.panelOriginX, stack.panelOriginY + (11 - row) * PANEL + stack.engine.displacement, 6 * PANEL, PANEL
    end
  end},
  {name = "metal-flash", check = function(stack)
    local row = findMetalPanel(stack, "matched")
    if row then
      local panel
      for col = 1, stack.engine.width do
        if stack.engine.panels[row][col].state == "matched" then
          panel = stack.engine.panels[row][col]
          break
        end
      end
      local flashTime = panel.initial_time - panel.timer
      -- the flash image alternates with the popped image two frames at a time
      if flashTime < stack.engine.levelData.frameConstants.FLASH and flashTime % 4 < 2 then
        return stack.panelOriginX, stack.panelOriginY + (11 - row) * PANEL + stack.engine.displacement, 6 * PANEL, PANEL
      end
    end
  end},
}

local function findReplay(text)
  for _, record in ipairs(fileUtils.getFilteredFilesRecursive("replays")) do
    if string.find(record.filename, text, 1, true) then
      return record.directory, record.filename
    end
  end
end

-- The replay browser's folder shown, listing its files: a folder on a menu of its own, the browser's own root, or on an older
-- checkout the current level of the menu screen holding the folders
---@param scene table the scene shown
---@return table
local function getShownReplayFolder(scene)
  if scene.menuScreen then
    return scene.menuScreen:getCurrentLevel()
  end
  return scene.options or scene.rootMenu
end

-- How many rows below the one the replay browser opens on the replay's row is: the browser of folder menus opens on the folder's
-- first replay and lists the rest after it in its file order, the old one opened on the parent entry above the folder's items
---@param directory string
---@param filename string
---@return integer?
local function findReplayRowOffset(directory, filename)
  local scene = gameState.getTopScene()
  if not menus.getShownPage(scene) then
    for i, item in ipairs(fileUtils.getFilteredDirectoryItems(directory)) do
      if item == filename then
        -- the old browser's info screen comes after this, which openSelectedReplay steps through from the row above
        return i - 1
      end
    end
    return nil
  end
  local folder = getShownReplayFolder(scene)
  for i = 1, folder.listed do
    if folder.files[i]:sub(-#filename) == filename then
      return i - 1
    end
  end
end

local function startReplay(bot)
  local directory, filename = findReplay(bot:getArg("file"))
  if not directory then
    bot:fail("no replay with '" .. bot:getArg("file") .. "' in its name")
  end
  bot:log("replay " .. directory .. "/" .. filename)
  if menus.hasGoToLatest() then
    menus.watchDroppedReplay(bot, directory .. "/" .. filename)
    return
  end
  -- The browser opens on the folder of the last replay saved
  GAME.lastReplayPath = directory
  menus.openMainMenuEntry(bot, "mm_replay_browser", "ReplayBrowserScene")
  local downs = findReplayRowOffset(directory, filename)
  if not downs then
    bot:fail("the browser does not list " .. filename .. " in " .. directory)
  end
  for _ = 1, downs do
    bot:tap("down", 8)
  end
  menus.openSelectedReplay(bot)
end

local function choosePlayerMods(bot, player)
  player:setPanels(bot:getArg("panels"))
  if player.settings.panelId ~= bot:getArg("panels") then
    bot:fail("no panel set " .. tostring(bot:getArg("panels")))
  end
  if bot:getArg("character") then
    player:setCharacter(bot:getArg("character"))
  end
  if bot:getArg("stage") then
    player:setStage(bot:getArg("stage"))
  end
end

local function startTraining(bot)
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenuScene")
  local pattern
  for _, value in ipairs(save.readAttackFiles("training")) do
    if value.name == TRAINING_PATTERN then
      pattern = value
    end
  end
  if not pattern then
    bot:fail("no training pattern called " .. TRAINING_PATTERN)
  end
  gameState.getTopScene():goToCharacterSelect(pattern)
  bot:waitForScene("CharacterSelectVsSelfScene", menus.SCENE_FRAMES)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap})
  choosePlayerMods(bot, GAME.localPlayer)
  bot:wait(30)
  menus.readyUp(bot, "CharacterSelectVsSelfScene")
  bot:waitForScene(menus.getTrainingGameSceneName(), menus.SCENE_FRAMES)
end

local function startPuzzle(bot)
  choosePlayerMods(bot, GAME.localPlayer)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  -- the puzzle menu needs a claimed device, and the overlay that claims one wants a button held
  bot:repeatUntil(function()
    bot:press("return", 20)
  end, function(state)
    return state.hasDevice == true
  end, 20, 30)
  local scene = gameState.getTopScene()
  local indices = puzzleSetPath.findSetIndices(scene.rootPuzzleSet, METAL_PUZZLE_SET)
  if not indices then
    bot:fail("no puzzle set named " .. METAL_PUZZLE_SET)
  end
  scene.currentPuzzleSetIndices = indices
  scene:startGame(scene.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(scene.rootPuzzleSet, indices, 1))
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:waitSeconds(1)
  bot:tap(menus.PLAYER_KEYS[1].swap, 2)
end

local SOURCES = {
  replay = {start = startReplay, moments = {"chain-card", "combo-card", "telegraph"}},
  training = {start = startTraining, moments = {"telegraph-metal", "metal-garbage"}},
  puzzle = {start = startPuzzle, moments = {"metal-flash"}},
}

return function(bot)
  local source = SOURCES[bot:getArg("source")]
  if not source then
    bot:fail("--source has to be replay, training or puzzle")
  end
  menus.waitForMainMenu(bot)
  bot:log("canvas scale " .. GAME.canvasXScale)
  local scale = tonumber(bot:getArg("scale"))
  if scale and GAME.canvasXScale ~= scale then
    bot:fail("the canvas is at " .. GAME.canvasXScale .. "x, not " .. scale .. "x")
  end

  source.start(bot)
  menus.checkClockRuns(bot)
  logTextures(bot)
  local stack = gameState.getCurrentMatch().stacks[1]
  logRect(bot, "board", stack, stack.frameOriginX, stack.frameOriginY, stack:canvasWidth() / stack.gfxScale, stack.baseHeight)
  bot:takeShot("board")

  local moments = source.moments
  if bot:getArg("moments") then
    moments = {}
    for name in bot:getArg("moments"):gmatch("[^,]+") do
      moments[#moments + 1] = name
    end
  end
  local wanted = {}
  for _, name in ipairs(moments) do
    wanted[name] = true
  end
  local missing = #moments
  -- a clear puzzle is won as soon as its last garbage is matched, before that garbage has flashed
  local framesAfterEnd = 0
  while framesAfterEnd < AFTER_END_FRAMES and missing > 0 do
    if bot:hasMatchEnded() then
      framesAfterEnd = framesAfterEnd + 1
    end
    for _, moment in ipairs(MOMENTS) do
      for _, matchStack in ipairs(gameState.getCurrentMatch().stacks) do
        if wanted[moment.name] then
          local x, y, width, height = moment.check(matchStack)
          if x then
            wanted[moment.name] = nil
            missing = missing - 1
            logRect(bot, moment.name, matchStack, x, y, width, height)
            bot:takeShot(moment.name)
          end
        end
      end
    end
    bot:wait(1)
  end
  if missing == 0 then
    bot:quit()
  end

  local names = {}
  for name in pairs(wanted) do
    names[#names + 1] = name
  end
  table.sort(names)
  bot:fail("the match ended without " .. table.concat(names, ", "))
end
