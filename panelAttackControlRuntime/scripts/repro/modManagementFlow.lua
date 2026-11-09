--- One-off: hide, turn off and show a character, a stage and a panel set in Mod Management, checking Vs Self character select after each
--- Picks one mod of each type that is shown and not the one in use, sets its status with the Mod Management cursor the way a
--- player does, then opens Vs Self character select and checks the character grid, the stage carousel and the panel carousel
--- list it only while it is shown. Puts every mod back to shown at the end.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local ui = require("client.src.ui")
local tableUtils = require("common.lib.tableUtils")

local KEYS = menus.PLAYER_KEYS[1]
-- grid columns of the status buttons in ModManagement
local STATUS_X = {off = 8, hidden = 10, shown = 12}

local TYPES = {
  {tab = "mod_manage_characters", configKey = "character", all = function() return allCharacters end,
   enabled = function() return characters end, visible = function() return visibleCharacters end},
  {tab = "mod_manage_stages", configKey = "stage", all = function() return allStages end,
   enabled = function() return stages end, visible = function() return visibleStages end},
  {tab = "mod_manage_panels", configKey = "panels", all = function() return allPanels end,
   enabled = function() return panels end, visible = function() return visiblePanels end},
}

local function scene()
  return GAME.navigationStack:getActiveScene()
end

-- Returns the row of the mod's own node in the open tab
local function findRow(modId)
  local modManagement = scene()
  local rows = modManagement.tab.loader.tree:getDisplayRows(modManagement.collapsedKeys[modManagement.tab])
  for y, row in ipairs(rows) do
    if row.node.mod and row.node.mod.id == modId and not row.linkedFrom then
      return y
    end
  end
end

-- Picks a shown mod with nothing inside it that is not the one in use, preferring one in the player's own folder
local function pickMod(bot, modType)
  local tree = scene().tab.loader.tree
  local fallback
  for _, node in ipairs(tree:getModNodesInOrder()) do
    local mod = node.mod
    local isLeaf = #node.children == 0 and (not mod.subIds or #mod.subIds == 0)
    if isLeaf and mod.id ~= config[modType.configKey] and tree:getEffectiveStatus(node) == "shown" then
      if node.key:sub(1, 1) ~= "@" then
        return mod.id
      end
      fallback = fallback or mod.id
    end
  end
  if not fallback then
    bot:fail("no mod to pick in " .. modType.tab)
  end
  return fallback
end

local function moveCursor(bot, axis, target, keyUp, keyDown)
  for _ = 1, 200 do
    local position = scene().cursor.selectedGridPos[axis]
    if position == target then
      return
    end
    bot:tap(position < target and keyDown or keyUp, 4)
  end
  bot:fail("the cursor never reached " .. axis .. " " .. target .. ", it is at " .. scene().cursor.selectedGridPos[axis])
end

-- Moves the cursor onto the mod's status button and presses it
local function pressStatus(bot, modType, modId, status)
  menus.chooseEntry(bot, modType.tab, true)
  if bot:state().modReceiveMode ~= "Grid" then
    bot:fail(modType.tab .. " did not open its rows: " .. bot:stateSummary())
  end
  local y = findRow(modId)
  if not y then
    bot:fail(modId .. " has no row in " .. modType.tab)
  end
  moveCursor(bot, "y", y, KEYS.up, KEYS.down)
  local cursor = scene().cursor
  local button = cursor.target:getElementAt(y, STATUS_X[status])
  for _ = 1, 20 do
    if cursor.target:getElementAt(y, cursor.selectedGridPos.x) == button then
      break
    end
    bot:tap(cursor.selectedGridPos.x < STATUS_X[status] and KEYS.right or KEYS.left, 4)
  end
  if cursor.target:getElementAt(y, cursor.selectedGridPos.x) ~= button then
    bot:fail("the cursor never reached the " .. status .. " button, it is at x " .. cursor.selectedGridPos.x)
  end
  bot:tap(KEYS.swap, 15)
  local node = scene().tab.loader.tree.nodesById[modId]
  local effective = scene().tab.loader.tree:getEffectiveStatus(node)
  if effective ~= status then
    bot:fail(modId .. " is " .. effective .. " after pressing " .. status)
  end
  bot:shot(status .. "-" .. modType.tab)
  bot:tap(KEYS.back, 15)
