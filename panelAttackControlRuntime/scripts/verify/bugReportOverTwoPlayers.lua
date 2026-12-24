--- Open a bug report over local two player character select, where every press goes to the report
--- Checks that neither player's keys nor typing move a cursor behind the report, and that a back closes it and gives both
--- players their cursors again.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local selectCursors = require("tools.panelAttackControlRuntime.scripts.lib.selectCursors")
local checks = require("tools.panelAttackControlRuntime.scripts.lib.checks")

local KEYS = menus.PLAYER_KEYS
local HOLD_SECONDS = 1.5
-- for the slow frame of a screenshot to pass, which would make a key pressed in it repeat
local FRAMES_AFTER_SHOT = 10
-- letters player 2's keyboard binds, among them its directions
local TYPED = "wasdjk"

---@param cursor table
---@return string
local function describePosition(cursor)
  return cursor.selectedGridPos.x .. "," .. cursor.selectedGridPos.y
end

-- Returns the player's cursor on character select, failing without one
---@param bot ScriptBot
---@param playerNumber integer
---@return table
local function getCursor(bot, playerNumber)
  local cursor = selectCursors.findCursor(playerNumber)
  if not cursor then
    bot:fail("character select has no cursor for player " .. playerNumber)
  end
  return cursor --[[@as table]]
end

---@param report table
---@return integer
local function getSelectedIndex(report)
  return menus.getRowsHolder(report).menu.selectedIndex
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2pScene", menus.SCENE_FRAMES)
  menus.claimDevices(bot, {KEYS[1].swap, KEYS[2].swap})
  local first, second = getCursor(bot, 1), getCursor(bot, 2)

  bot:sendKeyDown("up")
  bot:hold(KEYS[1].start, HOLD_SECONDS)
  bot:sendKeyUp("up")
  bot:wait(20)
  checks.expect(bot, GAME.overlayStack:isOpen(), "player 1's hold opened the report")
  local report = gameState.getTopScene()
  checks.expect(bot, report.descriptionField.isEditing, "the report started typing")
  bot:tap("escape", 20)
  local firstAt, secondAt, selected = describePosition(first), describePosition(second), getSelectedIndex(report)

  bot:tap(KEYS[2].down, 10)
  checks.expect(bot, getSelectedIndex(report) == selected + 1,
                "player 2's key moved the report's selection to " .. getSelectedIndex(report))
  bot:tap(KEYS[2].up, 10)
  checks.expect(bot, getSelectedIndex(report) == selected, "and back to " .. getSelectedIndex(report))
  checks.expect(bot, describePosition(second) == secondAt, "player 2's cursor stayed")
  bot:takeShot("1-player-2-pressed")
  bot:wait(FRAMES_AFTER_SHOT)

  bot:tap("down", 10)
  checks.expect(bot, getSelectedIndex(report) == selected + 1,
                "player 1's key moved the report's selection to " .. getSelectedIndex(report))
  checks.expect(bot, describePosition(first) == firstAt and describePosition(second) == secondAt, "no cursor moved with it")
  bot:tap("up", 10)
  checks.expect(bot, getSelectedIndex(report) == selected, "and back to " .. getSelectedIndex(report))

  bot:tap(KEYS[1].swap, 20)
  bot:enterText(TYPED)
  for letter in TYPED:gmatch(".") do
    bot:tap(letter, 5)
  end
  bot:takeShot("2-typed")
  bot:wait(FRAMES_AFTER_SHOT)
  checks.expect(bot, report.descriptionField.value == TYPED, "the field holds " .. report.descriptionField.value)
  checks.expect(bot, describePosition(second) == secondAt, "typing moved no cursor")
  bot:tap("escape", 20)
  checks.expect(bot, GAME.overlayStack:isOpen() and not report.descriptionField.isEditing, "escape ended the typing")

  bot:tap("escape", 20)
  checks.expect(bot, not GAME.overlayStack:isOpen(), "escape closed the report")
  checks.expect(bot, gameState.getTopScene().name == "CharacterSelect2pScene", "character select was not left")
  bot:tap(KEYS[1].left, 10)
  bot:tap(KEYS[2].left, 10)
  checks.expect(bot, describePosition(first) ~= firstAt, "player 1's cursor moves again")
  checks.expect(bot, describePosition(second) ~= secondAt, "player 2's cursor moves again")
  bot:takeShot("3-closed")
  bot:quit()
end
