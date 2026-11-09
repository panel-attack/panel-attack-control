--- One-off: film the selected stage or panel set leaving its Vs Self carousel selection when hidden, and when turned off
--- Writes the window as a PNG every other frame into --out/<tab>/, with frames.tsv beside them holding the caption of each
--- frame. Picks a shown mod that is not in use, selects it in the Vs Self carousel, hides it in Mod Management and reopens
--- select, then shows it, selects it again, turns it off and reopens select, and shows it again at the end. Fails unless
--- select starts on the fallback after each change: Random for a stage, the carousel's first entry for a panel set.
--- @required out the absolute directory the frames go into
--- @arg type stages (default) or panels
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local ui = require("client.src.ui")
local consts = require("common.engine.consts")

local KEYS = menus.PLAYER_KEYS[1]
local STATUS_X = {off = 8, hidden = 10, shown = 12}
local STATUS_NAMES = {off = "Off", hidden = "Hidden", shown = "Shown"}
local FRAME_STEP = 2
local GARBAGE_FRAMES = 10
local HOLD_FRAMES = 75
local STEP_FRAMES = 25

local TYPES = {
  stages = {tab = "mod_manage_stages", tabName = "Stages", carousel = ui.StageCarousel, carouselName = "Stage carousel",
    element = "stageSelection", all = function() return allStages end,
    selected = function() return GAME.localPlayer.settings.selectedStageId end,
    fallback = function() return consts.RANDOM_STAGE_SPECIAL_VALUE end, fallbackText = "went to Random"},
  panels = {tab = "mod_manage_panels", tabName = "Panel Sets", carousel = ui.PanelCarousel, carouselName = "Panel carousel",
    element = "panelSelection", all = function() return allPanels end,
    selected = function() return GAME.localPlayer.settings.panelId end,
    fallback = function() return visiblePanels[1] end, fallbackText = "went to its first entry"},
}
local TYPE

local film = {recording = false, frame = 0, shot = 0, caption = "", folder = nil, tsv = nil}

local function scene()
  return GAME.navigationStack:getActiveScene()
end

local function caption(bot, text)
  film.caption = text
  bot:log(text)
end

local function displayName(id)
  if id == consts.RANDOM_STAGE_SPECIAL_VALUE then
    return "Random"
  end
  local mod = TYPE.all()[id]
  return mod and (mod.display_name or mod.name or mod.id) or id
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

-- Picks a shown mod with nothing inside it that is neither in use nor the fallback, preferring the player's own folder
local function pickMod(bot)
  local tree = scene().tab.loader.tree
  local fallback
  for _, node in ipairs(tree:getModNodesInOrder()) do
    local mod = node.mod
    local isLeaf = #node.children == 0 and (not mod.subIds or #mod.subIds == 0)
    local isFree = mod.id ~= TYPE.selected() and mod.id ~= TYPE.fallback()
    if isLeaf and isFree and tree:getEffectiveStatus(node) == "shown" then
      if node.key:sub(1, 1) ~= "@" then
        return mod.id
      end
      fallback = fallback or mod.id
    end
  end
  if not fallback then
    bot:fail("no mod to pick in " .. TYPE.tab)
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

-- Opens Mod Management from the main menu, presses the mod's status button and goes back to the main menu
local function setStatus(bot, modId, status)
  local name = displayName(modId)
  caption(bot, "Main menu > Options > Mod Management")
  openModManagement(bot)
  caption(bot, "Options > Mod Management: opening the " .. TYPE.tabName .. " tab")
  menus.chooseEntry(bot, TYPE.tab, true)
  bot:wait(30)
  local y = findRow(modId)
  if not y then
    bot:fail(modId .. " has no row in " .. TYPE.tab)
  end
  caption(bot, "Mod Management > " .. TYPE.tabName .. ": moving to " .. name .. "'s " .. STATUS_NAMES[status] .. " button")
  moveToRow(bot, y)
  moveToButton(bot, y, status)
  bot:wait(20)
  bot:tap(KEYS.swap, 15)
  local tree = scene().tab.loader.tree
  local effective = tree:getEffectiveStatus(tree.nodesById[modId])
  if effective ~= status then
    bot:fail(modId .. " is " .. effective .. " after pressing " .. status)
  end
  caption(bot, "Mod Management > " .. TYPE.tabName .. ": " .. name .. " is now " .. STATUS_NAMES[status])
  bot:wait(HOLD_FRAMES)
  bot:tap(KEYS.back, 15)
  caption(bot, "Back to the main menu")
  leaveModManagement(bot)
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

