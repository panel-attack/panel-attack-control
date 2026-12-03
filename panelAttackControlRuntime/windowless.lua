-- Stands in for love.graphics and love.window in a game opened with --window=none.
-- LÖVE starts with no window and refuses to make images, canvases or fonts without one, while the
-- game's frame loop already skips drawing whenever love.graphics is not active. So everything the
-- game makes is a stand-in that only knows its size, and every drawing call does nothing. Images
-- keep their real size and scale, which the game checks as it loads them.
local windowless = {}

-- the game's 1x canvas, common/engine/consts.lua
local WIDTH, HEIGHT = 1280, 720
-- a fixed width per character is enough for laying text out that nobody sees
local CHARACTER_WIDTH, LINE_HEIGHT = 8, 16

local function doNothing()
end

---An object that answers what it is asked about its size and does nothing for anything else
---@param kind string the LÖVE type it stands in for
---@param width number
---@param height number
---@param scale number? the DPI scale, 1 unless given
---@return table
local function standIn(kind, width, height, scale)
  scale = scale or 1
  local object = {}
  -- LÖVE's default filter, until the game sets another
  local filter = {"linear", "linear", 1}
  local answers = {
    type = function() return kind end,
    typeOf = function(_, name) return name == kind or name == "Object" or name == "Drawable" or name == "Texture" end,
    getDimensions = function() return width, height end,
    getWidth = function() return width end,
    getHeight = function() return height end,
    getPixelDimensions = function() return width * scale, height * scale end,
    getPixelWidth = function() return width * scale end,
    getPixelHeight = function() return height * scale end,
    getDPIScale = function() return scale end,
    getViewport = function() return 0, 0, width, height end,
    getFilter = function() return filter[1], filter[2], filter[3] end,
    setFilter = function(_, min, mag, anisotropy)
      filter = {min, mag or min, anisotropy or 1}
    end,
    renderTo = function(_, draw, ...)
      draw(...)
    end,
    getWrap = function() return "clamp", "clamp" end,
    release = function() return true end,
  }
  local function returnSelf()
    return object
  end

  return setmetatable(object, {__index = function(_, name)
    return answers[name] or returnSelf
  end})
end

