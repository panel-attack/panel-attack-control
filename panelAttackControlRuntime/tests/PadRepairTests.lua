local PadRepair = require("tools.panelAttackControlRuntime.scripts.session.PadRepair")

-- Stands in for a love joystick, which is only ever asked what it physically has and what its
-- gamepad mapping says. The mapping is what a working binding has to be rebuilt from.
---@param options table
local function fakeJoystick(options)
  return {
    hats = options.hats or 0,
    axes = options.axes or 0,
    getHatCount = function(self) return self.hats end,
    getAxisCount = function(self) return self.axes end,
    getButtonCount = function() return 16 end,
    getGUID = function() return "testguid" end,
    isGamepad = function() return true end,
    getGamepadMapping = function(_, gamepadButton)
      local buttons = {dpup = 12, dpdown = 13, dpleft = 14, dpright = 15, a = 1, b = 2, x = 3, y = 4,
                       leftshoulder = 10, rightshoulder = 11, start = 7}
      if options.dpadIsHat and string.find(gamepadButton, "dp", 1, true) then
        return "hat", 1
      end
      if options.unmapped and options.unmapped[gamepadButton] then
        return nil, nil
      end
      if buttons[gamepadButton] then
        return "button", buttons[gamepadButton]
      end

      return nil, nil
    end,
  }
end

local function testAButtonBindingIsAlive()
  local joystick = fakeJoystick({})

  assert(PadRepair.isDeadBinding("testguid:1:12", joystick) == false)
end

local function testAHatBindingIsDeadOnAPadWithoutHats()
  -- inputManager reads hats by polling getHatCount, so a hat binding on a pad that reports none
  -- can never fire no matter what the player presses
  local joystick = fakeJoystick({hats = 0})

  assert(PadRepair.isDeadBinding("testguid:1:up1", joystick) == true)
end

local function testAHatBindingIsAliveWhenThePadHasThatHat()
  local joystick = fakeJoystick({hats = 1})

  assert(PadRepair.isDeadBinding("testguid:1:left1", joystick) == false)
end

local function testAnAxisBindingIsDeadWhenThePadLacksThatAxis()
  local withAxis = fakeJoystick({axes = 6})
  local withoutAxis = fakeJoystick({axes = 2})

  assert(PadRepair.isDeadBinding("testguid:1:+y3", withAxis) == false)
  assert(PadRepair.isDeadBinding("testguid:1:+y3", withoutAxis) == true)
end

local function testABindingForAnotherPadIsLeftAlone()
  local joystick = fakeJoystick({hats = 0})

  -- a second pad's bindings live in their own configuration and say nothing about this one
  assert(PadRepair.isDeadBinding("otherguid:1:up1", joystick) == false)
end

local function testPlanRebindsOnlyTheDeadBindings()
  local joystick = fakeJoystick({hats = 0})
  local config = {
    Up = "testguid:1:up1",
    Down = "testguid:1:down1",
    Swap1 = "testguid:1:2",
    Start = "testguid:1:7",
  }

  local plan = PadRepair.plan(config, joystick, 1)

  assert(#plan == 2)
  local repaired = {}
  for _, change in ipairs(plan) do
    repaired[change.keyName] = change
  end
  assert(repaired.Up.newBinding == "testguid:1:12")
  assert(repaired.Up.oldBinding == "testguid:1:up1")
  assert(repaired.Down.newBinding == "testguid:1:13")
  assert(repaired.Swap1 == nil)
  assert(repaired.Start == nil)
end

local function testPlanKeepsAHatBindingWhenThePadReallyUsesAHat()
  -- the pad reports a hat and the mapping says the dpad is that hat, so the saved binding is what
  -- the game would produce anyway and rewriting it would be churn
  local joystick = fakeJoystick({hats = 1, dpadIsHat = true})
  local config = {Up = "testguid:1:up1"}

  assert(#PadRepair.plan(config, joystick, 1) == 0)
end

local function testPlanReportsADeadBindingItCannotRebuild()
  -- nothing in the gamepad mapping produces a taunt, so a dead taunt binding has no replacement
  -- and the script needs to be told rather than quietly left with a key that does nothing
  local joystick = fakeJoystick({hats = 0, axes = 0, unmapped = {rightshoulder = true}})
  local config = {Raise2 = "testguid:1:+y3"}

  local plan = PadRepair.plan(config, joystick, 1)

  assert(#plan == 1)
  assert(plan[1].keyName == "Raise2")
  assert(plan[1].newBinding == nil)
end

local function testDescribeNamesEveryChange()
  local joystick = fakeJoystick({hats = 0})
  local config = {Up = "testguid:1:up1"}

  local description = PadRepair.describe(PadRepair.plan(config, joystick, 1))

  assert(string.find(description, "Up", 1, true) ~= nil)
  assert(string.find(description, "up1", 1, true) ~= nil)
  assert(string.find(description, "12", 1, true) ~= nil)
end

local function testDescribeSaysSoWhenNothingIsWrong()
  local joystick = fakeJoystick({hats = 0})

  assert(PadRepair.describe(PadRepair.plan({Swap1 = "testguid:1:2"}, joystick, 1)) == "every binding is alive")
end

testAButtonBindingIsAlive()
testAHatBindingIsDeadOnAPadWithoutHats()
testAHatBindingIsAliveWhenThePadHasThatHat()
testAnAxisBindingIsDeadWhenThePadLacksThatAxis()
testABindingForAnotherPadIsLeftAlone()
testPlanRebindsOnlyTheDeadBindings()
testPlanKeepsAHatBindingWhenThePadReallyUsesAHat()
testPlanReportsADeadBindingItCannotRebuild()
testDescribeNamesEveryChange()
testDescribeSaysSoWhenNothingIsWrong()
