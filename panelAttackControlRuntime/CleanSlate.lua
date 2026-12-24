local class = require("common.lib.class")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")

-- Resets the scenes, config, and window before each script without restarting the game.
-- Saves the config before the first script and restores it before later scripts.
---@class CleanSlate
---@field deps CleanSlateDeps
---@field snapshot table? the config as it was the first time the game settled
---@field rebuilt boolean whether this reset has built the main menu again
---@field titleFrames integer frames spent on the title screen, which paces the presses through it
---@field returnHeld boolean whether a title screen press of return still waits for its release
---@overload fun(deps: CleanSlateDeps): CleanSlate
local CleanSlate = class(
  ---@param self CleanSlate
  ---@param deps CleanSlateDeps
  function(self, deps)
    self.deps = deps
    self.snapshot = nil
    self.rebuilt = false
    self.titleFrames = 0
    self.returnHeld = false
  end)

---@class CleanSlateDeps
---@field game fun(): table? GAME
---@field config fun(): table the live config table
---@field writeConfig fun()
---@field pushEvent fun(...)
---@field parkWindow fun()

-- frames between presses on the title screen, and how long each press is held
local TITLE_PRESS_EVERY = 30
local TITLE_PRESS_HOLD = 2

-- Restores the snapshot without replacing the outer table, which the game holds references to.
---@param target table
---@param snapshot table
function CleanSlate.restore(target, snapshot)
  for key in pairs(target) do
    target[key] = nil
  end
  for key, value in pairs(snapshot) do
    target[key] = deepcpy(value)
  end
end

-- Starts bringing the game back for the next script
function CleanSlate:begin()
  self.rebuilt = false
  self.titleFrames = 0
end

-- Presses return on the title screen at a steady pace until the game moves past it
function CleanSlate:pressThroughTitle()
  local step = self.titleFrames % TITLE_PRESS_EVERY
  if step == 0 then
    self.deps.pushEvent("keypressed", "return", "return", false)
    self.returnHeld = true
  elseif step == TITLE_PRESS_HOLD then
    self:releaseReturn()
  end
  self.titleFrames = self.titleFrames + 1
end

-- Releases the title screen's press of return. The title screen leaves on the press itself, before the
-- release is due, and a return the game never saw released stays held for the whole script.
function CleanSlate:releaseReturn()
  if self.returnHeld then
    self.deps.pushEvent("keyreleased", "return", "return")
    self.returnHeld = false
  end
end

-- Removes scenes above the bottom scene and cleans up their matches and the battle room.
---@param game table
function CleanSlate:leaveScenes(game)
  local stack = game.navigationStack
  local room = game.battleRoom
  local matches = {}
  for index = 2, #stack.scenes do
    local match = stack.scenes[index].match
    if match and match.deinit and not (room and room.match == match) then
      matches[#matches + 1] = match
    end
  end

  stack:popToTop(nil, function()
    for _, match in ipairs(matches) do
      match:deinit()
    end
    if room and not room.hasShutdown then
      room:shutdown()
    end
  end)
end

-- Advances the reset by one frame
---@return boolean settled true once the game is at a clean main menu, ready for a script
function CleanSlate:update()
  local game = self.deps.game()
  if not game then
    return false
  end
  local stack = game.navigationStack
  if not stack or stack.transition or #stack.scenes == 0 then
    return false
  end

  local top = stack.scenes[#stack.scenes]
  if #stack.scenes > 1 then
    self:leaveScenes(game)
    return false
  end
  if game.battleRoom then
    game.battleRoom:shutdown()
    return false
  end
  if sceneNames.getName(top) == "TitleScreenScene" then
    self:pressThroughTitle()
    return false
  end
  self:releaseReturn()
  if sceneNames.getName(top) ~= "MainMenuScene" then
    return false
  end
  if not self.rebuilt then
    self.rebuilt = true
    stack:replace(getmetatable(top)())
    return false
  end

  local config = self.deps.config()
  if self.snapshot then
    CleanSlate.restore(config, self.snapshot)
  else
    self.snapshot = deepcpy(config)
  end
  self.deps.writeConfig()
  self.deps.parkWindow()

  return true
end

return CleanSlate
