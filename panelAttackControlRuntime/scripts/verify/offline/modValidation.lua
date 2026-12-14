--- Photograph the warning that lists the mods that failed to validate, scroll it, and leave it
--- Shows the warning for a made-up invalid mod with a reason too long for the screen, as boot would with broken mods installed, shoots it,
--- scrolls it down a
--- page and shoots it again, then checks leaving it returns to the main menu: z (select) presses its Continue button, or Escape
--- on a checkout from before the button. A render check: the real warning needs broken
--- mods in the save directory at boot.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local ModLoader = require("client.src.mods.ModLoader")
local ModValidationScene = require("client.src.scenes.ModValidationScene")

return function(bot)
  menus.waitForMainMenu(bot)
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
  bot:takeShot("mod-warning")
  bot:tap("down", 10)
  bot:tap("down", 10)
  bot:tap("right", 10)
  bot:wait(10)
  local scene = gameState.getTopScene()
  local container = scene.scrollText or scene.scrollContainer
  local label = container.label or container.children[1]
  -- scrollY from the commit that gave every clipping element its scroll, scrollOffset before it
  local scrolledTo = container.scrollY or container.scrollOffset
  bot:log("scrolled to " .. scrolledTo .. ", the text is " .. label.layoutRect.height .. " high in " .. container.layoutRect.height)
  bot:takeShot("mod-warning-scrolled")
  -- select (the default keyboard's Swap1, z) presses the Continue button that replaced "Press Escape to continue"
  bot:tap(scene.continueButton and "z" or "escape", 10)
  bot:waitForScene("MainMenuScene", 120)
  bot:quit()
end
