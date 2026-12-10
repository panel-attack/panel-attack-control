local class = require("common.lib.class")

-- The glyph advances of a TrueType or OpenType font file, read from its tables: the Unicode character map (cmap) gives
-- a character's glyph, and the horizontal metrics (hmtx) that glyph's advance in the font's units.
---@class FontFile
---@field bytes string the whole file
---@field unitsPerEm integer
---@field glyphIndexOf fun(codepoint: integer): integer the glyph of the character, 0 for the missing glyph
---@field metricsOffset integer where hmtx starts
---@field metricCount integer the advances hmtx lists; glyphs after the last have its advance
local FontFile = class(function(self, bytes, unitsPerEm, glyphIndexOf, metricsOffset, metricCount)
  self.bytes = bytes
  self.unitsPerEm = unitsPerEm
  self.glyphIndexOf = glyphIndexOf
  self.metricsOffset = metricsOffset
  self.metricCount = metricCount
end)

---Reads a big-endian unsigned integer of the bytes, starting the given number of bytes in
---@param bytes string
---@param offset integer
---@param count integer
---@return integer
local function readUnsigned(bytes, offset, count)
  local value = 0
  for i = offset + 1, offset + count do
    value = value * 256 + bytes:byte(i)
  end
  return value
end

-- the first four bytes of a TrueType or OpenType font file
local FILE_TAGS = {["\0\1\0\0"] = true, ["OTTO"] = true, ["true"] = true}

---Where each table of the file starts, by its tag, nil when the bytes aren't a font file or a table lies past their end
---@param bytes string
---@return table<string, integer>?
local function readTableOffsets(bytes)
  if #bytes < 12 or not FILE_TAGS[bytes:sub(1, 4)] then
    return nil
  end
  local tableCount = readUnsigned(bytes, 4, 2)
  if #bytes < 12 + tableCount * 16 then
    return nil
  end
  local offsets = {}
  for tableIndex = 0, tableCount - 1 do
    local record = 12 + tableIndex * 16
    local offset, length = readUnsigned(bytes, record + 8, 4), readUnsigned(bytes, record + 12, 4)
    if offset + length > #bytes then
      return nil
    end
    offsets[bytes:sub(record + 1, record + 4)] = offset
  end
  return offsets
end

---The glyph lookup of a format 4 character map, of characters up to U+FFFF in segments
---@param bytes string
---@param map integer where the map starts
---@return fun(codepoint: integer): integer
local function makeSegmentLookup(bytes, map)
  local segmentCount = readUnsigned(bytes, map + 6, 2) / 2
  local ends = map + 14
  local starts = ends + segmentCount * 2 + 2
  local deltas = starts + segmentCount * 2
  local rangeOffsets = deltas + segmentCount * 2
  return function(codepoint)
    local low, high = 0, segmentCount - 1
    while low < high do
      local middle = math.floor((low + high) / 2)
      if readUnsigned(bytes, ends + middle * 2, 2) < codepoint then
        low = middle + 1
      else
        high = middle
      end
    end
    local start = readUnsigned(bytes, starts + low * 2, 2)
    if codepoint > readUnsigned(bytes, ends + low * 2, 2) or codepoint < start then
      return 0
    end
    local delta = readUnsigned(bytes, deltas + low * 2, 2)
    local rangeOffset = readUnsigned(bytes, rangeOffsets + low * 2, 2)
    if rangeOffset == 0 then
      return (codepoint + delta) % 65536
    end
    local glyph = readUnsigned(bytes, rangeOffsets + low * 2 + rangeOffset + (codepoint - start) * 2, 2)
    return glyph == 0 and 0 or (glyph + delta) % 65536
  end
end

---The glyph lookup of a format 12 character map, of any characters in groups of consecutive glyphs
---@param bytes string
---@param map integer where the map starts
---@return fun(codepoint: integer): integer
local function makeGroupLookup(bytes, map)
  local groupCount = readUnsigned(bytes, map + 12, 4)
  local groups = map + 16
  return function(codepoint)
    local low, high = 0, groupCount - 1
    while low <= high do
      local middle = math.floor((low + high) / 2)
      local group = groups + middle * 12
      if codepoint < readUnsigned(bytes, group, 4) then
        high = middle - 1
      elseif codepoint > readUnsigned(bytes, group + 4, 4) then
        low = middle + 1
      else
        return readUnsigned(bytes, group + 8, 4) + codepoint - readUnsigned(bytes, group, 4)
      end
    end
    return 0
  end
end

-- the Unicode character maps, by platform and encoding, in the order FreeType prefers them: the full repertoire first
local UNICODE_MAPS = {{3, 10}, {0, 6}, {0, 4}, {3, 1}, {0, 3}, {0, 2}, {0, 1}, {0, 0}}

---The glyph lookup of the file's preferred Unicode character map, nil when it has none this reads
---@param bytes string
---@param mapsOffset integer where cmap starts
---@return (fun(codepoint: integer): integer)?
local function readGlyphLookup(bytes, mapsOffset)
  local maps = {}
  for record = 0, readUnsigned(bytes, mapsOffset + 2, 2) - 1 do
    local at = mapsOffset + 4 + record * 8
    maps[readUnsigned(bytes, at, 2) .. "," .. readUnsigned(bytes, at + 2, 2)] = mapsOffset + readUnsigned(bytes, at + 4, 4)
  end
  for _, platformAndEncoding in ipairs(UNICODE_MAPS) do
    local map = maps[platformAndEncoding[1] .. "," .. platformAndEncoding[2]]
    if map then
      local format = readUnsigned(bytes, map, 2)
      if format == 12 then
        return makeGroupLookup(bytes, map)
      elseif format == 4 then
        return makeSegmentLookup(bytes, map)
      end
    end
  end
  return nil
end

---The font file of the bytes, nil when they aren't a font file whose tables this reads
---@param bytes string
---@return FontFile?
function FontFile.read(bytes)
  local offsets = readTableOffsets(bytes)
  if not (offsets and offsets.head and offsets.cmap and offsets.hhea and offsets.hmtx) then
    return nil
  end
  local glyphIndexOf = readGlyphLookup(bytes, offsets.cmap)
  local unitsPerEm = readUnsigned(bytes, offsets.head + 18, 2)
  if not glyphIndexOf or unitsPerEm == 0 then
    return nil
  end
  return FontFile(bytes, unitsPerEm, glyphIndexOf, offsets.hmtx, readUnsigned(bytes, offsets.hhea + 34, 2))
end

---The advance of the character's glyph in the font's units
---@param codepoint integer
---@return integer
function FontFile:getUnitAdvance(codepoint)
  local metric = math.min(self.glyphIndexOf(codepoint), self.metricCount - 1)
  return readUnsigned(self.bytes, self.metricsOffset + metric * 4, 2)
end

return FontFile
