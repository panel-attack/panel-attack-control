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
  local graphics = windowless.newGraphics(fakeImageApi(1, 1), love.font)
  assert(graphics.isActive() == false and graphics.isCreated() == false)
  assert(graphics.rectangle("fill", 0, 0, 10, 10) == nil)
end

local function testTheScreenIsTheGameCanvas()
  local graphics = windowless.newGraphics(fakeImageApi(1, 1), love.font)
  local width, height = graphics.getDimensions()
  assert(width == 1280 and height == 720 and graphics.getWidth() == 1280 and graphics.getHeight() == 720)
end

local function testAnImageFileKeepsItsSizeAtItsScale()
  local images = fakeImageApi(200, 100)
  local image = windowless.newGraphics(images, love.font).newImage("panels/a@2x.png")
  local width, height = image:getDimensions()
  local pixelWidth, pixelHeight = image:getPixelDimensions()
  assert(width == 100 and height == 50, width .. "x" .. height)
  assert(image:getWidth() == 100 and image:getHeight() == 50)
  assert(pixelWidth == 200 and pixelHeight == 100 and image:getDPIScale() == 2)
end

local function testAnImageFileIsFreedOnceMeasured()
  local images = fakeImageApi(4, 4)
  windowless.newGraphics(images, love.font).newImage("panels/a.png")
  assert(images.decoded[1] == "panels/a.png" and images.released == 1)
end

local function testAnImageFromDecodedPixelsIsNotFreed()
  local images = fakeImageApi(8, 6)
  local data = images.newImageData("made by the caller")
  local image = windowless.newGraphics(images, love.font).newImage(data)
  local width, height = image:getDimensions()
  assert(width == 8 and height == 6 and image:getDPIScale() == 1 and images.released == 0)
end

local function testACanvasHasTheSizeAskedFor()
  local canvas = windowless.newGraphics(fakeImageApi(1, 1), love.font).newCanvas(64, 32)
  local width, height = canvas:getDimensions()
  assert(width == 64 and height == 32)
end

-- the fonts the game makes, measured by love.font as LÖVE's own fonts measure: the expected numbers are what the same
-- calls on real fonts return in a game with a window. The texts have no pairs of letters the font kerns, which LÖVE
-- measures and love.font can't.
local JP_FONT = "client/assets/fonts/jp.ttf"

local function testAFontHasTheMetricsOfTheRealFont()
  local font = windowless.newGraphics(fakeImageApi(1, 1), love.font).newFont(13, "normal", 1)
  assert(font:getHeight() == 18 and font:getAscent() == 14 and font:getDescent() == -4, font:getHeight() .. " " .. font:getAscent())
  assert(font:getBaseline() == 14 and font:getLineHeight() == 1 and font:getDPIScale() == 1)
end

local function testAFontWithoutASizeIsLovesDefault()
  local graphics = windowless.newGraphics(fakeImageApi(1, 1), love.font)
  local font = graphics.newFont()
  assert(font:getHeight() == 18 and font:getWidth("Hello") == 32, font:getHeight() .. " " .. font:getWidth("Hello"))
  assert(graphics.getFont():getHeight() == 18, "the font in use before any is set is LÖVE's default")
end

local function testAFontMeasuresTextByItsGlyphs()
  local font = windowless.newGraphics(fakeImageApi(1, 1), love.font).newFont(13, "normal", 1)
  local expected = {["Hello"] = 32, ["a\tb"] = 29, ["a\rb"] = 15, ["ab\ncdef"] = 26, ["  "] = 7, ["W"] = 12, [""] = 0}
  for text, width in pairs(expected) do
    assert(font:getWidth(text) == width, string.format("%q is %s wide, not %s", text, font:getWidth(text), width))
  end
end

local function testAFontAtTwiceTheDpiMeasuresInPoints()
  local font = windowless.newGraphics(fakeImageApi(1, 1), love.font).newFont(13, "normal", 2)
  assert(font:getHeight() == 18 and font:getAscent() == 14 and font:getDPIScale() == 2)
  assert(font:getWidth("Hello, World!") == 78.5, font:getWidth("Hello, World!"))
end

