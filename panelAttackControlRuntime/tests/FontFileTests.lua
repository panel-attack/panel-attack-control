local FontFile = require("tools.panelAttackControlRuntime.FontFile")
local utf8 = require("utf8")

-- a TrueType file with Japanese glyphs and an OpenType one with Thai glyphs, from the game
local FONT_PATHS = {"client/assets/fonts/jp.ttf", "client/assets/fonts/th.otf"}
local CHARACTERS = "AWgj09 \tあ漢กข"

-- A glyph's advance in the font's units is its advance in whole pixels drawn without hinting at as many pixels per em as
-- the font has units, which is how LÖVE would measure it
local function testAGlyphsAdvanceIsTheOneLoveMeasures()
  for _, path in ipairs(FONT_PATHS) do
    local file = assert(FontFile.read(love.filesystem.read(path)), path .. " should be read")
    local rasterizer = love.font.newRasterizer(path, file.unitsPerEm, "none", 1)
    for _, codepoint in utf8.codes(CHARACTERS) do
      local expected = rasterizer:getGlyphData(codepoint):getAdvance()
      local advance = file:getUnitAdvance(codepoint)
      assert(advance == expected, string.format("%s U+%04X advances %d units, not %d", path, codepoint, advance, expected))
    end
  end
end

local function testBytesThatArentAFontAreNotRead()
  assert(FontFile.read("") == nil and FontFile.read("not a font file at all") == nil)
end

testAGlyphsAdvanceIsTheOneLoveMeasures()
testBytesThatArentAFontAreNotRead()
