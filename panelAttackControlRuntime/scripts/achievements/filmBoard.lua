--- Film a board written as a puzzle stack string played with a given list of inputs, frame by frame
--- PNG frames go into capture/achievements/<name>/ in the save folder, with events.tsv beside them: one line per
--- swap, match, chain link and combo, by frame. Made to show what an achievement detector counts and its near misses.
--- @arg stack the board, 6 characters per row, top row first; needed unless puzzle is given
--- @arg puzzle a default puzzle as <set name>:<index>, such as puzzle_set_name_intermediate_inserts:1, played with
--- its recorded solution instead of a stack and plan
--- @arg cursor the cursor's start as row,column, default 1,1
--- @arg plan the inputs as space separated tokens: wN waits N frames, s swaps, u d l r move the cursor, R raises, and
--- buttons joined with + press together, such as r+s; default w2 s
--- @arg tail frames filmed after the plan ends, default 180
--- @arg name the film's folder, default board
--- @arg garbageBuffer the colors garbage on the board converts into, as a puzzle's GarbagePanelBuffer
--- @arg level the level the board is played at, default 10
--- @arg watch columns whose panels are logged to events.tsv whenever their states change, such as 2,3
-- It draws frames itself rather than through filming.lua, which needs the CPU branch's InputBudget and so does not
-- load on beta.
local Puzzle = require("common.engine.Puzzle")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local ClientMatch = require("client.src.ClientMatch")
local Player = require("client.src.Player")
local levelPreset = require("tools.panelAttackControlRuntime.scripts.lib.levelPreset")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local PuzzleLibrary = require("client.src.PuzzleLibrary")
local consts = require("common.engine.consts")
local InputCompression = require("common.data.InputCompression")

local BACKGROUND = {0.05, 0.05, 0.07}

-- the bit each token sets in an input symbol, as KeyDataEncoding packs them
local TOKEN_BITS = {r = 1, l = 2, d = 4, u = 8, s = 16, R = 32}

