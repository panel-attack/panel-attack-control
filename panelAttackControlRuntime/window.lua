-- Applies the requested window size, position, and title, using defaults when needed.
-- Keeps the window visible for manual inspection during scripted runs.
local window = {}

-- the game's 1x canvas (1280x720, common/engine/consts.lua) at 0.8, which is the left half of a
-- 2048x1152 desktop, at the top left of the screen
window.DEFAULT = "1024x576@0,0"

-- a run that opens no window: the game runs without drawing, see windowless.lua
window.NONE = "none"

-- the biggest window the screen holds: it opens at the default size and is then maximized
window.FIT = "fit"

---@param spec string?
---@return boolean
function window.isNone(spec)
  return spec == window.NONE
end

---Reads a window description, WxH or WxH@X,Y
---@param spec string?
---@return integer? width
---@return integer? height
---@return integer? x
---@return integer? y
function window.read(spec)
  if type(spec) ~= "string" then
    return nil
  end
  local width, height, x, y = string.match(spec, "^(%d+)x(%d+)@(%d+),(%d+)$")
  if not width then
    width, height = string.match(spec, "^(%d+)x(%d+)$")
  end
  if not width then
    return nil
  end

  return tonumber(width), tonumber(height), tonumber(x), tonumber(y)
end

---The window a run gets: the one asked for, or the default, at the top left unless a position was given
---@param spec string?
---@return integer width
---@return integer height
---@return integer x
---@return integer y
function window.resolve(spec)
  local width, height, x, y = window.read(spec)
  if not width then
    width, height, x, y = window.read(window.DEFAULT)
  end

  return width --[[@as integer]], height --[[@as integer]], x or 0, y or 0
end

---Sets the window size, position, and title. Passes the position with a resize to avoid
---briefly centering the window before moving it.
---@param spec string?
---@param title string
---@param api table? love.window or a stand in
function window.park(spec, title, api)
  api = api or love.window
  if not api or not api.isOpen() then
    return
  end
  api.setTitle(title)
  if spec == window.FIT then
    local currentWidth, currentHeight, flags = api.getMode()
    if flags.fullscreen then
      api.updateMode(currentWidth, currentHeight, {fullscreen = false})
    end
    api.maximize()
    return
  end
  local width, height, x, y = window.resolve(spec)
  local currentWidth, currentHeight, flags = api.getMode()
  if currentWidth ~= width or currentHeight ~= height or flags.fullscreen then
    api.updateMode(width, height, {fullscreen = false, x = x, y = y})
  else
    api.setPosition(x, y)
  end
end

return window
