--- Drive Mod Management's back button below a tab's rows with the keys a player uses
--- Opens the Characters tab, moves down past the last row onto the back button and shoots it, checks up returns to the last
--- row and down from the button wraps to the first, then leaves the tab from the button with x (back) and, reopened, with
--- z (select), and finally with Escape.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local function scene()
  return GAME.navigationStack:getActiveScene()
end

local function expectMode(bot, mode, what)
  if scene().receiveMode ~= mode then
    bot:fail(what .. ": expected " .. mode .. ", receiving " .. scene().receiveMode)
  end
  bot:log(what .. ": " .. mode .. ", cursor on row " .. scene().cursor.selectedGridPos.y)
end

-- Opens the Characters tab if the menu shows, and moves down until the back button has the focus
local function toBackButton(bot)
  if scene().receiveMode == "Menu" then
    menus.chooseEntry(bot, "mod_manage_characters", true)
    expectMode(bot, "Grid", "opened the tab")
  end
  for _ = 1, 200 do
    if scene().receiveMode == "Back" then
      return
    end
    bot:tap("down", 4)
  end
  bot:fail("down never reached the back button")
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openModManagement(bot)

  toBackButton(bot)
  bot:wait(10)
  bot:shot("back-button")
  local lastRow = scene().cursor.target.gridHeight
  bot:tap("up", 6)
  expectMode(bot, "Grid", "up from the back button")
  if scene().cursor.selectedGridPos.y ~= lastRow then
    bot:fail("up did not return to the last row " .. lastRow)
  end
  bot:tap("down", 6)
  expectMode(bot, "Back", "down from the last row")
  bot:tap("down", 6)
  expectMode(bot, "Grid", "down from the back button")
  if scene().cursor.selectedGridPos.y ~= 1 then
    bot:fail("down from the back button did not wrap to the first row")
  end

  for _, key in ipairs({"x", "z", "escape"}) do
    toBackButton(bot)
    bot:tap(key, 6)
    expectMode(bot, "Menu", key .. " on the back button")
  end
  bot:quit()
end
