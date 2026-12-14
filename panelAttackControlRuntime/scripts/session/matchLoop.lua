--- Play Vs Self matches back to back with no input, until the game is closed
--- The stack tops out on its own, which ends each match. For reproducing a long session; the game's --heartbeat=30 through launch shows
--- frame cost drifting.
return function(bot)
  local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")

  local matchNumber = 0
  while true do
    matchNumber = matchNumber + 1

    menus.readyUp(bot, "CharacterSelectVsSelfScene")

    bot:waitForScene("VsSelfGameScene", menus.SCENE_FRAMES)
    bot:log(string.format("match %d started on frame %d", matchNumber, bot:getFrame()))

    bot:waitForMatchEnd()
    bot:log(string.format("match %d ended on frame %d", matchNumber, bot:getFrame()))

    -- the game over screen shows for a second before it will take a key to leave
    bot:waitSeconds(1.5)
    while bot:getSceneName() == "VsSelfGameScene" do
      bot:tapSelect(30)
    end

    bot:waitForScene("CharacterSelectVsSelfScene", 600)
    bot:log(string.format("back in character select on frame %d", bot:getFrame()))
  end
end
