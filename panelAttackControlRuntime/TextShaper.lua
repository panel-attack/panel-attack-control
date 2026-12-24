local class = require("common.lib.class")
local utf8 = require("utf8")
local FontFile = require("tools.panelAttackControlRuntime.FontFile")

-- Measures and wraps text in a font as LÖVE's TextShaper and HarfbuzzShaper do, from love.font, which works without a
-- window. Widths add up glyph advances, leaving out the kerning and ligatures HarfBuzz would apply.
---@class TextShaper
---@field rasterizer love.Rasterizer the font at its size, which its height, ascent and descent come from
---@field face TextShaperFace the font file, which its glyphs come from
---@field size number the size in points
---@field dpiScale number
---@field lineHeight number the factor lines are spaced by
---@field fallbacks TextShaper[] the shapers a glyph the font lacks is taken from, in order
---@field advances table<integer, number> each codepoint's advance in points, as measured so far
local TextShaper = class(function(self, rasterizer, face, size, dpiScale)
  self.rasterizer = rasterizer
  self.face = face
  self.size = size
  self.dpiScale = dpiScale
  self.lineHeight = 1
  self.fallbacks = {}
  self.advances = {}
end)

-- LÖVE's default sizes for a font made without one: from its own default font, or from a file
local DEFAULT_FONT_SIZE, FILE_FONT_SIZE = 13, 12
-- the units per em of LÖVE's default font, Noto Sans, and the pixels per em a file whose tables aren't read is measured at
local DEFAULT_UNITS_PER_EM, UNREAD_FILE_UNITS_PER_EM = 1000, 2048
local SPACES_PER_TAB = 4
local TAB, NEWLINE, CARRIAGE_RETURN, SPACE = 9, 10, 13, 32

---A font file, or LÖVE's default font, whose glyph advances are read in the font's own units, unhinted as HarfBuzz
---measures them: from the file's tables, or else from a rasterizer as many pixels per em as the font has units, whose
---whole pixels of advance are then units. That draws each glyph at a size that takes milliseconds, so it is kept for LÖVE's
---default font, which is no file.
---@class TextShaperFace
---@field rasterizer love.Rasterizer which glyphs the font has come from
---@field file FontFile? the file's tables, nil for LÖVE's default font or a file whose tables aren't read
---@field unitsPerEm integer
---@field unitAdvances table<integer, integer> each codepoint's advance in font units, as measured so far
---@field glyphsHad table<integer, boolean>

-- every face made, by its file, so each glyph of a file is measured once in a run
---@type table<any, TextShaperFace>
local faces = {}

---The face of the font file, or of LÖVE's default font when source is nil
---@param fontApi table love.font
---@param source any a path, a love.File or the file's contents as love.Data
---@return TextShaperFace
local function getFace(fontApi, source)
  local key = source or ""
  if type(source) == "userdata" and source.getFilename then
    key = source:getFilename() .. ":" .. source:getSize()
  end
  local face = faces[key]
  if not face then
    local file, unitsPerEm, rasterizer
    if source then
      local contents
      if type(source) == "string" then
        contents = assert(love.filesystem.read(source))
      else
        contents = source:getString()
      end
      file = FontFile.read(contents)
      unitsPerEm = file and file.unitsPerEm or UNREAD_FILE_UNITS_PER_EM
      rasterizer = fontApi.newRasterizer(source, unitsPerEm, "none", 1)
    else
      unitsPerEm = DEFAULT_UNITS_PER_EM
      rasterizer = fontApi.newRasterizer(unitsPerEm, "none", 1)
    end
    face = {rasterizer = rasterizer, file = file, unitsPerEm = unitsPerEm, unitAdvances = {}, glyphsHad = {}}
    faces[key] = face
  end
  return face
end