local function testAFontWrapsAsLoveWraps()
  local font = windowless.newGraphics(fakeImageApi(1, 1), love.font).newFont(13, "normal", 1)
  local cases = {
    {"The quick brown fox jumps", 60, 60, "The quick |brown |fox jumps"},
    {"aaaa bbbb cc\ndd", 50, 48, "aaaa |bbbb cc|dd"},
    {"Mississippi", 20, 19, "Mi|ssi|ssi|ppi"},
    {"a\n\nb\n", 100, 8, "a||b"},
    {"a  b", 8, 8, "a  |b"},
    {"  lead", 10, 8, "  |l|e|a|d"},
    {"x", 0, 0, "x"},
    {"tab\there now", 30, 28, "tab\t|here |now"},
  }
  for _, case in ipairs(cases) do
    local width, lines = font:getWrap(case[1], case[2])
    local joined = table.concat(lines, "|")
    assert(width == case[3] and joined == case[4], string.format("%q at %d wrapped to %q, %s wide", case[1], case[2], joined, width))
  end
end

local function testAFontTakesTheGlyphsItLacksFromItsFallbacks()
  local graphics = windowless.newGraphics(fakeImageApi(1, 1), love.font)
  local font = graphics.newFont(14, "normal", 1)
  local japanese = graphics.newFont(love.filesystem.newFileData(JP_FONT), 14, "normal", 1)
  assert(font:getWidth("Aあ") == 17 and not font:hasGlyphs("あ"), "a missing glyph is the font's own missing glyph")
  assert(japanese:getWidth("Aあ") == 24)
  font:setFallbacks(japanese)
  assert(font:getWidth("Aあ") == 23 and font:hasGlyphs("あ"), font:getWidth("Aあ"))
  assert(font:getHeight() == 19, "the height is the font's own")
end

local function testAFontFromAFileHasThatFontsMetrics()
  local font = windowless.newGraphics(fakeImageApi(1, 1), love.font).newFont(JP_FONT, 14, "normal", 1)
  assert(font:getWidth("Aあ") == 24, font:getWidth("Aあ"))
end

local function testTheFontSetIsTheFontInUse()
  local graphics = windowless.newGraphics(fakeImageApi(1, 1), love.font)
  local font = graphics.newFont(20)
  graphics.setFont(font)
  assert(graphics.getFont() == font)
  graphics.push("all")
  local other = graphics.setNewFont(30)
  assert(graphics.getFont() == other and other:getHeight() > font:getHeight())
  graphics.pop()
  assert(graphics.getFont() == font, "pop puts back the font push(\"all\") saved")
  graphics.reset()
  assert(graphics.getFont():getHeight() == 18, "reset puts back LÖVE's default font")
end

local function testTextKnowsTheFontItWasMadeWith()
  local graphics = windowless.newGraphics(fakeImageApi(1, 1), love.font)
  local font = graphics.newFont(12)
  assert(graphics.newText(font, "abc"):getFont() == font)
  assert(graphics.newTextBatch(font, "abc"):getFont() == font)
  assert(graphics.newText():getFont() == graphics.getFont(), "text made without a font has the current one")
  local other = graphics.newFont(24)
  local text = graphics.newText(font, "abc")
  text:setFont(other)
  assert(text:getFont() == other, "a font set later replaces the one it was made with")
  assert(text:getWidth() == other:getWidth("abc"), "and the text is measured again in it")
end

local function testTextMeasuresWhatItHoldsAsLoveDoes()
  local graphics = windowless.newGraphics(fakeImageApi(1, 1), love.font)
  local font = graphics.newFont(13, "normal", 1)
  local text = graphics.newTextBatch(font, "ab\ncd")
  local function assertDimensions(expectedWidth, expectedHeight, what)
    local width, height = text:getDimensions()
    assert(width == expectedWidth and height == expectedHeight, what .. " is " .. width .. "x" .. height)
  end
  assertDimensions(15, 36, "two lines")
  text:set("abc\n")
  assertDimensions(22, 18, "a line ended by a newline")
  text:set("")
  assertDimensions(0, 0, "nothing")
  text:setf("The quick brown fox jumps", 60, "left")
  assertDimensions(60, 54, "text wrapped at a limit")
  text:setf("a\n\nb\n", 100, "center")
  assertDimensions(8, 54, "wrapped text with an empty line")
  assert(text:add("Hello") == 2, "text added is numbered after what is held")
  assertDimensions(32, 18, "the text added last")
  assert(text:getWidth(1) == 8 and text:getHeight(1) == 54, "the text held first")
  text:set({{1, 0, 0, 1}, "ab", {0, 1, 0, 1}, "cd"})
  assertDimensions(30, 18, "colored text")
  font:setLineHeight(1.5)
  assert(font:getHeight() == 18 and font:getLineHeight() == 1.5)
  text:set("ab\ncd")
  assertDimensions(15, 54, "lines 1.5 high")
  text:setf("ab\ncd", 100, "left")
  assertDimensions(15, 54, "wrapped lines 1.5 high")
