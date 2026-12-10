local logger = require("common.lib.logger")

-- Saves the game canvas as a PNG for inspection outside the game.
-- Reads the canvas directly so scripts can capture it without waiting for the frame to finish.
-- Uses io.open because the tool stores screenshots outside LÖVE's save directory.
---@class DebugShot
---@field shotsDirectory string the running job's evidence folder, set by the control runtime before its script starts
local DebugShot = {}

local taken = 0

---@param name string?
---@return string
local function makeShotPath(name)
  if name and name:sub(1, 1) == "/" then
    return (name:match("%.png$") and name) or (name .. ".png")
  end

  taken = taken + 1
  local file = name or string.format("shot-%03d", taken)
  if not file:match("%.png$") then
    file = file .. ".png"
  end

  return DebugShot.shotsDirectory .. "/" .. file
end

---@param path string
---@param contents string
---@return boolean written
local function write(path, contents)
  local file = io.open(path, "wb")
  if not file then
    -- Direct callers may not have created the screenshot folder.
    local dir = path:match("^(.*)/[^/]*$") or "."
    os.execute("mkdir -p '" .. dir:gsub("'", "'\\''") .. "'")
    file = io.open(path, "wb")
  end
  if not file then
    return false
  end
  -- Closing can fail while flushing buffered data, even if the write succeeded.
  local written = file:write(contents)
  local closed = file:close()

  return written ~= nil and closed ~= nil
end

---Avoids redrawing inside another draw operation, which could disturb its render target.
---@return boolean
local function canRedraw()
  return love.graphics ~= nil and love.graphics.isActive() and love.graphics.getCanvas() == nil
      and love.draw ~= nil
end

---Draws the game as it stands
local function redraw()
  local ok, failure = pcall(function()
    love.graphics.origin()
    love.graphics.clear(love.graphics.getBackgroundColor())
    love.draw()
  end)

  if not ok then
    logger.warn("DebugShot could not redraw: " .. tostring(failure))
  end
end

---Returns the canvas as the window shows it: drawn over the window's background the way the game draws it there, so what the
---game leaves uncovered, such as around a message between scenes, is the background rather than see-through
---@param canvas love.Canvas
---@return love.Canvas
local function flattenOntoBackground(canvas)
  local width, height = canvas:getDimensions()
  local flattened = love.graphics.newCanvas(width, height, {dpiscale = canvas:getDPIScale()})
  love.graphics.push("all")
  love.graphics.setCanvas(flattened)
  love.graphics.origin()
  love.graphics.clear(love.graphics.getBackgroundColor())
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(canvas)
  love.graphics.pop()
  return flattened
end

---Saves the game canvas, drawing the game as it stands first when that is safe.
---@param name string? file name, or an absolute path; numbered automatically when left out
---@return string? path nil if no game canvas is available or the file cannot be written
function DebugShot.capture(name)
  if not (GAME and GAME.globalCanvas) then
    logger.warn("DebugShot has no canvas to read: the game has not finished loading")

    return nil
  end

  local canDraw = canRedraw()
  if canDraw then
    redraw()
  end

  -- Drawing can replace the canvas, for example after a resize or a change to portrait mode.
  local canvas = GAME.globalCanvas
  if canDraw then
    canvas = flattenOntoBackground(canvas)
  end
  -- a game opened with --window=none draws nothing, so its stand-in canvas has no pixels to read
  local pixels = love.graphics.readbackTexture(canvas)
  if not pixels then
    logger.warn("DebugShot has no pixels to read: the game has no window")

    return nil
  end

  local path = makeShotPath(name)
  if not write(path, pixels:encode("png"):getString()) then
    logger.warn("DebugShot could not write " .. path)

    return nil
  end

  return path
end

return DebugShot
