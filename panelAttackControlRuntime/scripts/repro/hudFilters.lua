--- One-off: start a local two player Vs match, log the filter and size of every match HUD image of the current theme, and photograph the match
--- Logs the canvas scale and theme, then for each HUD image (labels, number atlases, overlay, cards, frame) its filter and pixel size,
--- and photographs the match a few seconds in. Run it at the window size and theme to compare.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

-- long enough for the countdown to finish and both stacks to be running
local SETTLE_FRAMES = 300

local function describe(bot, name, texture)
  if not texture then
    bot:log(name .. ": none")
    return
  end
  bot:log(string.format("%s: %s, %dx%d pixels at dpi scale %g", name, texture:getFilter(), texture:getPixelWidth(),
    texture:getPixelHeight(), texture:getDPIScale()))
end

local function logHudFilters(bot)
  local theme = themes[config.theme]
  local images = theme.images
  bot:log("theme " .. config.theme)
  for index = 1, 2 do
    describe(bot, "level_" .. index .. "P", theme:getLevelLabel(index))
    describe(bot, "level_numbers_" .. index .. "P", theme:getLevelAtlas(index).image)
    describe(bot, "score_" .. index .. "P", theme:getScoreLabel(index))
    describe(bot, "rating_" .. index .. "P", theme:getRatingLabel(index))
    describe(bot, "speed_" .. index .. "P", theme:getSpeedLabel(index))
    describe(bot, "numbers_" .. index .. "P", theme:getNumberPixelFont(index).atlas)
    describe(bot, "frame" .. index .. "P", images.frames and images.frames[index])
  end
  describe(bot, "wins", theme:getWinsLabel())
  describe(bot, "time", images.IMG_time)
  describe(bot, "time_numbers", theme.fontMaps.time and theme.fontMaps.time.atlas)
  describe(bot, "ranked", images.IMG_ranked)
  describe(bot, "casual", images.IMG_casual)
  describe(bot, "background/bg_overlay", images.bg_overlay and images.bg_overlay.image)
  describe(bot, "chain/chain02", images.IMG_cards and images.IMG_cards[true][2])
  describe(bot, "combo/combo04", images.IMG_cards and images.IMG_cards[false][4])
end

return function(bot)
  menus.toMainMenu(bot)
  bot:log("canvas scale " .. GAME.canvasXScale)
  menus.openMainMenuEntry(bot, "mm_2_vs_local", "LocalGameModeSelectionScene")
  menus.chooseEntry(bot, "vs", true)
  bot:waitForScene("CharacterSelect2p", 60)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap, menus.PLAYER_KEYS[2].swap})
  menus.readyPlayers(bot, 2, "GameBase")
  bot:wait(SETTLE_FRAMES)
  menus.checkClockRuns(bot)
  logHudFilters(bot)
  bot:shot("match")
  bot:quit()
end
