--- Walk the home goals: the goals in the Goals row's pane, a goal done while home, its replacement, progress and opening
--- Selects Goals on Home and checks its pane lists the goals, enters the pane and photographs it, unlocks the second goal's
--- achievement as if it was done in play, checks the goal is marked done, then leaves the pane and checks the done goal
--- was replaced in the pane by a new one at the end. Then records a best toward a goal any mode can do, checks it is
--- marked partly done with its best in a badge, opens it and checks Single Player opened and the pane was left, checks
--- back returns into the pane on that goal, and opens a goal of one mode and checks that mode's scene opened. Needs a checkout whose main
--- menu has the Goals row.
local achievements = require("tools.panelAttackControlRuntime.scripts.lib.achievements")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local AchievementGoalLevels = require("client.src.achievements.AchievementGoalLevels")

---@return table
local function getMenuScreen()
  return gameState.getTopScene().menuScreen
end

---@param bot ScriptBot
---@return table row the Goals MenuLevelRow
local function selectGoals(bot)
  if not bot:selectEntry("menu_goals", {exact = true}) then
    bot:fail("Home has no Goals row, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:wait(10)
  local row = getMenuScreen():getCurrentLevel().rows[getMenuScreen().listWithPreview.menu.selectedIndex]
  if not row.pane then
    bot:fail("the Goals row has no pane of goals")
  end
  return row
end

---@param title string a goal row's title, the achievement's text
---@return string? place where the achievement is played
local function placeOf(title)
  for _, catalogRow in ipairs(achievements.getGameAchievements().catalog.rows) do
    if catalogRow.text == title then
      return AchievementGoalLevels.whereToPlay(catalogRow)
    end
  end
end

---@param bot ScriptBot
---@param rows table[] MenuLevelRows
local function logRows(bot, rows)
  for i, row in ipairs(rows) do
    bot:log(i .. ": " .. row.title .. " - " .. tostring(row.subtitle) .. ", mark " .. tostring(row.mark)
            .. ", badge " .. tostring(row.badge) .. (row.tag and (" [" .. row.tag .. "]") or "")
            .. ", played in " .. tostring(placeOf(row.title)))
  end
end

return function(bot)
  menus.waitForMainMenu(bot)
  local goalsRow = selectGoals(bot)
  local list = getMenuScreen().listWithPreview
  bot:log("pane shows " .. #list.paneMenu.menuItems .. " of " .. #goalsRow.pane.rows .. " goals")
  if not list.paneMenu.isVisible or #list.paneMenu.menuItems ~= #goalsRow.pane.rows then
    bot:fail("the Goals row's pane does not list the goals")
  end
  logRows(bot, goalsRow.pane.rows)
  bot:takeShot("home-goals")

  local gameAchievements = achievements.getGameAchievements()
  local slot = gameAchievements.progress.homeSlots[2]
  local doneTitle = gameAchievements.catalog.rowsById[slot.id].text
  gameAchievements.progress:unlock(slot.id, os.time(), "endless")
  gameState.getTopScene():refresh()
  goalsRow = selectGoals(bot)
  bot:tapSelect(20)
  if not menus.isPaneEntered(list) or #getMenuScreen().levels ~= 1 then
    bot:fail("open on Goals did not enter its pane")
  end
  logRows(bot, goalsRow.pane.rows)
  local doneRow
  for _, row in ipairs(goalsRow.pane.rows) do
    if row.title == doneTitle then
      doneRow = row
    end
  end
  if not doneRow or doneRow.mark ~= "done" then
    bot:fail("the goal done while home is not marked done")
  end
  bot:tap("down", 10)
  bot:takeShot("goals-one-done")

  bot:tapBack(20)
  logRows(bot, goalsRow.pane.rows)
  for _, row in ipairs(goalsRow.pane.rows) do
    if row.title == doneTitle then
      bot:fail("the done goal is still listed after leaving")
    end
  end
  local last = goalsRow.pane.rows[#goalsRow.pane.rows]
  if last.tag ~= loc("achievements_new") then
    bot:fail("the replacement goal is not tagged NEW")
  end
  if menus.isPaneEntered(list) or #list.paneMenu.menuItems ~= #goalsRow.pane.rows then
    bot:fail("the pane does not show the goals after leaving it")
  end
  bot:takeShot("goals-replaced")

  local slots = gameAchievements.progress.homeSlots
  local partialIndex, modeIndex
  for i, slot in ipairs(slots) do
    local catalogRow = gameAchievements.catalog.rowsById[slot.id]
    local condition = catalogRow.unlockCondition
    local place = AchievementGoalLevels.whereToPlay(catalogRow)
    if not partialIndex and place == "singlePlayer" and condition and condition.measure and condition.atLeast and condition.atLeast > 1 then
      partialIndex = i
      gameAchievements.progress:recordBests({[condition.measure] = condition.atLeast - 1}, {mode = "endless", level = 10},
                                              gameAchievements.measuresRead)
    elseif not modeIndex and place ~= "singlePlayer" and place ~= "online" then
      modeIndex = i
    end
  end
  if not partialIndex then
    bot:fail("no goal any mode can do to record a best toward")
  end
  gameState.getTopScene():refresh()
  goalsRow = selectGoals(bot)
  bot:tapSelect(20)
  for _ = 2, partialIndex do
    bot:tap("down", 10)
  end
  logRows(bot, goalsRow.pane.rows)
  local partialRow = goalsRow.pane.rows[partialIndex]
  if partialRow.mark ~= "partial" or not partialRow.badge then
    bot:fail("the goal with a best is not marked partly done with a badge")
  end
  bot:takeShot("goals-partial")
  bot:tapSelect(20)
  if getMenuScreen():getCurrentLevel().title ~= "menu_single_player" then
    bot:fail("opening a goal any mode can do did not open Single Player, at " .. tostring(getMenuScreen():getCurrentLevel().title))
  end
  bot:log("opening " .. partialRow.title .. " opened Single Player")
  bot:takeShot("goal-opened-single-player")
  if menus.isPaneEntered(getMenuScreen().listWithPreview) then
    bot:fail("opening Single Player from a goal did not leave the goals pane")
  end
  for _, slot in ipairs(gameAchievements.progress.homeSlots) do
    if slot.new then
      bot:fail("opening Single Player from a goal did not tell the goals they were left, NEW goals remain")
    end
  end
  bot:tapBack(20)
  local backList = getMenuScreen().listWithPreview
  if not menus.isPaneEntered(backList) or backList.paneMenu.selectedIndex ~= partialIndex then
    bot:fail("back from Single Player did not return into the goals pane on the goal opened")
  end
  bot:log("back from Single Player returned into the goals pane on goal " .. partialIndex)
  bot:takeShot("back-into-goals")

  if not modeIndex then
    bot:log("no goal of one mode to open")
    bot:quit()
  end
  bot:tapBack(20)
  goalsRow = selectGoals(bot)
  bot:tapSelect(20)
  for _ = 2, modeIndex do
    bot:tap("down", 10)
  end
  local modeRow = goalsRow.pane.rows[modeIndex]
  bot:tapSelect(10)
  bot:waitForState(function(state)
    return state.scene ~= "MainMenuScene"
  end, 300)
  bot:log("opening " .. modeRow.title .. " opened " .. bot:getState().scene)
  if bot:getState().scene == "MainMenuScene" then
    bot:fail("opening a goal of one mode stayed on the main menu")
  end
  bot:wait(30)
  bot:takeShot("goal-opened-mode")
  bot:quit()
end
