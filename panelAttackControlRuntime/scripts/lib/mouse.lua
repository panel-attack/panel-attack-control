-- Clicks, drags and touches at points of the game's canvas, for the scripts that check what the mouse and a finger do.
--
-- The game reads a press and a release from love's events, but a held button and a finger's position from
-- love.mouse.isDown and love.mouse.getPosition, which answer for the real mouse; the scripts make those answer for the
-- button and finger they drive instead, and put them back when they are done.
local mouse = {}

local originalIsDown, originalGetPosition = love.mouse.isDown, love.mouse.getPosition
local isMouseDown = false
---@type {down: boolean, x: number, y: number}
local finger = {down = false, x = 0, y = 0}

-- The window position Game:transform_coordinates turns into this canvas position
---@param x number canvas x
---@param y number canvas y
---@return number windowX
---@return number windowY
function mouse.toWindow(x, y)
  local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
  return (x - canvasWidth / 2) * GAME.canvasXScale + GAME.canvasX, (y - canvasHeight / 2) * GAME.canvasYScale + GAME.canvasY
end

-- The canvas position of the middle of a UI element
---@param element table
---@return number x
---@return number y
function mouse.getCenter(element)
  local x, y = element:getScreenPos()
  -- on a checkout from before the layout an element holds its size itself
  local size = element.layoutRect or element
  return x + size.width / 2, y + size.height / 2
end

-- Makes love.mouse.isDown answer for the left button sendMouseDown and sendMouseUp drive, until restoreMouse
function mouse.useDrivenButton()
  love.mouse.isDown = function(button, ...)
    if button == 1 then
      return isMouseDown
    end
    return originalIsDown(button, ...)
  end
end

-- Makes love.mouse.isDown and love.mouse.getPosition answer for the finger, so the real mouse cannot interfere with the
-- touch detector that polls them, until restoreMouse
function mouse.useFinger()
  love.mouse.isDown = function(button)
    return button == 1 and finger.down
  end
  love.mouse.getPosition = function()
    return mouse.toWindow(finger.x, finger.y)
  end
end

-- Lets love.mouse answer for the real mouse again
function mouse.restoreMouse()
  love.mouse.isDown, love.mouse.getPosition = originalIsDown, originalGetPosition
end

-- Presses the left button at the canvas point
---@param bot ScriptBot
---@param x number canvas x
---@param y number canvas y
function mouse.sendMouseDown(bot, x, y)
  local windowX, windowY = mouse.toWindow(x, y)
  isMouseDown = true
  love.event.push("mousepressed", windowX, windowY, 1, false, 1)
  bot:wait(3)
end

-- Moves the mouse from one canvas point to another in steps two frames apart, as a hand does
---@param bot ScriptBot
---@param fromX number
---@param fromY number
---@param toX number
---@param toY number
---@param steps integer
function mouse.moveMouse(bot, fromX, fromY, toX, toY, steps)
  for step = 1, steps do
    local windowX, windowY = mouse.toWindow(fromX + (toX - fromX) * step / steps, fromY + (toY - fromY) * step / steps)
    love.event.push("mousemoved", windowX, windowY, 0, 0, false)
    bot:wait(2)
  end
end

-- Releases the left button at the canvas point
---@param bot ScriptBot
---@param x number canvas x
---@param y number canvas y
function mouse.sendMouseUp(bot, x, y)
  local windowX, windowY = mouse.toWindow(x, y)
  isMouseDown = false
  love.event.push("mousereleased", windowX, windowY, 1, false, 1)
  bot:wait(3)
end

-- Moves the finger to the canvas point, touching the screen or not as it was
---@param bot ScriptBot
---@param x number canvas x
---@param y number canvas y
function mouse.moveFingerTo(bot, x, y)
  finger.x, finger.y = x, y
  local windowX, windowY = mouse.toWindow(x, y)
  love.event.push("mousemoved", windowX, windowY, 0, 0, true)
  bot:wait(1)
end

-- Puts the finger down where it is
---@param bot ScriptBot
function mouse.sendFingerDown(bot)
  finger.down = true
  local windowX, windowY = mouse.toWindow(finger.x, finger.y)
  love.event.push("mousepressed", windowX, windowY, 1, true, 1)
  bot:wait(1)
end

-- Lifts the finger where it is
---@param bot ScriptBot
function mouse.sendFingerUp(bot)
  finger.down = false
  local windowX, windowY = mouse.toWindow(finger.x, finger.y)
  love.event.push("mousereleased", windowX, windowY, 1, true, 1)
  bot:wait(1)
end

return mouse