---Breaks text into lines no wider than the limit at its spaces and newlines, as LÖVE wraps text; a word wider than
---the limit keeps a line of its own
---@param textFont table
---@param text string
---@param limit number
---@return string[]
local function wrapLines(textFont, text, limit)
  local lines = {}
  for paragraph in (text .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in paragraph:gmatch("%S+") do
      local joined = line == "" and word or line .. " " .. word
      if line ~= "" and textFont:getWidth(joined) > limit then
        lines[#lines + 1] = line
        line = word
      else
        line = joined
      end
    end
    lines[#lines + 1] = line
  end
  return lines
end

---A font whose text is CHARACTER_WIDTH a character on LINE_HEIGHT lines
---@return table
local function font()
  local object = standIn("Font", 0, LINE_HEIGHT)
  local index = getmetatable(object).__index
  local answers = {
    getWidth = function(_, text) return CHARACTER_WIDTH * #tostring(text or "") end,
    getHeight = function() return LINE_HEIGHT end,
    getLineHeight = function() return 1 end,
    getBaseline = function() return LINE_HEIGHT * 3 / 4 end,
    getAscent = function() return LINE_HEIGHT * 3 / 4 end,
    getDescent = function() return -LINE_HEIGHT / 4 end,
    getWrap = function(self, text, limit)
      local lines = wrapLines(self, tostring(text or ""), limit)
      local width = 0
      for _, line in ipairs(lines) do
        width = math.max(width, self:getWidth(line))
      end
      return width, lines
    end,
  }
  getmetatable(object).__index = function(self, name)
    return answers[name] or index(self, name)
  end

  return object
end

---A Text or TextBatch that knows the font it was made with, which the game measures wrapped text in
---@param kind "Text"|"TextBatch"
---@param textFont table
---@return table
local function text(kind, textFont, contents)
  local object = standIn(kind, 0, LINE_HEIGHT)
  local index = getmetatable(object).__index
  local width, lineCount = 0, 0

  -- Measures the string, or the strings of coloured text, wrapped at the limit when there is one
  local function hold(held, limit)
    if type(held) == "table" then
      local strings = {}
      for _, part in ipairs(held) do
        if type(part) == "string" then
          strings[#strings + 1] = part
        end
      end
      held = table.concat(strings)
    end
    held = tostring(held or "")
    if held == "" then
      width, lineCount = 0, 0
    elseif limit then
      local lines
      width, lines = textFont:getWrap(held, limit)
      lineCount = #lines
    else
      width, lineCount = textFont:getWidth(held), 1
    end
  end
  hold(contents)

  local answers = {
    getFont = function() return textFont end,
    setFont = function(_, newFont) textFont = newFont end,
    getWidth = function() return width end,
    getHeight = function() return lineCount * textFont:getHeight() end,
    getDimensions = function() return width, lineCount * textFont:getHeight() end,
    set = function(_, held) hold(held) end,
    setf = function(_, held, limit) hold(held, limit) end,
  }
  getmetatable(object).__index = function(self, name)
    return answers[name] or index(self, name)
  end

  return object
end

---An image the size of the file or pixels it is made from. A file is decoded only to be measured.
---@param images table love.image or a stand in
---@param source string|table a path, or decoded pixels
---@param settings table?
---@return table
local function image(images, source, settings)
  local data = type(source) == "string" and images.newImageData(source) or source
  local pixelWidth, pixelHeight = data:getDimensions()
  if type(source) == "string" then
    data:release()
  end
  local scale = settings and settings.dpiscale
    or tonumber(type(source) == "string" and string.match(source, "@(%d+)x%.[^/]*$")) or 1

  return standIn("Image", pixelWidth / scale, pixelHeight / scale, scale)
end

---love.graphics for a game with no window
---@param images table love.image or a stand in
---@return table
function windowless.graphics(images)
  local defaultFont = font()
  local graphics = {
    isActive = function() return false end,
    isCreated = function() return false end,
    getDimensions = function() return WIDTH, HEIGHT end,
    getWidth = function() return WIDTH end,
    getHeight = function() return HEIGHT end,
    getPixelDimensions = function() return WIDTH, HEIGHT end,
    getDPIScale = function() return 1 end,
    getFont = function() return defaultFont end,
    setNewFont = function() return defaultFont end,
    getBackgroundColor = function() return 0, 0, 0, 1 end,
    getColor = function() return 1, 1, 1, 1 end,
    getBlendMode = function() return "alpha", "alphamultiply" end,
    getStats = function() return {drawcalls = 0, texturememory = 0, images = 0, canvases = 0, fonts = 0} end,
    getRendererInfo = function() return "none", "0", "none", "none" end,
    newImage = function(source, settings) return image(images, source, settings) end,
    newCanvas = function(width, height) return standIn("Canvas", width or WIDTH, height or HEIGHT) end,
    newFont = function() return font() end,
    newQuad = function(_, _, width, height) return standIn("Quad", width or 0, height or 0) end,
    newText = function(textFont, contents) return text("Text", textFont or defaultFont, contents) end,
    newTextBatch = function(textFont, contents) return text("TextBatch", textFont or defaultFont, contents) end,
    newSpriteBatch = function() return standIn("SpriteBatch", 0, 0) end,
    newShader = function() return standIn("Shader", 0, 0) end,
    newMesh = function() return standIn("Mesh", 0, 0) end,
  }

  return setmetatable(graphics, {__index = function()
    return doNothing
  end})
end

---love.window for a game with no window
---@return table
function windowless.window()
  -- the mode the game last asked for, which its fullscreen toggle reads back to flip
  local fullscreen = false
  local function takeMode(_, _, flags)
    if flags and flags.fullscreen ~= nil then
      fullscreen = flags.fullscreen
    end
    return false
  end
  local window = {
    isOpen = function() return false end,
    getMode = function() return WIDTH, HEIGHT, {fullscreen = fullscreen, x = 0, y = 0, display = 1} end,
    getPosition = function() return 0, 0, 1 end,
    getDesktopDimensions = function() return WIDTH, HEIGHT end,
    getFullscreen = function() return fullscreen end,
    setFullscreen = function(wanted)
      fullscreen = wanted
      return true
    end,
    isMaximized = function() return false end,
    isMinimized = function() return false end,
    hasFocus = function() return false end,
    getDPIScale = function() return 1 end,
    getTitle = function() return "" end,
    setMode = takeMode,
    updateMode = takeMode,
  }

  return setmetatable(window, {__index = function()
    return doNothing
  end})
end

---Puts the stand-ins in place of LÖVE's own, before the game loads
---@param love table
function windowless.install(love)
  love.graphics = windowless.graphics(love.image)
  love.window = windowless.window()
end

return windowless
