local loveVersion = require("tools.panelAttackControlRuntime.loveVersion")

local function testLove12IsAccepted()
  assert(loveVersion.findProblem(12, 0) == nil)
end

local function testALaterLoveIsAccepted()
  assert(loveVersion.findProblem(13, 1) == nil)
end

local function testLove11IsRefusedWithWhatWasFound()
  local message = loveVersion.findProblem(11, 5)
  assert(message ~= nil)
  assert(message:find("LÖVE 12", 1, true), message)
  assert(message:find("11.5", 1, true), message)
end

-- the tool starts whatever love is on the path unless LOVE names another, so the fix is to name one
local function testTheRefusalSaysHowToPickAnotherLove()
  local message = assert(loveVersion.findProblem(11, 5))
  assert(message:find("LOVE=", 1, true), message)
end

testLove12IsAccepted()
testALaterLoveIsAccepted()
testLove11IsRefusedWithWhatWasFound()
testTheRefusalSaysHowToPickAnotherLove()
