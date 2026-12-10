local InputBudget = require("common.engine.computerPlayers.InputBudget")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")

-- The arena's limit has to be enforced where the presses actually happen, which is the driver. It
-- cannot live in a CPU's own files: those are frozen per version, so a version could simply raise
-- its own ceiling and beat the field on pressing speed rather than on play.
local frame = 0
local pressed = {}
local bot = {
  hasPad = function() return false end,
  canPadDriveAction = function() return false end,
  pressPadAction = function() end,
  log = function() end,
  getFrame = function() return frame end,
  wait = function(_, frames)
    frame = frame + math.max(0, frames or 0)
  end,
  press = function(_, key, holdFrames)
    pressed[#pressed + 1] = {key = key, frame = frame}
    frame = frame + (holdFrames or 2)
  end,
}
for name, fn in pairs(bot) do
  bot[name] = function(...)
    local first = ...
    if first == bot then
      return fn(...)
    end
    return fn(bot, ...)
  end
end

local driver = inputDrivers.create(bot, false)
driver.limitInputs(InputBudget.new(2, 600))

driver.press("Left", 1)
driver.press("Left", 1)
assert(#pressed == 2, "the first presses inside the allowance go straight through")

-- The third has to wait for the window to roll rather than being dropped: a CPU that asked for an
-- input still wants it, it just cannot have it yet.
local before = frame
driver.press("Left", 1)
assert(#pressed == 3, "an input over the allowance is delayed, not thrown away")
assert(frame - before >= 598, "the third press must wait for the window, waited " .. (frame - before))

-- And the CPU can see what it has, so it can decide how to spend it rather than being surprised.
local snapshot = driver.budgetSnapshot()
assert(snapshot and snapshot.limit == 2 and snapshot.window == 600,
       "the driver must report the budget it is enforcing")
-- one, not zero: waiting out the window for the third press aged the second one out of it
assert(snapshot.remaining == 1, "the snapshot must count only the presses still inside the window")

print("input driver budget tests passed")
