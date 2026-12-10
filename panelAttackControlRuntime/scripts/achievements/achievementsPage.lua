--- Walk the achievements page from Home: the home row's level preview, the categories, a category's UNLOCKED and best rows
--- Seeds an x2 chain unlock and a best x6 chain, opens Achievements from Home, then Chains, photographing the unlocked
--- row tagged UNLOCKED and marked done and the locked x7 row's best so far, marked open. Picks Open in the filter row at
--- the top of the list and checks the x2 row is gone, then leaves and comes back to check the UNLOCKED tag cleared.
--- Needs a checkout whose main menu has the Achievements row.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

---@param bot ScriptBot
---@param entry string
local function openRow(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tap("z", 20)
end

-- The level of the menu screen on top the player is on
---@return table level a MenuLevel
local function getCurrentLevel()
  return gameState.getTopScene().menuScreen:getCurrentLevel()
end

---@param level table a MenuLevel
---@param title string
---@return table? row a MenuLevelRow
local function findRow(level, title)
  for _, row in ipairs(level.rows) do
    if row.title == title then
      return row
    end
  end
end

return function(bot)
  menus.waitForMainMenu(bot)
  local achievements = GAME.achievements
  achievements.progress:unlock("x2-chain", os.time(), "endless")
  achievements.progress.seenOnPage["x2-chain"] = nil
  achievements.progress:recordBests({bestChain = 6}, {mode = "endless", level = 10}, achievements.measuresRead)
  gameState.getTopScene():refresh()

  if not bot:selectEntry("menu_achievements", {exact = true}) then
    bot:fail("Home has no Achievements row, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:wait(10)
  bot:takeShot("home-achievements")
  bot:tap("z", 20)
  local level = getCurrentLevel()
  bot:log("opened " .. level.title .. " with " .. #level.rows .. " rows")
  if level.title ~= "menu_achievements" then
    bot:fail("Achievements opened " .. level.title)
  end
  bot:takeShot("achievements")

  local chains = loc("achievement_category_chains")
  openRow(bot, chains)
  level = getCurrentLevel()
  local x2 = achievements.catalog.rowsById["x2-chain"].text
  local x7 = achievements.catalog.rowsById["x7-chain"].text
  local x2Row = findRow(level, x2)
  local x7Row = findRow(level, x7)
  bot:log(x2 .. ": " .. tostring(x2Row and x2Row.subtitle) .. ", tag " .. tostring(x2Row and x2Row.tag) .. ", mark "
          .. tostring(x2Row and x2Row.mark) .. "; " .. x7 .. " mark " .. tostring(x7Row and x7Row.mark))
  if not x2Row or x2Row.tag ~= loc("achievements_unlocked") then
    bot:fail("the x2 chain row is not tagged UNLOCKED")
  end
  if x2Row.mark ~= "done" or not x7Row or x7Row.mark ~= "open" then
    bot:fail("the x2 row should be marked done and the x7 row open")
  end
  bot:selectEntry(x2, {exact = true})
  bot:wait(10)
  bot:takeShot("chains-unlocked")
  bot:selectEntry(x7, {exact = true})
  bot:wait(10)
  bot:takeShot("chains-best")

  if not level.rows[1].setting then
    bot:fail("the first row of Chains is not the filter")
  end
  bot:selectEntry("achievements_filter", {exact = true})
  bot:tap("right", 20)
  level = getCurrentLevel()
  bot:log("filter row " .. tostring(level.rows[1].setting.get()) .. ", " .. #level.rows .. " rows")
  if findRow(level, x2) then
    bot:fail("the Open filter still lists the unlocked x2 row")
  end
  bot:takeShot("chains-filter-open")
  bot:tap("left", 20)
  level = getCurrentLevel()
  if not findRow(level, x2) then
    bot:fail("the All filter does not list the x2 row again")
  end

  bot:tap("escape", 20)
  bot:tap("escape", 20)
  openRow(bot, "menu_achievements")
  openRow(bot, chains)
  level = getCurrentLevel()
  x2Row = findRow(level, x2)
  bot:log("after leaving, " .. x2 .. ": " .. tostring(x2Row and x2Row.subtitle) .. ", tag " .. tostring(x2Row and x2Row.tag))
  if not x2Row or x2Row.tag or not tostring(x2Row.subtitle):find(loc("achievements_done"), 1, true) then
    bot:fail("the x2 chain row should be Done with no tag after leaving the page")
  end
  bot:selectEntry(x2, {exact = true})
  bot:wait(10)
  bot:takeShot("chains-done")
  bot:quit()
end
