--- Start a Vs Self match and check that its simulation clock advances
--- Takes screenshots of character select and the match. Does not check their contents or play the match.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- long enough for the countdown to finish and panels to be on screen
local SETTLE_FRAMES = 240

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  bot:takeShot("vs-self-character-select")

  if not menus.readyUp(bot, "CharacterSelectVsSelfScene") then
    bot:fail("could not ready up on CharacterSelectVsSelfScene: " .. bot:summarizeState())
  end
  bot:waitForScene("VsSelfGameScene", menus.SCENE_FRAMES)
  bot:log("match started on frame " .. bot:getFrame())

  bot:wait(SETTLE_FRAMES)
  local moved = bot:waitForChange(function(state)
    return state.matchClock
  end, 120)
  if not moved then
    bot:fail("the match clock is not advancing: " .. bot:summarizeState())
  end
  bot:log("match running, " .. bot:summarizeState())
  bot:takeShot("vs-self-match")
  bot:quit()
end
