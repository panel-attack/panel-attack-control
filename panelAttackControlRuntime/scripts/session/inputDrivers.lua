local PadRepair = require("tools.panelAttackControlRuntime.scripts.session.PadRepair")
local inputManager = require("client.src.inputManager")
local joystickManager = require("common.lib.joystickManager")

-- Lets a script press the game's own actions - Start, Swap1, Up - instead of physical keys and
-- buttons, on either the keyboard or the controller.
-- Pressing a physical thing and hoping it means what the script wanted is how a bot walks itself
-- out of a room: the grid cursor treats Swap2 as escape, and on a configuration saved before the
-- current auto configuration existed the pad button love calls "a" is bound to Swap2, so a bot
-- pressing "a" to confirm actually presses cancel and then leaves.
---@class InputDrivers
local inputDrivers = {}

-- What a driver needs from whatever runs the script: key and controller events, a frame count to
-- measure a budget in, and a way to wait out a frame
---@class InputDriverBot
---@field log fun(self: InputDriverBot, message: string)
---@field getFrame fun(self: InputDriverBot): integer
---@field wait fun(self: InputDriverBot, frames: integer)
---@field hasPad fun(self: InputDriverBot): boolean
---@field canPadDriveAction fun(self: InputDriverBot, keyName: string): boolean
---@field sendPadDown fun(self: InputDriverBot, keyName: string)
---@field sendPadUp fun(self: InputDriverBot, keyName: string)
---@field pressPadAction fun(self: InputDriverBot, keyName: string, holdFrames: integer?)
---@field sendKeyDown fun(self: InputDriverBot, key: string)
---@field sendKeyUp fun(self: InputDriverBot, key: string)
---@field press fun(self: InputDriverBot, key: string, holdFrames: integer?)

local MOVES = {"Left", "Right", "Up", "Down"}

-- The key the player's own keyboard configuration uses for an action
---@param keyName string
---@return string?
local function findKeyboardKey(keyName)
  for _, config in ipairs(inputManager.inputConfigurations) do
    if config.deviceType == "keyboard" and config[keyName] then
      return config[keyName]
    end
  end

  return nil
end

-- The pad the game would drive, along with the number its bindings are keyed on
---@return love.Joystick?
---@return integer|string|nil customId
local function registerFirstPad()
  local joystick = love.joystick.getJoysticks()[1]
  if not joystick then
    return nil, nil
  end

  joystickManager:registerJoystick(joystick)
  local guid = joystick:getGUID()
  local byId = joystickManager.guidsToJoysticks[guid]

  return joystick, byId and byId[joystick:getID()]
end

-- Rebinds, for this run only, every controller binding the connected pad can no longer produce.
-- A configuration saved for a pad that reported a hat keeps its up1/down1 bindings forever, and on
-- a pad that reports no hats those never fire again, so a bot bound that way cannot move at all.
-- Nothing is written to disk: a scripted run must not leave the player's key file rearranged.
---@param bot ScriptBot|InputDriverBot the script's bot, or a stand-in with the same methods
---@return boolean repaired whether the pad can drive every action after this
function inputDrivers.repairPad(bot)
  local joystick, customId = registerFirstPad()
  if not joystick or not customId then
    bot:log("no configured controller to repair")
    return false
  end

  -- BootScene shows the input configuration menu when the input manager has unsaved changes, and
  -- a repair that is deliberately never saved must not count as one or every scripted run stops on
  -- a menu nobody is there to answer
  local hadUnsavedChanges = inputManager.hasUnsavedChanges

  for index, config in ipairs(inputManager.inputConfigurations) do
    local changes = PadRepair.plan(config, joystick, customId)
    if #changes > 0 then
      bot:log(string.format("controller configuration %d: %s", index, PadRepair.describe(changes)))
      for _, change in ipairs(changes) do
        if change.newBinding then
          inputManager:changeKeyBindingOnInputConfiguration(config, change.keyName, change.newBinding, true)
        end
      end
      config:updateCachedProperties()
    end
  end

  inputManager.hasUnsavedChanges = hadUnsavedChanges

  return bot:canPadDriveAction("Up") and bot:canPadDriveAction("Swap1") and bot:canPadDriveAction("Start")
end

-- Builds the driver a script presses things through
---@param bot ScriptBot|InputDriverBot the script's bot, or a stand-in with the same methods
---@param wantsPad boolean whether the script asked to be played on the controller
---@return table driver
function inputDrivers.create(bot, wantsPad)
  if wantsPad and bot:hasPad() then
    inputDrivers.repairPad(bot)
  end

  -- the pad is only worth using if it can actually deliver the actions, and it cannot when its
  -- directions are bound to a hat or an axis that no event can reproduce
  local padIsUsable = wantsPad and bot:hasPad() and bot:canPadDriveAction("Up") and bot:canPadDriveAction("Swap1")
      and bot:canPadDriveAction("Start")
  if wantsPad and not padIsUsable then
    bot:log("the controller cannot drive every action by event, playing on the keyboard instead")
  end

  local driver = {kind = padIsUsable and "pad" or "keyboard"}
  local budget = nil

  -- Holds every press this driver makes to an input budget. It belongs here rather than in a CPU's
  -- own files because those are frozen one copy per version: a version that set its own ceiling
  -- would beat the field on pressing speed instead of on play, and versions frozen before any
  -- limit existed could not be held to one at all.
  ---@param inputBudget table? the computer player's InputBudget, which only checkouts with one have; nil removes the limit,
  --- which is what menus run without
  driver.limitInputs = function(inputBudget)
    budget = inputBudget
  end

  -- What the budget has left, for a CPU that wants to decide how to spend it
  ---@return table? snapshot
  driver.budgetSnapshot = function()
    if not budget then
      return nil
    end

    return {remaining = budget:remaining(bot:getFrame()), limit = budget.limit, window = budget.window}
  end

  ---@param keyName string one of consts.KEY_NAMES
  driver.hold = function(keyName)
    if padIsUsable then
      bot:sendPadDown(keyName)
    else
      bot:sendKeyDown(findKeyboardKey(keyName) or "return")
    end
  end

  ---@param keyName string
  driver.release = function(keyName)
    if padIsUsable then
      bot:sendPadUp(keyName)
    else
      bot:sendKeyUp(findKeyboardKey(keyName) or "return")
    end
  end

  ---@param keyName string one of consts.KEY_NAMES
  ---@param holdFrames integer?
  driver.press = function(keyName, holdFrames)
    -- an input over the allowance waits for the window to roll rather than being dropped: the CPU
    -- still wants the press, it just cannot have it yet
    while budget and not budget:allows(bot:getFrame()) do
      bot:wait(1)
    end
    if budget then
      budget:spend(bot:getFrame())
    end

    if padIsUsable then
      bot:pressPadAction(keyName, holdFrames)
    else
      bot:press(findKeyboardKey(keyName) or "return", holdFrames)
    end
  end

  driver.move = function()
    driver.press(MOVES[math.random(#MOVES)], 2)
  end

  return driver
end

return inputDrivers
