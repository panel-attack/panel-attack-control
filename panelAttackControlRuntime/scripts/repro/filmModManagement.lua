--- One-off: film hiding, turning off and showing again one character, stage and panel set in Mod Management, with Vs Self select after each
--- Writes the window as a PNG every other frame into --out/<tab>/, with frames.tsv beside them holding the caption of each
--- frame. For each mod type it picks one shown mod that is not in use, presses its Hidden, Off and Shown buttons with the
--- Mod Management cursor, and after each opens Vs Self character select: the character grid is held still, and the stage or
--- panel carousel is stepped through every option it offers. Fails if select offers the mod while it is hidden or off,
--- or leaves it out while it is shown.
--- @required out the absolute directory the frames go into
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local ui = require("client.src.ui")
local tableUtils = require("common.lib.tableUtils")

local KEYS = menus.PLAYER_KEYS[1]
local STATUS_X = {off = 8, hidden = 10, shown = 12}
local STATUS_NAMES = {off = "Off", hidden = "Hidden", shown = "Shown"}
local FRAME_STEP = 2
local GARBAGE_FRAMES = 10
local HOLD_FRAMES = 75
local STEP_FRAMES = 40

local TYPES = {
  {tab = "mod_manage_characters", tabName = "Characters", configKey = "character", noun = "character",
   all = function() return allCharacters end},
  {tab = "mod_manage_stages", tabName = "Stages", configKey = "stage", noun = "stage", carousel = ui.StageCarousel,
   carouselName = "Stage carousel", element = "stageSelection", all = function() return allStages end},
  {tab = "mod_manage_panels", tabName = "Panel Sets", configKey = "panels", noun = "panel set", carousel = ui.PanelCarousel,
   carouselName = "Panel carousel", element = "panelSelection", all = function() return allPanels end},
}

local film = {recording = false, frame = 0, shot = 0, caption = "", folder = nil, tsv = nil}

local function scene()
  return GAME.navigationStack:getActiveScene()
end

local function caption(bot, text)
  film.caption = text
  bot:log(text)
end

local function displayName(modType, id)
  local mod = modType.all()[id]
  if mod then
    return mod.display_name or mod.name or id
  end
  return id == "__RandomStage" and "Random" or id
end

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

local function moveToRow(bot, y)
  for _ = 1, 200 do
    local position = scene().cursor.selectedGridPos.y
    if position == y then
      return
    end
    bot:tap(position < y and KEYS.down or KEYS.up, 10)
  end
  bot:fail("the cursor never reached row " .. y)
end

local function moveToButton(bot, y, status)
  local cursor = scene().cursor
  local button = cursor.target:getElementAt(y, STATUS_X[status])
  for _ = 1, 20 do
    if cursor.target:getElementAt(y, cursor.selectedGridPos.x) == button then
      return
    end
    bot:tap(cursor.selectedGridPos.x < STATUS_X[status] and KEYS.right or KEYS.left, 12)
  end
  bot:fail("the cursor never reached the " .. status .. " button")
end

local function pressStatus(bot, modType, modId, status)
  local name = displayName(modType, modId)
  caption(bot, "Options > Mod Management: opening the " .. modType.tabName .. " tab")
  menus.chooseEntry(bot, modType.tab, true)
  bot:wait(30)
  local y = findRow(modId)
  if not y then
    bot:fail(modId .. " has no row in " .. modType.tab)
  end
  caption(bot, "Mod Management > " .. modType.tabName .. ": moving to " .. name .. "'s " .. STATUS_NAMES[status] .. " button")
  moveToRow(bot, y)
  moveToButton(bot, y, status)
  bot:wait(20)
  bot:tap(KEYS.swap, 15)
  local tree = scene().tab.loader.tree
  local effective = tree:getEffectiveStatus(tree.nodesById[modId])
  if effective ~= status then
    bot:fail(modId .. " is " .. effective .. " after pressing " .. status)
  end
  caption(bot, "Mod Management > " .. modType.tabName .. ": " .. name .. " is now " .. STATUS_NAMES[status])
  bot:wait(HOLD_FRAMES)
  bot:tap(KEYS.back, 15)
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

