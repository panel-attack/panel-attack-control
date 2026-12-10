-- Stands in for love.graphics and love.window in a game opened with --window=none.
-- LÖVE starts with no window and refuses to make images, canvases or fonts without one, while the
-- game's frame loop already skips drawing whenever love.graphics is not active. So everything the
-- game makes is a stand-in that only knows its size, and every drawing call does nothing. Images
-- keep their real size and scale, which the game checks as it loads them, and fonts measure text as
-- the real fonts do, through love.font, which works without a window.
local TextShaper = require("tools.panelAttackControlRuntime.TextShaper")

local windowless = {}

-- the game's 1x canvas, common/engine/consts.lua
local WIDTH, HEIGHT = 1280, 720
-- the screen's, and so the DPI scale of a font made without one
local DPI_SCALE = 1

local function doNothing()
end

---An object that answers what it is asked about its size and does nothing for anything else
---@param kind string the LÖVE type it stands in for
---@param width number
---@param height number
---@param scale number? the DPI scale, 1 unless given
---@return table
local function newStandIn(kind, width, height, scale)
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

---The strings of text LÖVE takes as a string, a number, or colored text: a table of colors each followed by a string
---@param held string|number|table|nil
---@return string
function windowless.toPlainText(held)
  if type(held) ~= "table" then
    return tostring(held or "")
  end
  local strings = {}
  for _, part in ipairs(held) do
    if type(part) ~= "table" then
      strings[#strings + 1] = tostring(part)
    end
  end
  return table.concat(strings)
end

---A font that measures text as the real font would, see TextShaper
---@param shaper TextShaper
---@return table
local function newStandInFont(shaper)
  local object = newStandIn("Font", 0, shaper:getHeight(), shaper:getDPIScale())
  local index = getmetatable(object).__index
  local answers = {
    getWidth = function(_, text) return shaper:getWidth(windowless.toPlainText(text)) end,
    getHeight = function() return shaper:getHeight() end,
    getLineHeight = function() return shaper:getLineHeight() end,
    setLineHeight = function(_, lineHeight) shaper:setLineHeight(lineHeight) end,
    getBaseline = function() return shaper:getBaseline() end,
    getAscent = function() return shaper:getAscent() end,
    getDescent = function() return shaper:getDescent() end,
    getKerning = function() return 0 end,
    hasGlyphs = function(_, ...)
      for i = 1, select("#", ...) do
        local glyphs = select(i, ...)
        local has
        if type(glyphs) == "number" then
          has = shaper:hasGlyph(glyphs)
        else
          has = shaper:hasGlyphs(glyphs)
        end
        if not has then
          return false
        end
      end
      return true
    end,
    getWrap = function(_, text, limit) return shaper:getWrap(windowless.toPlainText(text), limit) end,
    setFallbacks = function(_, ...)
      local fallbacks = {}
      for i, fallback in ipairs({...}) do
        fallbacks[i] = fallback.shaper
      end
      shaper:setFallbacks(fallbacks)
    end,
  }
  object.shaper = shaper
  getmetatable(object).__index = function(self, name)
    return answers[name] or index(self, name)
  end

  return object
end

---A Text or TextBatch that knows the font it was made with and measures what it holds in it, as LÖVE does
---@param kind "Text"|"TextBatch"
---@param textFont table
---@param contents string|table|nil
---@return table
local function newStandInText(kind, textFont, contents)
  local object = newStandIn(kind, 0, 0)
  local index = getmetatable(object).__index
  -- each string held, with its wrap limit if it was given one, and its width and height
  local held = {}

  local function measure(entry)
    if entry.limit then
      entry.width, entry.height = textFont.shaper:measureWrapped(entry.text, entry.limit)
    else
      entry.width, entry.height = textFont.shaper:measure(entry.text)
    end
  end
  local function add(contents, limit)
    local entry = {text = windowless.toPlainText(contents), limit = limit}
    measure(entry)
    held[#held + 1] = entry
    return #held
  end
  local function set(contents, limit)
    held = {}
    if windowless.toPlainText(contents) ~= "" then
      add(contents, limit)
    end
  end
  -- the entry numbered, the last one if not given
  local function getHeldEntry(number)
    return held[number or #held]
  end
  set(contents)

  local answers = {
    getFont = function() return textFont end,
    setFont = function(_, newFont)
      textFont = newFont
      for _, entry in ipairs(held) do
        measure(entry)
      end
    end,
    getWidth = function(_, number)
      local entry = getHeldEntry(number)
      return entry and entry.width or 0
    end,
    getHeight = function(_, number)
      local entry = getHeldEntry(number)
      return entry and entry.height or 0
    end,
    getDimensions = function(_, number)
      local entry = getHeldEntry(number)
      return entry and entry.width or 0, entry and entry.height or 0
    end,
    set = function(_, contents) set(contents) end,
    setf = function(_, contents, limit) set(contents, limit) end,
    add = function(_, contents) return add(contents) end,
    addf = function(_, contents, limit) return add(contents, limit) end,
    clear = function() held = {} end,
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
local function newStandInImage(images, source, settings)
  local data = type(source) == "string" and images.newImageData(source) or source
  local pixelWidth, pixelHeight = data:getDimensions()
  if type(source) == "string" then
    data:release()
  end
  local scale = settings and settings.dpiscale
    or tonumber(type(source) == "string" and string.match(source, "@(%d+)x%.[^/]*$")) or 1

  return newStandIn("Image", pixelWidth / scale, pixelHeight / scale, scale)
end

---love.graphics for a game with no window
---@param images table love.image or a stand in
---@param fonts table love.font, which works without a window
---@return table
function windowless.newGraphics(images, fonts)
  local function newFont(...)
    return newStandInFont(TextShaper.fromNewFontArguments(fonts, DPI_SCALE, ...))
  end
  -- LÖVE's default font, made the first time it is in use
  local defaultFont = nil
  -- the font set, nil for the default font
  local currentFont = nil
  -- what each push saved: the font, for a push of everything
  local pushed = {}
  local function getFont()
    if currentFont then
      return currentFont
    end
    defaultFont = defaultFont or newFont()
    return defaultFont
  end
  local function setFont(newCurrentFont)
    currentFont = newCurrentFont
  end
  local graphics = {
    isActive = function() return false end,
    isCreated = function() return false end,
    getDimensions = function() return WIDTH, HEIGHT end,
    getWidth = function() return WIDTH end,
    getHeight = function() return HEIGHT end,
    getPixelDimensions = function() return WIDTH, HEIGHT end,
    getDPIScale = function() return DPI_SCALE end,
    getFont = getFont,
    setFont = setFont,
    setNewFont = function(...)
      local newCurrentFont = newFont(...)
      setFont(newCurrentFont)
      return newCurrentFont
    end,
    push = function(stack)
      pushed[#pushed + 1] = {all = stack == "all", font = currentFont}
    end,
    pop = function()
      local saved = table.remove(pushed)
      if saved and saved.all then
        currentFont = saved.font
      end
    end,
    reset = function()
      currentFont = nil
    end,
    getBackgroundColor = function() return 0, 0, 0, 1 end,
    getColor = function() return 1, 1, 1, 1 end,
    getBlendMode = function() return "alpha", "alphamultiply" end,
    getStats = function() return {drawcalls = 0, texturememory = 0, images = 0, canvases = 0, fonts = 0} end,
    getRendererInfo = function() return "none", "0", "none", "none" end,
    newImage = function(source, settings) return newStandInImage(images, source, settings) end,
    newCanvas = function(width, height) return newStandIn("Canvas", width or WIDTH, height or HEIGHT) end,
    newFont = newFont,
    newQuad = function(_, _, width, height) return newStandIn("Quad", width or 0, height or 0) end,
    newText = function(textFont, contents) return newStandInText("Text", textFont or getFont(), contents) end,
    newTextBatch = function(textFont, contents) return newStandInText("TextBatch", textFont or getFont(), contents) end,
    newSpriteBatch = function() return newStandIn("SpriteBatch", 0, 0) end,
    newShader = function() return newStandIn("Shader", 0, 0) end,
    newMesh = function() return newStandIn("Mesh", 0, 0) end,
  }

  return setmetatable(graphics, {__index = function()
    return doNothing
  end})
end

---love.window for a game with no window
---@return table
function windowless.newWindow()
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
    getDPIScale = function() return DPI_SCALE end,
    getTitle = function() return "" end,
    setMode = takeMode,
    updateMode = takeMode,
  }

  return setmetatable(window, {__index = function()
    return doNothing
  end})
end

local CONTROLLER_EVENTS = {"joystickadded", "joystickremoved", "joystickpressed", "joystickreleased", "joystickaxis", "joystickhat",
  "joysticksensorupdated", "gamepadpressed", "gamepadreleased", "gamepadaxis", "gamepadsensorupdated"}

---Hides the controllers plugged into the computer from the game, so a player's presses never land in a run nobody watches
---@param joystick table love.joystick or a stand in
---@param handlers table love.handlers or a stand in
function windowless.ignoreControllers(joystick, handlers)
  joystick.getJoysticks = function()
    return {}
  end
  joystick.getJoystickCount = function()
    return 0
  end
  for _, name in ipairs(CONTROLLER_EVENTS) do
    -- rawget, as love.handlers raises an error for an event this LÖVE version doesn't have
    if rawget(handlers, name) then
      handlers[name] = doNothing
    end
  end
end

---Puts the stand-ins in place of LÖVE's own, before the game loads
---@param love table
function windowless.install(love)
  love.graphics = windowless.newGraphics(love.image, love.font)
  love.window = windowless.newWindow()
  windowless.ignoreControllers(love.joystick, love.handlers)
end

return windowless
