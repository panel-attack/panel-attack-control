--- Check that Training's Special Missions start Invisible Area: Training Bronze with the leftmost column covered
--- Opens Training, then its Special Missions menu, picks Invisible Area, sets level 8 in character select and plays until the stack
--- tops out. Checks the stack covers one column, shoots the match, and checks the match end was evaluated as training on
--- the Bronze preset at level 8 with one hidden column, the context the Invisible Area rule needs. Then plays Endless and
--- Vs Yourself straight after, while the player still holds Invisible Area's training settings, and a plain Factory
--- training, and checks each covers nothing.
local achievements = require("tools.panelAttackControlRuntime.scripts.lib.achievements")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local training = require("tools.panelAttackControlRuntime.scripts.lib.training")

local LEVEL = 8

---@param bot ScriptBot
---@param wanted integer
local function chooseLevel(bot, wanted)
  local level = bot:getState().level
  if level ~= wanted then
    menus.moveCursorTo(bot, "levelSelection", "left")
    menus.adjustSelection(bot, level < wanted and "right" or "left", math.abs(wanted - level))
  end
  if bot:getState().level ~= wanted then
    bot:fail("the level is " .. tostring(bot:getState().level) .. ", not " .. wanted)
  end
end

-- the modes played after Invisible Area that must show every column: the Single Player row, its setup and game scenes
local LATER_MODES = {
  {row = "menu_endless", setup = "EndlessMenuScene", game = "EndlessGameScene", shot = "endless-match"},
  {row = "menu_vs_yourself", setup = "CharacterSelectVsSelfScene", game = "VsSelfGameScene", shot = "vs-self-match"},
}

-- Opens a Single Player row from the main menu, which leaving a mode returns to inside Single Player
---@param bot ScriptBot
---@param mode table
local function openSinglePlayerMode(bot, mode)
  if bot:selectEntry("menu_single_player", {exact = true}) then
    bot:tapSelect(30)
  end
  if not bot:selectEntry(mode.row, {exact = true}) then
    bot:fail("no row " .. mode.row .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tapSelect(30)
  bot:waitForSceneToEnd("MainMenuScene", menus.SCENE_FRAMES)
  bot:waitForScene(mode.setup, 60)
end

---@param bot ScriptBot
---@return table stack
local function getPlayerStack(bot)
  local match = gameState.getBattleRoom().match
  if not match then
    bot:fail("no match is running: " .. bot:summarizeState())
  end
  return match.stacks[1]
end

return function(bot)
  local evaluated
  local gameAchievements = achievements.getGameAchievements()
  local evaluate = gameAchievements.evaluate
  gameAchievements.evaluate = function(self, measurements, context, mode)
    if context.event == nil then
      evaluated = {measurements = measurements, context = context}
    end
    return evaluate(self, measurements, context, mode)
  end

  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenuScene")
  menus.chooseEntry(bot, "achievement_category_special_missions", true)
  local level = gameState.getTopGameScene().menuScreen:getCurrentLevel()
  if level.title ~= "achievement_category_special_missions" then
    bot:fail("Special Missions did not open its menu, the menu is " .. tostring(level.title))
  end
  bot:takeShot("special-missions")
  menus.chooseEntry(bot, "special_mission_invisible_area", true)
  bot:waitForScene("CharacterSelectVsSelfScene", 60)
  menus.claimDevices(bot, {"z"})
  chooseLevel(bot, LEVEL)
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "TrainingGameScene")
  menus.checkClockRuns(bot)
  local stack = getPlayerStack(bot)
  bot:log("hidden columns " .. tostring(stack.hiddenColumns))
  if stack.hiddenColumns ~= 1 then
    bot:fail("Invisible Area's stack should cover one column")
  end
  bot:wait(240)
  bot:takeShot("invisible-area-match")
  menus.raiseToTopOut(bot, {"c"})
  menus.dismissResult(bot, nil, "CharacterSelectVsSelfScene")
  gameAchievements.evaluate = evaluate

  if not evaluated then
    bot:fail("the match end was not evaluated")
    return
  end
  local context = evaluated.context
  bot:log(string.format("mode %s, preset %s, level %s, hidden columns %s, alive frames %s", tostring(context.mode),
                        tostring(context.preset), tostring(context.level), tostring(context.hiddenColumns),
                        tostring(evaluated.measurements.aliveFrames)))
  if context.mode ~= "training" or context.preset ~= "Bronze" or context.level ~= LEVEL or context.hiddenColumns ~= 1 then
    bot:fail("the match was not evaluated as Invisible Area's setup")
  end

  menus.leaveSetup(bot, "CharacterSelectVsSelfScene", "TrainingMenuScene")
  -- out of Special Missions, then out of Training
  bot:tapBack(20)
  bot:tapBack(20)
  menus.waitForMainMenu(bot)

  -- straight after Invisible Area, while the player still holds its training settings
  for _, mode in ipairs(LATER_MODES) do
    openSinglePlayerMode(bot, mode)
    menus.claimDevices(bot, {"z"})
    menus.startMatch(bot, mode.setup, mode.game)
    menus.checkClockRuns(bot)
    local modeStack = getPlayerStack(bot)
    bot:log(mode.game .. " hidden columns " .. tostring(modeStack.hiddenColumns))
    if modeStack.hiddenColumns ~= 0 then
      bot:fail(mode.game .. " after Invisible Area should cover nothing")
    end
    bot:wait(120)
    bot:takeShot(mode.shot)
    menus.abortMatch(bot, mode.setup)
    menus.leaveSetup(bot, mode.setup)
  end

  openSinglePlayerMode(bot, {row = "menu_training", setup = "TrainingMenuScene"})
  training.choosePattern(bot, "factory")
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelfScene", 60)
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "TrainingGameScene")
  menus.checkClockRuns(bot)
  local factoryStack = getPlayerStack(bot)
  bot:log("factory hidden columns " .. tostring(factoryStack.hiddenColumns))
  if factoryStack.hiddenColumns ~= 0 then
    bot:fail("a plain training after Invisible Area should cover nothing")
  end
  bot:takeShot("factory-match")
  bot:quit()
end