---Whether the face has a glyph of its own for the codepoint
---@param face TextShaperFace
---@param codepoint integer
---@return boolean
local function hasGlyph(face, codepoint)
  local had = face.glyphsHad[codepoint]
  if had == nil then
    -- older LÖVE annotations require a second glyph, which Rasterizer:hasGlyphs takes as optional
    ---@diagnostic disable-next-line: missing-parameter
    had = face.rasterizer:hasGlyphs(codepoint)
    face.glyphsHad[codepoint] = had
  end
  return had
end

---The codepoint's advance in the face's units
---@param face TextShaperFace
---@param codepoint integer
---@return integer
local function getUnitAdvance(face, codepoint)
  local advance = face.unitAdvances[codepoint]
  if not advance then
    local file = face.file
    if file then
      advance = file:getUnitAdvance(codepoint)
    else
      local glyph = face.rasterizer:getGlyphData(codepoint)
      advance = glyph:getAdvance()
      glyph:release()
    end
    face.unitAdvances[codepoint] = advance
  end
  return advance
end

---Rounds to the nearest pixel of the font, as LÖVE snaps positions and widths
---@param points number
---@param dpiScale number
---@return number
local function snapToPixel(points, dpiScale)
  return math.floor(points * dpiScale + 0.5) / dpiScale
end

---A shaper for the font love.graphics.newFont would make from the same arguments
---@param fontApi table love.font
---@param defaultDpiScale number the DPI scale of a font made without one
---@param ... any newFont's arguments: (size?, hinting?, dpiscale?) for LÖVE's default font, or (file, size?, hinting?,
---dpiscale?), where hinting and dpiscale can also be one table of settings
---@return TextShaper
function TextShaper.fromNewFontArguments(fontApi, defaultDpiScale, ...)
  local first = ...
  local source, size, settingsIndex
  if first == nil or type(first) == "number" then
    size = first or DEFAULT_FONT_SIZE
    settingsIndex = 2
  elseif type(first) == "userdata" and first.typeOf and first:typeOf("Rasterizer") then
    error("a windowless game makes fonts from a file or LÖVE's default font, not from a Rasterizer")
  else
    source = first
    size = select(2, ...) or FILE_FONT_SIZE
    settingsIndex = 3
  end
  local hinting, dpiScale = select(settingsIndex, ...)
  if type(hinting) == "table" then
    hinting, dpiScale = hinting.hinting, hinting.dpiscale
  end
  hinting = hinting or "normal"
  dpiScale = dpiScale or defaultDpiScale

  local rasterizer
  if source then
    rasterizer = fontApi.newRasterizer(source, size, hinting, dpiScale)
  else
    rasterizer = fontApi.newRasterizer(size, hinting, dpiScale)
  end
  return TextShaper(rasterizer, getFace(fontApi, source), size, dpiScale)
end

---The height of a line in points, as Font:getHeight
---@return number
function TextShaper:getHeight()
  return math.floor(self.rasterizer:getHeight() / self.dpiScale + 0.5)
end

---The distance from one line's top to the next one's, line height included
---@return number
function TextShaper:getCombinedHeight()
  return math.floor(self.rasterizer:getHeight() * self.lineHeight + 0.5) / self.dpiScale
end

---@param lineHeight number
function TextShaper:setLineHeight(lineHeight)
  self.lineHeight = lineHeight
end

---@return number
function TextShaper:getLineHeight()
  return self.lineHeight
end

---The ascent in whole points, as Font:getAscent
---@return integer
function TextShaper:getAscent()
  local ascent = self.rasterizer:getAscent() / self.dpiScale
  return ascent >= 0 and math.floor(ascent) or math.ceil(ascent)
end

---The descent in whole points, negative below the baseline, as Font:getDescent
---@return integer
function TextShaper:getDescent()
  local descent = self.rasterizer:getDescent() / self.dpiScale
  return descent >= 0 and math.floor(descent) or math.ceil(descent)
end

---@return number
function TextShaper:getBaseline()
  local ascent = self.rasterizer:getAscent() / self.dpiScale
  if ascent ~= 0 then
    return ascent
  end
  -- 1.25 is LÖVE's line height of TrueType fonts
  return math.floor(self.rasterizer:getHeight() / 1.25 + 0.5) / self.dpiScale
