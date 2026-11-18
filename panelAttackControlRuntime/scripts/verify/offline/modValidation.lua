--- Photograph the warning that lists the mods that failed to validate, scroll it, and leave it with Escape
--- Shows the warning for a made-up invalid mod with a reason too long for the screen, as boot would with broken mods installed, shoots it, scrolls it down a
--- page and shoots it again, then checks Escape returns to the main menu. A render check: the real warning needs broken
--- mods in the save directory at boot.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local ModLoader = require("client.src.mods.ModLoader")
local ModValidationScene = require("client.src.scenes.ModValidationScene")

return function(bot)
  menus.toMainMenu(bot)
  local invalidMods = ModLoader.invalidMods
  ModLoader.invalidMods = {}
  local reasons = {}
  for index = 1, 60 do
    reasons[index] = "problem " .. index .. ": its config.json has no name"
  end
  ModLoader.invalidMods[{id = "brokenMod", path = "characters/brokenMod"}] = table.concat(reasons, "\n")
  GAME.navigationStack:push(ModValidationScene())
  ModLoader.invalidMods = invalidMods
  bot:waitForScene("ModValidationScene", 120)
  bot:wait(30)
  bot:shot("mod-warning")
  bot:tap("down", 10)
  bot:tap("down", 10)
  bot:tap("right", 10)
  bot:wait(10)
  local scene = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  local container = scene.scrollText or scene.scrollContainer
  local label = container.label or container.children[1]
  bot:log("scrolled to " .. container.scrollOffset .. ", the text is " .. label.height .. " high in " .. container.height)
  bot:shot("mod-warning-scrolled")
  bot:tap("escape", 10)
  bot:waitForScene("MainMenu", 120)
  bot:quit()
end
