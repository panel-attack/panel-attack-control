--- Open the debug settings over a match with the shortcut, change one, and close them
--- Checks that the match pauses under them, that they take the presses, and that they close with the shortcut and with back.
local DebugSettings = require("client.src.debug.DebugSettings")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local checks = require("tools.panelAttackControlRuntime.scripts.lib.checks")

local SYSTEM_KEYS = {"lalt", "lctrl", "lshift"}

---@param bot ScriptBot
local function pressShortcut(bot)
  for _, key in ipairs(SYSTEM_KEYS) do
    bot:sendKeyDown(key)
  end
  bot:wait(3)
  bot:tap("d", 5)
  for _, key in ipairs(SYSTEM_KEYS) do
    bot:sendKeyUp(key)
  end
  bot:wait(5)
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  bot:wait(120)

  pressShortcut(bot)
  bot:takeShot("1-over-the-match")
  local match = gameState.getTopGameScene().match
  checks.expect(bot, GAME.overlayStack:isOpen(), "the shortcut opened the debug settings")
  checks.expect(bot, match.isPaused, "the match paused under them")
  local setting = DebugSettings.getDefinitions()[1]
  local before = DebugSettings.get(setting.key)
  bot:tapSelect(10)
  bot:takeShot("2-first-setting-changed")
  checks.expect(bot, DebugSettings.get(setting.key) ~= before, "select changed " .. setting.label)
  DebugSettings.set(setting.key, before)
  pressShortcut(bot)
  checks.expect(bot, not GAME.overlayStack:isOpen(), "the shortcut closed them")
  bot:takeShot("3-closed")

  pressShortcut(bot)
  bot:tapBack(20)
  checks.expect(bot, not GAME.overlayStack:isOpen(), "back closed them")
  checks.expect(bot, bot:getSceneName() == "VsSelfGameScene" and match.isPaused, "back left the match where it was")
  bot:quit()
end