local function offeredIds(modType)
  local ids = {}
  if modType.carousel then
    for _, passenger in ipairs(collect(scene().uiRoot, modType.carousel, {})[1].passengers) do
      ids[#ids + 1] = passenger.id
    end
  else
    for _, button in ipairs(scene().ui.characterGrid.elements) do
      ids[#ids + 1] = button.characterId
    end
  end
  return ids
end

-- Steps the carousel through every option once, captioning each, and confirms it back on the one it started on
local function stepThroughCarousel(bot, modType, ids)
  menus.moveCursorTo(bot, modType.element, KEYS.left)
  local carousel = collect(scene().uiRoot, modType.carousel, {})[1]
  bot:tap(KEYS.swap, 15)
  for _ = 1, #ids do
    bot:tap(KEYS.right, 5)
    local passenger = carousel:getSelectedPassenger()
    local index = tableUtils.indexOf(ids, passenger.id)
    caption(bot, string.format("%s, option %d of %d: %s", modType.carouselName, index, #ids, displayName(modType, passenger.id)))
    bot:wait(STEP_FRAMES)
  end
  bot:tap(KEYS.swap, 15)
end

local function checkSelectScreen(bot, modType, modId, status)
  local name = displayName(modType, modId)
  caption(bot, "Opening Vs Self character select with " .. name .. " " .. STATUS_NAMES[status])
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {KEYS.swap})
  bot:wait(20)
  local ids = offeredIds(modType)
  local isOffered = tableUtils.contains(ids, modId)
  if isOffered ~= (status == "shown") then
    bot:fail(modId .. " is " .. status .. " but select offers it: " .. tostring(isOffered))
  end
  local verdict = string.format("%s is %s: select %s", name, STATUS_NAMES[status], isOffered and "offers it" or "leaves it out")
  if modType.carousel then
    caption(bot, verdict .. ". Stepping through the " .. modType.carouselName:lower())
    bot:wait(40)
    stepThroughCarousel(bot, modType, ids)
  else
    caption(bot, verdict .. " (" .. (#ids - 1) .. " characters and Random on the grid)")
    bot:wait(HOLD_FRAMES * 2)
  end
  caption(bot, verdict)
  bot:wait(HOLD_FRAMES)
  menus.leaveSetup(bot, "CharacterSelectVsSelf", "MainMenu")
end

local function startClip(folder)
  os.execute("mkdir -p '" .. folder .. "'")
  film.folder = folder
  film.tsv = io.open(folder .. "/frames.tsv", "w")
  film.shot = 0
  film.recording = true
end

local function endClip()
  film.recording = false
  film.tsv:close()
end

return function(bot)
  local out = bot:arg("out")
  if not out or out:sub(1, 1) ~= "/" then
    bot:fail("--out must be an absolute directory")
  end
  bot:watch(function()
    if not film.recording then
      return
    end
    film.frame = film.frame + 1
    if film.frame % FRAME_STEP ~= 0 then
      return
    end
    film.shot = film.shot + 1
    bot:shot(string.format("%s/%05d.png", film.folder, film.shot))
    film.tsv:write(film.shot, "\t", film.caption, "\n")
    if film.shot % GARBAGE_FRAMES == 0 then
      collectgarbage("collect")
    end
  end)

  menus.toMainMenu(bot)
  openModManagement(bot)
  local picked = {}
  for _, modType in ipairs(TYPES) do
    menus.chooseEntry(bot, modType.tab, true)
    picked[modType] = pickMod(bot, modType)
    bot:log("picked " .. modType.tab .. ": " .. picked[modType])
    bot:tap(KEYS.back, 15)
  end
  leaveModManagement(bot)

  for _, modType in ipairs(TYPES) do
    startClip(out .. "/" .. modType.tab)
    local modId = picked[modType]
    caption(bot, "Before: " .. displayName(modType, modId) .. " (" .. modType.noun .. ") is Shown")
    checkSelectScreen(bot, modType, modId, "shown")
    for _, status in ipairs({"hidden", "off", "shown"}) do
      caption(bot, "Main menu > Options > Mod Management")
      openModManagement(bot)
      pressStatus(bot, modType, modId, status)
      caption(bot, "Back to the main menu")
      leaveModManagement(bot)
      checkSelectScreen(bot, modType, modId, status)
    end
    endClip()
  end
  bot:quit()
end