end

---@return number
function TextShaper:getDPIScale()
  return self.dpiScale
end

---@param fallbacks TextShaper[]
function TextShaper:setFallbacks(fallbacks)
  for _, fallback in ipairs(fallbacks) do
    if fallback.dpiScale ~= self.dpiScale then
      error("Font fallbacks must have the same DPI scales as the primary Font.")
    end
  end
  self.fallbacks = fallbacks
  self.advances = {}
end

---Whether this font or one of its fallbacks has a glyph for the codepoint
---@param codepoint integer
---@return boolean
function TextShaper:hasGlyph(codepoint)
  if hasGlyph(self.face, codepoint) then
    return true
  end
  for _, fallback in ipairs(self.fallbacks) do
    if hasGlyph(fallback.face, codepoint) then
      return true
    end
  end
  return false
end

---Whether every character of the text has a glyph, false for no text, as Font:hasGlyphs
---@param text string
---@return boolean
function TextShaper:hasGlyphs(text)
  if text == "" then
    return false
  end
  for _, codepoint in utf8.codes(text) do
    if not self:hasGlyph(codepoint) then
      return false
    end
  end
  return true
end

---The codepoint's advance in this font's own glyphs, rounded to the 64ths of a pixel HarfBuzz positions in
---@param codepoint integer
---@return number
function TextShaper:getOwnAdvance(codepoint)
  local pixelSize = self.size * self.dpiScale
  local pixels = getUnitAdvance(self.face, codepoint) * pixelSize / self.face.unitsPerEm
  return math.floor(pixels * 64 + 0.5) / 64 / self.dpiScale
end

---The advance of the codepoint in points, from the first of this font and its fallbacks that has its glyph, else this
---font's missing glyph. A tab is as wide as four spaces when the font has no tab glyph, and a carriage return takes no room.
---@param codepoint integer
---@return number
function TextShaper:getGlyphAdvance(codepoint)
  local advance = self.advances[codepoint]
  if advance then
    return advance
  end
  if codepoint == CARRIAGE_RETURN or codepoint == NEWLINE then
    advance = 0
  elseif codepoint == TAB and not hasGlyph(self.face, TAB) then
    advance = self:getGlyphAdvance(SPACE) * SPACES_PER_TAB
  else
    advance = self:getOwnAdvance(codepoint)
    if not hasGlyph(self.face, codepoint) then
      for _, fallback in ipairs(self.fallbacks) do
        if hasGlyph(fallback.face, codepoint) then
          advance = fallback:getOwnAdvance(codepoint)
          break
        end
      end
    end
  end
  self.advances[codepoint] = advance
  return advance
end

