--- Rebind a key in the input configuration menu and bind it back
--- Moves the configuration slider to a keyboard configuration, rebinds its raise2 key to another key,
--- checks the configuration took it, binds the original key back and leaves. Clear All Inputs and Reset
--- Keys To Default are left out: leaving the menu saves the bindings, which would wipe the profile's own.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local KEY = "Raise2"
local SPARE_KEY = "p"

-- The first configuration whose raise2 is a keyboard key, which a script can press to bind it back
---@return integer? index
---@return string? key
local function keyboardConfiguration()
  for index, configuration in ipairs(GAME.input.inputConfigurations) do
    local bound = configuration[KEY]
    if type(bound) == "string" and not bound:find(":", 1, true) and bound ~= SPARE_KEY then
      return index, bound
    end
  end
end

-- Activates the raise2 entry and presses a key once the menu waits for one
---@param bot ScriptBot
---@param index integer
---@param key string
local function bind(bot, index, key)
  menus.chooseEntry(bot, string.lower(KEY), true)
  if not bot:waitForState(function(state)
    return state.settingKey == true
  end, 60) then
    bot:fail("activating " .. KEY .. " did not start listening for a key: " .. bot:stateSummary())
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
  menus.toMainMenu(bot)
  local index, original = keyboardConfiguration()
  if not index then
    bot:fail("no configuration binds " .. KEY .. " to a keyboard key")
  end
  ---@cast index integer
  ---@cast original string

  menus.openMainMenuEntry(bot, "mm_configure", "InputConfigMenu")
  if not bot:selectEntry("configuration", {exact = true}) then
    bot:fail("no configuration slider, highlighted: " .. tostring(bot:selectedText()))
  end
  for _ = 1, 8 do
    if bot:entryValue() == index then
      break
    end
    bot:tap(bot:entryValue() < index and "right" or "left", 10)
  end
  if bot:entryValue() ~= index then
    bot:fail("the configuration slider never reached " .. index .. ", it is on " .. tostring(bot:entryValue()))
  end

  bind(bot, index, SPARE_KEY)
  bot:shot("rebound")
  bind(bot, index, original)

  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenu", 60)
  bot:quit()
end
