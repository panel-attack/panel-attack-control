--- Draw a still of each size of garbage block the guide shows
--- Each block alone on a board, drawn by the game's own renderer in Esme's garbage, cropped to the block's cells and written to
--- images/guide/garbage/<width>x<height>.png in the site.
--- @required site  The website checkout, the folder guide.html is in
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local Puzzle = require("common.engine.Puzzle")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
local demoMatch = require("tools.panelAttackControlRuntime.scripts.glossary.demoMatch")
local filming = require("tools.panelAttackControlRuntime.scripts.lib.filming")
local garbageStill = require("tools.panelAttackControlRuntime.scripts.glossary.garbageStill")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

local DIRECTORY = "capture/garbage"

---@param width integer
---@param height integer
---@return Puzzle
local function createGarbagePuzzle(width, height)
  return Puzzle({
    puzzleType = Puzzle.PUZZLE_TYPES.moves,
    moves = 99,
    stack = garbageStill.buildStackString(width, height),
    startTiming = Puzzle.START_TIMINGS.immediately,
    -- the cursor out of the way, above the thickest block
    cursorStartLeft = {row = 11, column = 1},
  })
end

---@param width integer
---@param height integer
---@return love.ImageData
local function captureStill(width, height)
  local image
  quietLogging.runQuietly(function()
    local match = demoMatch.start(createGarbagePuzzle(width, height), {})
    local stack = matchStacks.getPlayerStack(match)
    stack.engine:receiveConfirmedInput(KeyDataEncoding.idle)
    match:run()
    local frame = DIRECTORY .. "/board.png"
    filming.captureFrame(stack, frame)
    local x, y, w, h = garbageStill.getBlockBox({
      scale = stack.gfxScale,
      panelX = stack.panelOriginXOffset,
      panelY = stack.panelOriginYOffset,
      displacement = stack.engine.displacement,
    }, width, height)
    local board = love.image.newImageData(frame)
    image = love.image.newImageData(w, h)
    image:paste(board, 0, 0, x, y, w, h)
    -- the block's rounded corners show the board's background behind them, which on the guide's
    -- page would be a dark notch at each corner
    image:mapPixel(function(_, _, r, g, b, a)
      local background = filming.BACKGROUND
      if math.abs(r - background[1]) < 0.005 and math.abs(g - background[2]) < 0.005 and math.abs(b - background[3]) < 0.005 then
        return r, g, b, 0
      end
      return r, g, b, a
    end)
  end)
  return image
end

return function(bot)
  local site = bot:getArg("site")
  love.filesystem.createDirectory(DIRECTORY)
  local folder = site .. "/images/guide/garbage"
  diskFiles.makeDirectory(folder)

  for _, size in ipairs(garbageStill.SIZES) do
    local path = folder .. "/" .. garbageStill.getStillName(size[1], size[2]) .. ".png"
    assert(diskFiles.writeFile(path, captureStill(size[1], size[2]):encode("png"):getString()), "cannot write " .. path)
    bot:log(path)
  end
end