end

-- Checks the game's lists of the mod type agree with the status
local function checkLists(bot, modType, modId, status)
  local isEnabled = modType.enabled()[modId] ~= nil
  local isVisible = tableUtils.contains(modType.visible(), modId)
  bot:log(string.format("%s %s: installed %s, enabled %s, visible %s", modType.tab, modId,
    tostring(modType.all()[modId] ~= nil), tostring(isEnabled), tostring(isVisible)))
  if isEnabled ~= (status ~= "off") or isVisible ~= (status == "shown") then
    bot:fail(modId .. " is " .. status .. " but enabled is " .. tostring(isEnabled) .. " and visible " .. tostring(isVisible))
  end
end

local function collect(element, classTable, found)
  if getmetatable(element) == classTable then
    found[#found + 1] = element
  end
  for _, child in ipairs(element.children or {}) do
    collect(child, classTable, found)
  end
  return found
end

local function passengerIds(carousel)
  local ids = {}
  for _, passenger in ipairs(carousel.passengers) do
    ids[#ids + 1] = passenger.id
  end
  return ids
end

-- Returns the ids character select offers for each mod type
local function selectScreenIds(bot)
  local characterSelect = scene()
  local characterIds = {}
  for _, button in ipairs(characterSelect.ui.characterGrid.elements) do
    characterIds[#characterIds + 1] = button.characterId
  end
  local stageCarousels = collect(characterSelect.uiRoot, ui.StageCarousel, {})
  local panelCarousels = collect(characterSelect.uiRoot, ui.PanelCarousel, {})
  if #stageCarousels ~= 1 or #panelCarousels ~= 1 then
    bot:fail("expected one stage and one panel carousel, found " .. #stageCarousels .. " and " .. #panelCarousels)
  end
  return {characters = characterIds, stages = passengerIds(stageCarousels[1]), mod_manage_panels = passengerIds(panelCarousels[1])}
end

-- Opens Vs Self character select and checks each picked mod is offered only while shown
local function checkSelectScreen(bot, picked, status)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {KEYS.swap})
  bot:wait(30)
  local offered = selectScreenIds(bot)
  for _, modType in ipairs(TYPES) do
    local modId = picked[modType.tab]
    local isOffered = tableUtils.contains(offered[modType.tab], modId)
    bot:log(string.format("character select %s: %s offered %s (%d offered)", modType.tab, modId, tostring(isOffered),
      #offered[modType.tab]))
    if isOffered ~= (status == "shown") then
      bot:fail(modId .. " is " .. status .. " but character select offers it: " .. tostring(isOffered))
    end
  end
  bot:shot("character-select-" .. status)
  menus.leaveSetup(bot, "CharacterSelectVsSelf", "MainMenu")
end

local function openModManagement(bot)
  menus.openMainMenuEntry(bot, "mm_options", "OptionsMenu")
  menus.chooseEntry(bot, "mod_manage_title", true)
  bot:waitForScene("ModManagement", 120)
end

local function leaveModManagement(bot)
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("OptionsMenu", 60)
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenu", 60)
end

return function(bot)
  menus.toMainMenu(bot)
  openModManagement(bot)
  local picked = {}
  for _, modType in ipairs(TYPES) do
    menus.chooseEntry(bot, modType.tab, true)
    picked[modType.tab] = pickMod(bot, modType)
    bot:log("picked " .. modType.tab .. ": " .. picked[modType.tab])
    bot:tap(KEYS.back, 15)
  end
  leaveModManagement(bot)
  checkSelectScreen(bot, picked, "shown")

  for _, status in ipairs({"hidden", "off", "shown"}) do
    openModManagement(bot)
    for _, modType in ipairs(TYPES) do
      pressStatus(bot, modType, picked[modType.tab], status)
      checkLists(bot, modType, picked[modType.tab], status)
    end
    leaveModManagement(bot)
    checkSelectScreen(bot, picked, status)
  end
  bot:log("modSettings.json: " .. tostring(love.filesystem.read("modSettings.json")))
  bot:log("characters/blacklist.txt: " .. tostring(love.filesystem.read("characters/blacklist.txt")))
  bot:quit()
end