---The text's codepoints, and the byte each starts at with one more for the end
---@param text string
---@return integer[] codepoints
---@return integer[] starts
local function decode(text)
  local codepoints, starts = {}, {}
  for start, codepoint in utf8.codes(text) do
    codepoints[#codepoints + 1] = codepoint
    starts[#starts + 1] = start
  end
  starts[#starts + 1] = #text + 1
  return codepoints, starts
end

---The width and height text written unwrapped takes, as LÖVE measures a Text set without a limit
---@param text string
---@return number width the widest line's
---@return number height every line's, the last one only when it has something in it
function TextShaper:measure(text)
  local widest, x, newlines = 0, 0, 0
  for _, codepoint in utf8.codes(text) do
    if codepoint == NEWLINE then
      widest = math.max(widest, x)
      x = 0
      newlines = newlines + 1
    else
      x = x + self:getGlyphAdvance(codepoint)
    end
  end
  widest = math.max(widest, x)
  local height = snapToPixel(newlines * self:getCombinedHeight(), self.dpiScale)
  if x > 0 then
    height = height + self:getCombinedHeight()
  end
  return snapToPixel(widest, self.dpiScale), height
end

---The text's width, as Font:getWidth
---@param text string
---@return number
function TextShaper:getWidth(text)
  return (self:measure(text))
end

local function isWhitespace(codepoint)
  return codepoint == SPACE or codepoint == TAB
end

---Where the line starting at first and ending before last wraps at the limit, as HarfbuzzShaper::computeWordWrapIndex:
---after the last space before the first character past the limit, or after that character's predecessor when there is
---no space, or after the first character when it alone is past the limit
---@param codepoints integer[]
---@param first integer
---@param last integer the index of the line's last codepoint
---@param limit number
---@return integer wrapIndex the index the next line starts at
---@return number width the width of the line up to there, trailing spaces left out
function TextShaper:findWrap(codepoints, first, last, limit)
  local x, width, widthBeforeLastSpace, firstIndexAfterSpace = 0, 0, 0, nil
  local previous = 0
  for i = first, last do
    local codepoint = codepoints[i]
    if codepoint == CARRIAGE_RETURN then
      previous = codepoint
    else
      local newX = x + self:getGlyphAdvance(codepoint)
      if isWhitespace(codepoint) then
        if not isWhitespace(previous) then
          widthBeforeLastSpace = x
        end
      else
        if isWhitespace(previous) then
          firstIndexAfterSpace = i
        end
        if snapToPixel(newX, self.dpiScale) > limit then
          local wrapIndex = i > first and i or first + 1
          if firstIndexAfterSpace then
            wrapIndex = firstIndexAfterSpace
            width = widthBeforeLastSpace
          end
          return wrapIndex, snapToPixel(width, self.dpiScale)
        end
        width = newX
      end
      x = newX
      previous = codepoint
    end
  end
  return last + 1, snapToPixel(width, self.dpiScale)
end

---The text broken into lines no wider than the limit, as TextShaper::getWrap. A line keeps the spaces it wrapped
---after, and an empty line is nil.
---@param text string
---@param limit number
---@return {first: integer, last: integer, width: number}[] lines the codepoints of each line and its width
---@return integer[] codepoints
---@return integer[] starts
function TextShaper:wrap(text, limit)
  local codepoints, starts = decode(text)
  local lines = {}
  local count = #codepoints
  local i = 1
  local nextNewline = 0
  while i <= count do
    if nextNewline < i then
      nextNewline = i
      while nextNewline <= count and codepoints[nextNewline] ~= NEWLINE do
        nextNewline = nextNewline + 1
      end
    end
    if nextNewline == i then
      lines[#lines + 1] = {width = 0}
      i = i + 1
    else
      local wrapIndex, width = self:findWrap(codepoints, i, nextNewline - 1, limit)
      local line = {width = width}
      if wrapIndex > i then
        line.first, line.last = i, wrapIndex - 1
        i = wrapIndex
      else
        i = i + 1
      end
      if nextNewline == i then
        i = i + 1
      end
      lines[#lines + 1] = line
    end
  end
  return lines, codepoints, starts
end

---The text wrapped at the limit, as Font:getWrap
---@param text string
---@param limit number
---@return number widest the widest line's width
---@return string[] lines
function TextShaper:getWrap(text, limit)
  local lines, _, starts = self:wrap(text, limit)
  local widest, strings = 0, {}
  for index, line in ipairs(lines) do
    widest = math.max(widest, line.width)
    strings[index] = line.first and text:sub(starts[line.first], starts[line.last + 1] - 1) or ""
  end
  return widest, strings
end

---The width and height text wrapped at the limit takes, as LÖVE measures a Text set with a limit
---@param text string
---@param limit number
---@return integer width
---@return integer height
function TextShaper:measureWrapped(text, limit)
  local lines = self:wrap(text, math.max(limit, 0))
  local widest = 0
  for _, line in ipairs(lines) do
    if line.first then
      widest = math.max(widest, line.width)
    end
  end
  local height = #lines * self:getCombinedHeight()
  return math.floor(widest), math.floor(height)
end

return TextShaper
