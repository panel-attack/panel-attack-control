--- Photographs the HUD around the stacks of one mode, for comparing a checkout's HUD with another's
--- Starts the mode through the main menu, waits into the match, then shoots it plain, with a score and less health,
--- with stop time on the first stack and shake on the second, and with more prestop than the bar holds.
--- @arg mode vsSelf, endless, timeAttack, puzzle or vs2p
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local SETUPS = {
  vsSelf = {entry = "mm_1_vs", setup = "CharacterSelectVsSelfScene", game = "VsSelfGameScene"},
  endless = {entry = "mm_1_endless", setup = "EndlessMenuScene", game = "EndlessGameScene"},
  timeAttack = {entry = "mm_1_time", setup = "TimeAttackMenuScene", game = "TimeAttackGameScene"},
}

---@param bot ScriptBot
local function startPuzzle(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {"z"})
  menus.chooseEntry(bot, "Classic", true)
  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
end

---@param bot ScriptBot
local function startTwoPlayer(bot)
  if menus.isMainMenuNested() then
    menus.openRows(bot, {"menu_multiplayer", "menu_versus"})
  else
    menus.openMainMenuEntry(bot, "mm_2_vs_local", "LocalGameModeSelectionScene")
    menus.chooseEntry(bot, "vs", true)
  end
  bot:waitForScene("CharacterSelect2pScene", 120)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap, menus.PLAYER_KEYS[2].swap})
  menus.readyPlayers(bot, 2, "GameBaseScene")
end

return function(bot)
  menus.waitForMainMenu(bot)
  local mode = bot:getArg("mode") or "vsSelf"
  if mode == "puzzle" then
    startPuzzle(bot)
  elseif mode == "vs2p" then
    startTwoPlayer(bot)
  else
    local setup = SETUPS[mode]
    if not setup then
      bot:fail("no mode " .. mode)
    end
    menus.openMainMenuEntry(bot, setup.entry, setup.setup)
    menus.claimDevices(bot, {"z"})
    menus.startMatch(bot, setup.setup, setup.game)
  end
  bot:wait(240)
  bot:takeShot(mode)

  local stacks = gameState.getBattleRoom().match.stacks
  for _, stack in ipairs(stacks) do
    stack.engine.score = 1234
    stack.engine.health = math.floor(stack.engine.health / 2)
  end
  stacks[1].engine.stop_time = 180
  if stacks[2] then
    stacks[2].engine.shake_time = 120
    stacks[2].engine.peak_shake_time = 120
  end
  bot:wait(2)
  bot:takeShot(mode .. "-stop")

  stacks[1].engine.stop_time = 0
  stacks[1].engine.pre_stop_time = 900
  bot:wait(2)
  bot:takeShot(mode .. "-overtime")
  bot:quit()
end
