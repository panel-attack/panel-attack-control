local windowless = require("tools.panelAttackControlRuntime.windowless")

-- stands in for love.image: every file decodes to the size given, and records what it decoded and freed
local function fakeImageApi(width, height)
  local api = {decoded = {}, released = 0}
  api.newImageData = function(path)
    api.decoded[#api.decoded + 1] = path
    return {
      getDimensions = function() return width, height end,
      release = function() api.released = api.released + 1 end,
    }
  end

  return api
end

local function testNothingIsDrawn()
  local graphics = windowless.graphics(fakeImageApi(1, 1))
  assert(graphics.isActive() == false and graphics.isCreated() == false)
  assert(graphics.rectangle("fill", 0, 0, 10, 10) == nil)
end

local function testTheScreenIsTheGameCanvas()
  local graphics = windowless.graphics(fakeImageApi(1, 1))
  local width, height = graphics.getDimensions()
  assert(width == 1280 and height == 720 and graphics.getWidth() == 1280 and graphics.getHeight() == 720)
end

local function testAnImageFileKeepsItsSizeAtItsScale()
  local images = fakeImageApi(200, 100)
  local image = windowless.graphics(images).newImage("panels/a@2x.png")
  local width, height = image:getDimensions()
  local pixelWidth, pixelHeight = image:getPixelDimensions()
  assert(width == 100 and height == 50, width .. "x" .. height)
  assert(image:getWidth() == 100 and image:getHeight() == 50)
  assert(pixelWidth == 200 and pixelHeight == 100 and image:getDPIScale() == 2)
end

local function testAnImageFileIsFreedOnceMeasured()
  local images = fakeImageApi(4, 4)
  windowless.graphics(images).newImage("panels/a.png")
  assert(images.decoded[1] == "panels/a.png" and images.released == 1)
end

local function testAnImageFromDecodedPixelsIsNotFreed()
  local images = fakeImageApi(8, 6)
  local data = images.newImageData("made by the caller")
  local image = windowless.graphics(images).newImage(data)
  local width, height = image:getDimensions()
  assert(width == 8 and height == 6 and image:getDPIScale() == 1 and images.released == 0)
end

local function testACanvasHasTheSizeAskedFor()
  local canvas = windowless.graphics(fakeImageApi(1, 1)).newCanvas(64, 32)
  local width, height = canvas:getDimensions()
  assert(width == 64 and height == 32)
end

local function testAFontMeasuresText()
  local font = windowless.graphics(fakeImageApi(1, 1)).newFont(12)
  assert(font:getWidth("abc") > 0 and font:getHeight() > 0)
  local width, lines = font:getWrap("abc", 100)
  assert(type(width) == "number" and lines[1] == "abc")
end

local function testAFontWrapsAtSpacesAndNewlines()
  local font = windowless.graphics(fakeImageApi(1, 1)).newFont(12)
  local width, lines = font:getWrap("aaaa bbbb cc\ndd", font:getWidth("bbbb cc"))
  assert(table.concat(lines, "|") == "aaaa|bbbb cc|dd", "wrapped into " .. table.concat(lines, "|"))
  assert(width == font:getWidth("bbbb cc"), "as wide as its widest line, was " .. width)
end

local function testTextKnowsTheFontItWasMadeWith()
  local graphics = windowless.graphics(fakeImageApi(1, 1))
  local font = graphics.newFont(12)
  assert(graphics.newText(font, "abc"):getFont() == font)
  assert(graphics.newTextBatch(font, "abc"):getFont() == font)
  assert(graphics.newText():getFont() == graphics.getFont(), "text made without a font has the current one")
  local other = graphics.newFont(14)
  local text = graphics.newText(font, "abc")
  text:setFont(other)
  assert(text:getFont() == other, "a font set later replaces the one it was made with")
end

local function testTextMeasuresWhatItHolds()
  local graphics = windowless.graphics(fakeImageApi(1, 1))
  local font = graphics.newFont(12)
  local text = graphics.newText(font, "abc")
  assert(text:getWidth() == font:getWidth("abc") and text:getHeight() == font:getHeight(), "the text it was made with")
  text:set("abcdef")
  local width, height = text:getDimensions()
  assert(width == font:getWidth("abcdef") and height == font:getHeight(), "the text it was set to, " .. width .. "x" .. height)
  text:set({{1, 1, 1, 1}, "ab", {0, 0, 0, 1}, "cd"})
  assert(text:getWidth() == font:getWidth("abcd"), "coloured text is measured by its strings")
  text:setf("abc def", font:getWidth("abc"), "left")
  assert(text:getWidth() == font:getWidth("abc") and text:getHeight() == 2 * font:getHeight(), "text wrapped at a limit")
end

local function testAnythingElseAnObjectIsAskedDoesNothing()
  local image = windowless.graphics(fakeImageApi(2, 2)).newImage("a.png")
  assert(image:setMipmapFilter("nearest") == image)
end

local function testAnImageRemembersTheFilterItWasGiven()
  local image = windowless.graphics(fakeImageApi(2, 2)).newImage("a.png")
  assert(image:getFilter() == "linear", "an image starts linear, as LÖVE's default filter")
  assert(image:setFilter("nearest", "linear", 4) == nil)
  local min, mag, anisotropy = image:getFilter()
  assert(min == "nearest" and mag == "linear" and anisotropy == 4, tostring(min) .. " " .. tostring(mag) .. " " .. tostring(anisotropy))
end

local function testACanvasRunsWhatIsRenderedToIt()
  local canvas = windowless.graphics(fakeImageApi(1, 1)).newCanvas(64, 32)
  local ran = false
  canvas:renderTo(function() ran = true end)
  assert(ran, "renderTo should run the function, whose drawing does nothing")
end

local function testTheWindowIsClosed()
  local window = windowless.window()
  local width, height, flags = window.getMode()
  assert(window.isOpen() == false and window.getFullscreen() == false)
  assert(width == 1280 and height == 720 and flags.fullscreen == false)
  assert(window.setTitle("a title") == nil)
end

-- the game's fullscreen toggle reads the mode back to flip it, so the mode it set has to stick
local function testTheWindowKeepsTheFullscreenItWasGiven()
  local window = windowless.window()
  assert(window.setFullscreen(true, "desktop") == true)
  local _, _, flags = window.getMode()
  assert(window.getFullscreen() == true and flags.fullscreen == true)
  window.updateMode(1280, 720, {fullscreen = false})
  assert(window.getFullscreen() == false)
  window.setMode(1280, 720, {fullscreen = true})
  assert(window.getFullscreen() == true)
  window.updateMode(1280, 720, {})
  assert(window.getFullscreen() == true, "a mode that leaves fullscreen out keeps it")
end

testNothingIsDrawn()
testTheScreenIsTheGameCanvas()
testAnImageFileKeepsItsSizeAtItsScale()
testAnImageFileIsFreedOnceMeasured()
testAnImageFromDecodedPixelsIsNotFreed()
testACanvasHasTheSizeAskedFor()
testAFontMeasuresText()
testAFontWrapsAtSpacesAndNewlines()
testTextKnowsTheFontItWasMadeWith()
testTextMeasuresWhatItHolds()
testAnythingElseAnObjectIsAskedDoesNothing()
testAnImageRemembersTheFilterItWasGiven()
testACanvasRunsWhatIsRenderedToIt()
testTheWindowIsClosed()
testTheWindowKeepsTheFullscreenItWasGiven()
