--- Set the player name: leave without saving, refuse a blank name, then type and confirm a new one
--- The profile's own name is put back afterwards.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local NEW_NAME = "JamBoxBot"

-- Opens the set name menu, clears the field with backspace and types a name
---@param bot ScriptBot
---@param name string
local function enterName(bot, name)
  menus.openMainMenuEntry(bot, "mm_set_name", "SetNameMenuScene")
  bot:wait(10)
  for _ = 1, #(bot:getConfig("name") or "") + 2 do
    bot:tap("backspace", 3)
  end
  bot:enterText(name)
  bot:wait(10)
end

-- Puts the profile's name back. A fresh profile has no name, which the menu refuses to save, so this sets
-- the config the way the menu would rather than typing it.
---@param original string
local function restoreName(original)
  config.name = original
  write_conf_file()
  GAME.localPlayer.name = original
end

return function(bot)
  menus.waitForMainMenu(bot)
  local original = bot:getConfig("name") or ""

  enterName(bot, NEW_NAME)
  bot:takeShot("typed-name")
  bot:tap("escape", 10)
  bot:waitForScene("MainMenuScene", 60)
  if bot:getConfig("name") ~= original then
    bot:fail("escape saved the name: " .. tostring(bot:getConfig("name")))
  end

  enterName(bot, "")
  bot:tap("return", 20)
  if bot:getSceneName() ~= "SetNameMenuScene" then
    bot:fail("return accepted a blank name and left for " .. tostring(bot:getSceneName()))
  end
  bot:takeShot("blank-name")
  bot:tap("escape", 10)
  bot:waitForScene("MainMenuScene", 60)

  enterName(bot, NEW_NAME)
  bot:tap("return", 10)
  bot:waitForScene("MainMenuScene", 60)
  if bot:getConfig("name") ~= NEW_NAME then
    bot:fail("return did not save the name, it is " .. tostring(bot:getConfig("name")))
  end
  bot:log("name set to " .. NEW_NAME)

  restoreName(original)
  bot:quit()
end
