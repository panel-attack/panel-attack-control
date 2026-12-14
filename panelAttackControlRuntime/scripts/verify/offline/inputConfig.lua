--- Rebind a key in the input configuration menu and bind it back
--- Picks a keyboard configuration, on the row of configurations above the key rows or on an older menu's slider, rebinds its
--- raise2 key to another key, checks the configuration took it, binds the original key back and leaves. Clear All Inputs and
--- Reset Keys To Default are left out: leaving the menu saves the bindings, which would wipe the profile's own.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local ScriptRunner = require("tools.panelAttackControlRuntime.ScriptRunner")

local KEY = "Raise2"
local SPARE_KEY = "p"

-- The first configuration whose raise2 is a keyboard key, which a script can press to bind it back
---@return integer? index
---@return string? key
local function findKeyboardConfiguration()
  for index, configuration in ipairs(GAME.input.inputConfigurations) do
    local bound = configuration[KEY]
    if type(bound) == "string" and not bound:find(":", 1, true) and bound ~= SPARE_KEY then
      return index, bound
    end
  end
end

-- Whether the input configuration shows its configurations as a row of buttons above its key rows, each part taking the presses
-- in turn, rather than as an older menu's slider
---@return boolean
local function hasRowOfConfigurations()
  return gameState.getTopScene().configurationRow ~= nil
end

-- Moves the presses up to the row of configurations and picks the configuration on it
---@param bot ScriptBot
---@param index integer
local function pickOnRowOfConfigurations(bot, index)
  for _ = 1, 4 do
    if gameState.getTopScene():getPart(gameState.getTopScene().focusedPart) == gameState.getTopScene().configurationRow then
      break
    end
    bot:tap("up", 8)
  end
  if gameState.getTopScene():getPart(gameState.getTopScene().focusedPart) ~= gameState.getTopScene().configurationRow then
    bot:fail("up never reached the row of configurations")
  end
  for _ = 1, 8 do
    if gameState.getTopScene().configIndex == index then
      return
    end
    bot:tap(gameState.getTopScene().configIndex < index and "right" or "left", 10)
  end
  bot:fail("the row of configurations never reached " .. index .. ", it is on " .. tostring(gameState.getTopScene().configIndex))
end

-- Moves the presses down to the key rows and onto the raise2 row
---@param bot ScriptBot
local function selectKeyRow(bot)
  for _ = 1, 40 do
    local keys = gameState.getTopScene().keysMenu
    if gameState.getTopScene():getPart(gameState.getTopScene().focusedPart) == keys
        and ScriptRunner.getEntryLabel(keys.menuItems[keys.selectedIndex]) == string.lower(KEY) then
      return
    end
    bot:tap("down", 8)
  end
  bot:fail("down never reached the " .. KEY .. " row")
end

-- Picks the configuration on an older menu's slider
---@param bot ScriptBot
---@param index integer
local function pickOnSlider(bot, index)
  if not bot:selectEntry("configuration", {exact = true}) then
    bot:fail("no configuration slider, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  for _ = 1, 8 do
    if bot:getSelectedEntryValue() == index then
      break
    end
    bot:tap(bot:getSelectedEntryValue() < index and "right" or "left", 10)
  end
  if bot:getSelectedEntryValue() ~= index then
    bot:fail("the configuration slider never reached " .. index .. ", it is on " .. tostring(bot:getSelectedEntryValue()))
  end
end

-- Activates the raise2 entry and presses a key once the menu waits for one
---@param bot ScriptBot
---@param index integer
---@param key string
local function bind(bot, index, key)
  if hasRowOfConfigurations() then
    selectKeyRow(bot)
    bot:tapSelect(10)
  else
    menus.chooseEntry(bot, string.lower(KEY), true)
  end
  if not bot:waitForState(function(state)
    return state.settingKey == true
  end, 60) then
    bot:fail("activating " .. KEY .. " did not start listening for a key: " .. bot:summarizeState())
  end
  -- the menu only listens once every key is let go, so the press that activated it does not bind
  bot:wait(20)
  bot:tap(key, 20)
  local bound = GAME.input.inputConfigurations[index][KEY]
  if bound ~= key then
    bot:fail("configuration " .. index .. " binds " .. KEY .. " to " .. tostring(bound) .. ", expected " .. key)
  end
  bot:log("configuration " .. index .. " " .. KEY .. " bound to " .. key)
end

return function(bot)
  menus.waitForMainMenu(bot)
  local index, original = findKeyboardConfiguration()
  if not index then
    bot:fail("no configuration binds " .. KEY .. " to a keyboard key")
  end
  ---@cast index integer
  ---@cast original string

  menus.openInputConfiguration(bot)
  if hasRowOfConfigurations() then
    pickOnRowOfConfigurations(bot, index)
  else
    pickOnSlider(bot, index)
  end

  bind(bot, index, SPARE_KEY)
  bot:takeShot("rebound")
  bind(bot, index, original)

  menus.leaveInputConfiguration(bot)
  bot:quit()
end