end

local function testAnythingElseAnObjectIsAskedDoesNothing()
  local image = windowless.newGraphics(fakeImageApi(2, 2), love.font).newImage("a.png")
  assert(image:setMipmapFilter("nearest") == image)
end

local function testAnImageRemembersTheFilterItWasGiven()
  local image = windowless.newGraphics(fakeImageApi(2, 2), love.font).newImage("a.png")
  assert(image:getFilter() == "linear", "an image starts linear, as LÖVE's default filter")
  assert(image:setFilter("nearest", "linear", 4) == nil)
  local min, mag, anisotropy = image:getFilter()
  assert(min == "nearest" and mag == "linear" and anisotropy == 4, tostring(min) .. " " .. tostring(mag) .. " " .. tostring(anisotropy))
end

local function testACanvasRunsWhatIsRenderedToIt()
  local canvas = windowless.newGraphics(fakeImageApi(1, 1), love.font).newCanvas(64, 32)
  local ran = false
  canvas:renderTo(function() ran = true end)
  assert(ran, "renderTo should run the function, whose drawing does nothing")
end

local function testTheWindowIsClosed()
  local window = windowless.newWindow()
  local width, height, flags = window.getMode()
  assert(window.isOpen() == false and window.getFullscreen() == false)
  assert(width == 1280 and height == 720 and flags.fullscreen == false)
  assert(window.setTitle("a title") == nil)
end

-- the game's fullscreen toggle reads the mode back to flip it, so the mode it set has to stick
local function testTheWindowKeepsTheFullscreenItWasGiven()
  local window = windowless.newWindow()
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

-- A controller plugged into the computer, or pressed while a run plays, never reaches the game
local function testAControllerOnTheComputerNeverReachesTheGame()
  local realPad = {}
  local joystick = {getJoysticks = function() return {realPad} end, getJoystickCount = function() return 1 end}
  local reached = {}
  local handlers = {}
  for _, name in ipairs({"joystickadded", "joystickremoved", "joystickpressed", "joystickreleased", "joystickaxis", "joystickhat",
    "gamepadpressed", "gamepadreleased", "gamepadaxis", "keypressed"}) do
    handlers[name] = function()
      reached[#reached + 1] = name
    end
  end
  windowless.ignoreControllers(joystick, handlers)
  assert(#joystick.getJoysticks() == 0, "no controller is connected")
  assert(joystick.getJoystickCount() == 0)
  for name, handler in pairs(handlers) do
    handler(realPad, 1)
  end
  assert(#reached == 1 and reached[1] == "keypressed", "only the keyboard's event got through: " .. table.concat(reached, ", "))
end

testNothingIsDrawn()
testTheScreenIsTheGameCanvas()
testAnImageFileKeepsItsSizeAtItsScale()
testAnImageFileIsFreedOnceMeasured()
testAnImageFromDecodedPixelsIsNotFreed()
testACanvasHasTheSizeAskedFor()
testAFontHasTheMetricsOfTheRealFont()
testAFontWithoutASizeIsLovesDefault()
testAFontMeasuresTextByItsGlyphs()
testAFontAtTwiceTheDpiMeasuresInPoints()
testAFontWrapsAsLoveWraps()
testAFontTakesTheGlyphsItLacksFromItsFallbacks()
testAFontFromAFileHasThatFontsMetrics()
testTheFontSetIsTheFontInUse()
testTextKnowsTheFontItWasMadeWith()
testTextMeasuresWhatItHoldsAsLoveDoes()
testAnythingElseAnObjectIsAskedDoesNothing()
testAnImageRemembersTheFilterItWasGiven()
testACanvasRunsWhatIsRenderedToIt()
testTheWindowIsClosed()
testTheWindowKeepsTheFullscreenItWasGiven()
testAControllerOnTheComputerNeverReachesTheGame()