-- Turns the plan's tokens into one input per frame; a move or swap is pressed for a single frame
---@param plan string
---@return string inputs
---@return integer swaps
local function toInputs(plan)
  local inputs, swaps = {}, 0
  for token in plan:gmatch("%S+") do
    local waits = token:match("^w(%d+)$")
    if waits then
      inputs[#inputs + 1] = string.rep(KeyDataEncoding.idle, assert(tonumber(waits)))
    else
      -- buttons joined with + are pressed on the same frame, such as r+s
      local bits = 0
      for button in token:gmatch("[^+]+") do
        if not TOKEN_BITS[button] then
          error("unknown plan token " .. token)
        end
        bits = bits + TOKEN_BITS[button]
        if button == "s" then
          swaps = swaps + 1
        end
      end
      inputs[#inputs + 1] = KeyDataEncoding.base64encode[bits + 1]
    end
  end
  return table.concat(inputs), swaps
end

---@param level integer
---@return Player
local function createFilmedPlayer(level)
  local player = Player.createLocalPlayerFromConfig()
  -- not local: a local stack sends its own inputs and would fight the scripted ones
  player.isLocal = false
  levelPreset.hold(player, level)
  player:setInputMethod("controller")
  player.playerNumber = 1
  player:setCharacter("PA_Esme")
  return player
end

---@param puzzle Puzzle
---@param level integer
---@return ClientMatch
local function startMatch(puzzle, level)
  config.popfx = false
  local mode = puzzle:toGameMode()
  -- a board with nothing left to match would end the match while the chain it shows is still popping
  mode.matchRules.stackWinConditions = {}
  local clientMatch = ClientMatch.createFromGameMode({createFilmedPlayer(level)}, mode, puzzle:toPanelSource(false), false)
  clientMatch:start()
  local stack = matchStacks.getPlayerStack(clientMatch)
  if stack.character and not next(stack.character.garbagePrerenders or {}) then
    stack.character:graphics_init(true, false)
  end
  stack.drawCharacter = function() end
  stack.currentShakeOffset = function()
    return 0
  end
  stack.engine:setMaxRunsPerFrame(1)
  return clientMatch
end

local canvas
---@param stack PlayerStack
---@param path string
local function captureFrame(stack, path)
  local scale = stack.gfxScale
  local width, height = stack.baseWidth * scale, stack.baseHeight * scale
  if canvas == nil or canvas:getWidth() ~= width or canvas:getHeight() ~= height then
    canvas = love.graphics.newCanvas(width, height)
  end
  love.graphics.setCanvas(canvas)
  love.graphics.clear(BACKGROUND[1], BACKGROUND[2], BACKGROUND[3], 1)
  love.graphics.push("transform")
  local offsetX, offsetY = -stack.frameOriginX * scale, -stack.frameOriginY * scale
  love.graphics.translate(offsetX, offsetY)
  stack:render(false, offsetX, offsetY)
  -- the chain and combo cards, which the game draws over the stack after the attack sprites
  stack:drawCards()
  love.graphics.pop()
  love.graphics.setCanvas()
  canvas:newImageData():encode("png", path)
end

---@param engine Stack
---@return string[] events
local function watch(engine)
  local events = {}
  local function recordEvent(event)
    events[#events + 1] = "frame " .. engine.clock .. ": " .. event
  end
  engine:connectSignal("panelsSwapped", events, function()
    recordEvent("swap")
  end)
  engine:connectSignal("matched", events, function(_, _, _, isChainLink, comboSize, metalCount, garbageCount)
    recordEvent("match of " .. comboSize .. (isChainLink and (", chain link, counter x" .. engine.chain_counter) or "")
         .. (garbageCount > 0 and (", clears " .. garbageCount .. " garbage panels") or ""))
  end)
  return events
end

-- One line per watched column listing its panels bottom up as color:state, empty cells as -
---@param engine Stack
---@param columns integer[]
---@return string
local function describeColumns(engine, columns)
  local lines = {}
  for _, column in ipairs(columns) do
    local cells = {}
    for row = 1, engine.height do
      local panel = engine.panels[row][column]
      if panel.color == 0 and panel.state == "normal" then
        cells[#cells + 1] = "-"
      else
        cells[#cells + 1] = panel.color .. ":" .. panel.state .. (panel.chaining and "*" or "")
      end
    end
    while cells[#cells] == "-" do
      cells[#cells] = nil
    end
    lines[#lines + 1] = "column " .. column .. " " .. table.concat(cells, " ")
  end
  return table.concat(lines, " | ")
end

---@param clientMatch ClientMatch
---@param inputs string
---@param directory string
---@param watchColumns integer[]
---@param events string[]
---@return integer frames
local function record(clientMatch, inputs, directory, watchColumns, events)
  local stack = matchStacks.getPlayerStack(clientMatch)
  stack.engine:receiveConfirmedInput(inputs)
  love.filesystem.createDirectory(directory)
  local frames = 0
  local lastStates
  while stack.engine.clock < #inputs and not clientMatch.engine:hasEnded() do
    local clock = stack.engine.clock
    if #watchColumns > 0 then
      local states = describeColumns(stack.engine, watchColumns)
      if states ~= lastStates then
        events[#events + 1] = "frame " .. clock .. ": " .. states
        lastStates = states
      end
    end
    captureFrame(stack, string.format("%s/%05d.png", directory, clock))
    frames = frames + 1
    clientMatch:run()
    if stack.engine.clock == clock then
      break
    end
  end
  captureFrame(stack, string.format("%s/%05d.png", directory, stack.engine.clock))
  return frames + 1
end

-- Finds the default puzzle named <set name>:<index> in the puzzle sets under the root
---@param root PuzzleSet
---@param setName string
---@param index integer
---@return Puzzle?
local function findPuzzle(root, setName, index)
  if root.setName == setName then
    return root.puzzles[index]
  end
  for _, child in ipairs(root.puzzleSets) do
    local puzzle = findPuzzle(child, setName, index)
    if puzzle then
      return puzzle
    end
  end
  return nil
end

-- The puzzle and its inputs: a default puzzle with its recorded solution, or the stack played with the plan
---@param bot ScriptBot
---@return Puzzle puzzle
---@return string inputs
local function preparePuzzleAndInputs(bot)
  local puzzleArg = bot:getArg("puzzle")
  if puzzleArg then
    local setName, index = puzzleArg:match("^(.+):(%d+)$")
    assert(setName, "--puzzle must be <set name>:<index>, not " .. puzzleArg)
    local puzzle = assert(findPuzzle(PuzzleLibrary():puzzleSetFromPath(consts.PUZZLES_LOAD_DIRECTORY), setName,
                                     assert(tonumber(index))), "no default puzzle at " .. puzzleArg)
    local solution = assert(puzzle.solution, "the puzzle at " .. puzzleArg .. " has no solution")
    return puzzle, InputCompression.decompressInputString2(solution)
  end

  local rowText, columnText = (bot:getArg("cursor") or "1,1"):match("(%d+),(%d+)")
  local row = assert(tonumber(rowText), "--cursor must be <row>,<column>")
  local column = assert(tonumber(columnText), "--cursor must be <row>,<column>")
  local inputs, swaps = toInputs(bot:getArg("plan") or "w2 s")
  local puzzle = Puzzle({puzzleType = "moves", moves = math.max(swaps, 1),
                         stack = assert(bot:getArg("stack"), "a board to film needs --stack or --puzzle"),
                         garbagePanelBuffer = bot:getArg("garbageBuffer"),
                         cursorStartLeft = {row = row, column = column}})
  return puzzle, inputs
end

return function(bot)
  local puzzle, inputs = preparePuzzleAndInputs(bot)
  inputs = inputs .. string.rep(KeyDataEncoding.idle, assert(tonumber(bot:getArg("tail", "180"))))
  local name = bot:getArg("name") or "board"
  local directory = "capture/achievements/" .. name
  for _, file in ipairs(love.filesystem.getDirectoryItems(directory)) do
    love.filesystem.remove(directory .. "/" .. file)
  end

  local frames, events
  quietLogging.runQuietly(function()
    local match = startMatch(puzzle, assert(tonumber(bot:getArg("level", "10"))))
    events = watch(matchStacks.getPlayerStack(match).engine)
    local watchColumns = {}
    for column in (bot:getArg("watch") or ""):gmatch("%d+") do
      watchColumns[#watchColumns + 1] = tonumber(column)
    end
    frames = record(match, inputs, directory, watchColumns, events)
  end)

  love.filesystem.write(directory .. "/events.tsv", table.concat(events, "\n") .. "\n")
  bot:log(string.format("%d frames in %s/%s", frames, love.filesystem.getSaveDirectory(), directory))
  bot:log("events: " .. table.concat(events, ", "))
  bot:quit()
end
