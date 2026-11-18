local window = require("tools.panelAttackControlRuntime.window")

local function testASizeAloneIsRead()
  local width, height, x, y = window.read("1280x720")
  assert(width == 1280 and height == 720 and x == nil and y == nil)
end

local function testASizeWithAPositionIsRead()
  local width, height, x, y = window.read("640x360@100,50")
  assert(width == 640 and height == 360 and x == 100 and y == 50)
end

local function testSomethingElseIsNotAWindow()
  assert(window.read("big") == nil)
  assert(window.read(nil) == nil)
end

local function testNoneMeansNoWindow()
  assert(window.isNone("none"))
  assert(not window.isNone(nil))
  assert(not window.isNone("1280x720"))
end

local function testNoWindowAskedForIsTheDefault()
  local width, height, x, y = window.resolve(nil)
  assert(width == 1024 and height == 576 and x == 0 and y == 0, table.concat({width, height, x, y}, ","))
end

local function testASizeAloneGoesToTheTopLeft()
  local width, height, x, y = window.resolve("800x600")
  assert(width == 800 and height == 600 and x == 0 and y == 0)
end

local function testASizeAndPositionAreKeptAsAskedFor()
  local width, height, x, y = window.resolve("2560x1440@100,50")
  assert(width == 2560 and height == 1440 and x == 100 and y == 50)
end

local function fakeWindowApi(width, height, fullscreen)
  local api = {calls = {}}
  local function record(name)
    return function(...)
      api.calls[#api.calls + 1] = {name = name, ...}
    end
  end
  api.isOpen = function() return true end
  api.getDesktopDimensions = function() return 3840, 2160 end
  api.getMode = function() return width, height, {fullscreen = fullscreen} end
  api.setTitle = record("setTitle")
  api.updateMode = record("updateMode")
  api.setPosition = record("setPosition")
  api.maximize = record("maximize")

  return api
end

local function callsNamed(api, name)
  local found = {}
  for _, call in ipairs(api.calls) do
    if call.name == name then
      found[#found + 1] = call
    end
  end

  return found
end

-- updateMode without a position centers the window, which is the jump away from the top left
local function testAResizeCarriesThePositionWithIt()
  local api = fakeWindowApi(1280, 720, false)
  window.park("1024x576@0,0", "title", api)

  local updates = callsNamed(api, "updateMode")
  assert(#updates == 1)
  assert(updates[1][1] == 1024 and updates[1][2] == 576)
  assert(updates[1][3].x == 0 and updates[1][3].y == 0, "the resize names no position")
  assert(#callsNamed(api, "setPosition") == 0)
end

local function testAWindowAlreadyTheRightSizeIsOnlyMoved()
  local api = fakeWindowApi(1024, 576, false)
  window.park("1024x576@0,0", "title", api)

  assert(#callsNamed(api, "updateMode") == 0)
  local moves = callsNamed(api, "setPosition")
  assert(#moves == 1 and moves[1][1] == 0 and moves[1][2] == 0)
end

local function testAFullscreenWindowIsBroughtBackWithItsPosition()
  local api = fakeWindowApi(1024, 576, true)
  window.park("1024x576@0,0", "title", api)

  local updates = callsNamed(api, "updateMode")
  assert(#updates == 1 and updates[1][3].fullscreen == false and updates[1][3].x == 0)
end

local function testASizeWithoutAPositionGoesToTheTopLeft()
  local api = fakeWindowApi(1280, 720, false)
  window.park("800x600", "title", api)

  local updates = callsNamed(api, "updateMode")
  assert(updates[1][3].x == 0 and updates[1][3].y == 0)
end

local function testParkingWithNoWindowAskedForUsesTheDefault()
  local api = fakeWindowApi(800, 600, false)
  window.park(nil, "title", api)

  local updates = callsNamed(api, "updateMode")
  assert(#updates == 1 and updates[1][1] == 1024 and updates[1][2] == 576 and updates[1][3].x == 0)
end

local function testFitFillsTheScreen()
  local api = fakeWindowApi(1024, 576, false)
  window.park("fit", "title", api)

  assert(#callsNamed(api, "maximize") == 1)
  assert(#callsNamed(api, "updateMode") == 0, "a fit window is not resized to the default first")
end

local function testFitBringsAFullscreenWindowBackBeforeFilling()
  local api = fakeWindowApi(1024, 576, true)
  window.park("fit", "title", api)

  local updates = callsNamed(api, "updateMode")
  assert(#updates == 1 and updates[1][3].fullscreen == false)
  assert(api.calls[#api.calls].name == "maximize")
end

local function testFitOpensAtTheDefaultSize()
  local width, height = window.resolve("fit")
  assert(width == 1024 and height == 576)
end

testFitFillsTheScreen()
testFitBringsAFullscreenWindowBackBeforeFilling()
testFitOpensAtTheDefaultSize()
testAResizeCarriesThePositionWithIt()
testAWindowAlreadyTheRightSizeIsOnlyMoved()
testAFullscreenWindowIsBroughtBackWithItsPosition()
testASizeWithoutAPositionGoesToTheTopLeft()
testParkingWithNoWindowAskedForUsesTheDefault()
testASizeAloneIsRead()
testASizeWithAPositionIsRead()
testSomethingElseIsNotAWindow()
testNoWindowAskedForIsTheDefault()
testASizeAloneGoesToTheTopLeft()
testASizeAndPositionAreKeptAsAskedFor()
testNoneMeansNoWindow()
