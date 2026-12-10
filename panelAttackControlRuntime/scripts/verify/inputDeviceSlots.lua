--- Photograph the input device icons: the claim overlay's slots and character select's input button
--- Opens local Vs, claims a keyboard for player one and shoots the overlay, shoots it again with player two's key
--- half held, finishes the claim and shoots character select, then leaves to the main menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  menus.waitForMainMenu(bot)
  local nested = menus.isMainMenuNested()
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2pScene", 60)
  if not bot:waitForState(function(state)
    return state.overlayActive == true
  end, 60) then
    bot:fail("the input device overlay did not open")
  end
  bot:hold(menus.PLAYER_KEYS[1].swap, 0.4)
  bot:wait(10)
  bot:takeShot("overlay-one-claimed")
  local key = menus.PLAYER_KEYS[2].swap
  bot:sendKeyDown(key)
  bot:wait(10)
  bot:takeShot("overlay-two-holding")
  bot:wait(20)
  bot:sendKeyUp(key)
  if not bot:waitForState(function(state)
    return state.overlayActive ~= true
  end, 120) then
    bot:fail("the input device overlay stayed open: " .. bot:summarizeState())
  end
  bot:wait(10)
  bot:takeShot("character-select-inputs")
  if nested then
    menus.leaveSetup(bot, "CharacterSelect2pScene")
  else
    menus.leaveSetup(bot, "CharacterSelect2pScene", "LocalGameModeSelectionScene")
    menus.chooseEntry(bot, "back", true)
    bot:waitForScene("MainMenuScene", 60)
  end
  bot:quit()
end