local function openSelect(bot, text)
  caption(bot, text)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {KEYS.swap})
  bot:wait(20)
  return collect(scene().uiRoot, TYPE.carousel, {})[1]
end

-- Opens Vs Self select and steps the carousel to the mod, which selects it
local function selectInCarousel(bot, modId)
  local carousel = openSelect(bot, "Opening Vs Self character select to pick " .. displayName(modId))
  menus.moveCursorTo(bot, TYPE.element, KEYS.left)
  bot:tap(KEYS.swap, 15)
  for _ = 1, #carousel.passengers do
    if carousel:getSelectedPassenger().id == modId then
      break
    end
    bot:tap(KEYS.right, 5)
    caption(bot, TYPE.carouselName .. ": " .. displayName(carousel:getSelectedPassenger().id))
    bot:wait(STEP_FRAMES)
  end
  bot:tap(KEYS.swap, 15)
  if TYPE.selected() ~= modId then
    bot:fail("could not select " .. modId .. ", selected is " .. tostring(TYPE.selected()))
  end
  caption(bot, TYPE.carouselName .. ": " .. displayName(modId) .. " is selected")
  bot:wait(HOLD_FRAMES)
  menus.leaveSetup(bot, "CharacterSelectVsSelf", "MainMenu")
end

-- Opens Vs Self select and fails unless the carousel is on the fallback
local function checkOnFallback(bot, modId, status)
  local name = displayName(modId)
  local carousel = openSelect(bot, "Opening Vs Self character select with " .. name .. " " .. STATUS_NAMES[status])
  local selectedId = carousel:getSelectedPassenger().id
  local fallbackId = TYPE.fallback()
  if selectedId ~= fallbackId or TYPE.selected() ~= fallbackId then
    bot:fail(modId .. " is " .. status .. " but the carousel shows " .. selectedId .. " and the selection is " .. TYPE.selected())
  end
  local fallbackText = TYPE.fallbackText .. (fallbackId == consts.RANDOM_STAGE_SPECIAL_VALUE and "" or ", " .. displayName(fallbackId))
  caption(bot, name .. " is " .. STATUS_NAMES[status] .. ": the " .. TYPE.carouselName:lower() .. " " .. fallbackText)
  bot:wait(HOLD_FRAMES * 2)
  menus.leaveSetup(bot, "CharacterSelectVsSelf", "MainMenu")
end

return function(bot)
  TYPE = TYPES[bot:arg("type") or "stages"]
  if not TYPE then
    bot:fail("--type must be stages or panels")
  end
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
  menus.chooseEntry(bot, TYPE.tab, true)
  local modId = pickMod(bot)
  bot:log("picked " .. modId)
  bot:tap(KEYS.back, 15)
  leaveModManagement(bot)

  film.folder = out .. "/" .. TYPE.tab
  os.execute("mkdir -p '" .. film.folder .. "'")
  film.tsv = io.open(film.folder .. "/frames.tsv", "w")
  film.recording = true

  selectInCarousel(bot, modId)
  setStatus(bot, modId, "hidden")
  checkOnFallback(bot, modId, "hidden")
  setStatus(bot, modId, "shown")
  selectInCarousel(bot, modId)
  setStatus(bot, modId, "off")
  checkOnFallback(bot, modId, "off")
  setStatus(bot, modId, "shown")

  film.recording = false
  film.tsv:close()
  bot:quit()
end
