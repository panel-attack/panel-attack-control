--- One-off: compare 1x image assets with their 2x originals drawn on the game canvas, and measure texture memory per loading order
--- Draws every @2x image and its 1x sibling the way the loader filters them at the current canvas scale, at several draw scales,
--- and reports how far apart the pixels are. Then reloads every asset with the chosen order, logs texture memory and photographs
--- the main menu, vs self character select and a vs self match.
--- @arg order  new (default): the loader's own order for this canvas scale; old: always 3x, 2x, 1x as before
--- @arg diff   1 (default) to run the per-image comparison, 0 to skip it
--- @arg sameFrame  1 to photograph main menu, character select and a match frozen, under each order in turn
--- @arg generated  file listing the 1x images made from their 2x originals, one path per line
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local GraphicsUtil = require("client.src.graphics.graphics_util")

local DRAW_SCALES = {1, 0.5, 0.75, 1.25, 1.5, 2}
local OFFSETS = {0, 0.5}
local CLOSE_ENOUGH = 2

local function findTwoTimesImages(dir, found)
  for _, name in ipairs(love.filesystem.getDirectoryItems(dir)) do
    local path = dir .. "/" .. name
    local info = love.filesystem.getInfo(path)
    if info.type == "directory" then
      findTwoTimesImages(path, found)
    elseif name:match("@2x%.png$") then
      found[#found + 1] = path
    end
  end
  return found
end

local function filterFor(image, scale)
  if GAME.canvasXScale >= scale then
    image:setFilter("nearest", "nearest")
  else
    image:setFilter("linear", "linear")
  end
end

local function render(image, drawScale, offset, width, height)
  local canvas = love.graphics.newCanvas(width, height, {dpiscale = 1})
  love.graphics.push("all")
  love.graphics.setCanvas(canvas)
  love.graphics.origin()
  love.graphics.clear(0.5, 0.5, 0.5, 1)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(image, 1 + offset, 1 + offset, 0, drawScale, drawScale)
  love.graphics.pop()
  local data = canvas:newImageData()
  canvas:release()
  return data
end

local function compare(a, b)
  local maxDiff, sum, off, pixels = 0, 0, 0, a:getWidth() * a:getHeight()
  for y = 0, a:getHeight() - 1 do
    for x = 0, a:getWidth() - 1 do
      local r1, g1, b1 = a:getPixel(x, y)
      local r2, g2, b2 = b:getPixel(x, y)
      local d = math.max(math.abs(r1 - r2), math.abs(g1 - g2), math.abs(b1 - b2)) * 255
      if d > maxDiff then
        maxDiff = d
      end
      sum = sum + d
      if d > CLOSE_ENOUGH then
        off = off + 1
      end
    end
  end
  return maxDiff, sum, off, pixels
end

local function readGenerated(path)
  local generated = {}
  local file = path and io.open(path, "r")
  if file then
    for line in file:lines() do
      generated[line] = true
    end
    file:close()
  end
  return generated
end

local VARIANTS = {
  {name = "loader filter", oneTimesFilter = nil},
  {name = "1x linear", oneTimesFilter = "linear"},
}

local function diffAll(bot)
  local paths = findTwoTimesImages("client/assets", {})
  local generated = readGenerated(bot:arg("generated"))
  bot:log(string.format("comparing %d @2x images with their 1x siblings at canvas scale %.2f", #paths, GAME.canvasXScale))
  local totals, keys = {}, {}
  local function add(key, maxDiff, sum, off, pixels, path)
    local t = totals[key]
    if not t then
      t = {maxDiff = 0, sum = 0, off = 0, pixels = 0, images = 0, worst = {}}
      totals[key] = t
      keys[#keys + 1] = key
    end
    t.maxDiff = math.max(t.maxDiff, maxDiff)
    t.sum, t.off, t.pixels, t.images = t.sum + sum, t.off + off, t.pixels + pixels, t.images + 1
    t.worst[#t.worst + 1] = {path = path, share = off / pixels, maxDiff = maxDiff}
  end
  for _, path in ipairs(paths) do
    local oneTimesPath = path:gsub("@2x%.png$", ".png")
    local twoTimes = love.graphics.newImage(path)
    local oneTimes = love.graphics.newImage(oneTimesPath)
    local group = generated[oneTimesPath] and "generated" or "shipped 1x"
    if twoTimes:getPixelWidth() % 2 == 1 or twoTimes:getPixelHeight() % 2 == 1 then
      group = "odd-sized 2x"
      bot:log(string.format("odd-sized 2x: %s is %dx%d pixels", path, twoTimes:getPixelWidth(), twoTimes:getPixelHeight()))
    end
    filterFor(twoTimes, 2)
    local w, h = oneTimes:getDimensions()
    for _, variant in ipairs(VARIANTS) do
      if variant.oneTimesFilter then
        oneTimes:setFilter(variant.oneTimesFilter, variant.oneTimesFilter)
      else
        filterFor(oneTimes, 1)
      end
      for _, drawScale in ipairs(DRAW_SCALES) do
        for _, offset in ipairs(OFFSETS) do
          local cw, ch = math.ceil(w * drawScale) + 3, math.ceil(h * drawScale) + 3
          local x = render(twoTimes, drawScale, offset, cw, ch)
          local y = render(oneTimes, drawScale, offset, cw, ch)
          local maxDiff, sum, off, pixels = compare(x, y)
          x:release()
          y:release()
          add(string.format("%-11s | %-13s | scale %.2f offset %.1f", group, variant.name, drawScale, offset), maxDiff, sum, off, pixels, path)
        end
      end
    end
    twoTimes:release()
    oneTimes:release()
    bot:wait(1)
  end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local t = totals[key]
    table.sort(t.worst, function(p, q)
      return p.share > q.share
    end)
    local worst = t.worst[1]
    bot:log(string.format("%s: %3d images, mean diff %.3f/255, %6.3f%% of pixels off by more than %d, max %3d, worst %.1f%% %s", key,
      t.images, t.sum / t.pixels, 100 * t.off / t.pixels, CLOSE_ENOUGH, t.maxDiff, 100 * worst.share, worst.path:match("[^/]+/[^/]+$")))
  end
end

local function useOldOrder()
  GraphicsUtil.imageScalesFor = function()
    return {3, 2, 1}
  end
end

local function logTextureMemory(bot, label)
  collectgarbage("collect")
  collectgarbage("collect")
  bot:wait(2)
  bot:log(string.format("%s texture memory: %.1f MB", label, love.graphics.getStats().texturememory / 1024 / 1024))
end

local function countByScale(value, counts, seen)
  if type(value) == "userdata" and value.typeOf and value:typeOf("Texture") then
    if not seen[value] then
      seen[value] = true
      local key = value:getDPIScale() .. "x " .. value:getFilter()
      counts[key] = (counts[key] or 0) + 1
    end
  elseif type(value) == "table" and not seen[value] then
    seen[value] = true
    for _, child in pairs(value) do
      countByScale(child, counts, seen)
    end
  end
end

local function logSampleScales(bot)
  for label, images in pairs({theme = themes[config.theme].images, character = characters[config.character] and characters[config.character].images}) do
    local counts = {}
    countByScale(images, counts, {})
    for key, count in pairs(counts) do
      bot:log(string.format("%s images at %s: %d", label, key, count))
    end
  end
end

local function topScene()
  return GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
end

-- Photographs the current scene frozen, once per loading order, so the two shots differ only in which images were loaded
local function shootBothOrders(bot, name)
  local scene = topScene()
  local originalUpdate = scene.update
  scene.update = function() end
  local newOrder = GraphicsUtil.imageScalesFor
  bot:wait(5)
  bot:shot(name .. "-new")
  GraphicsUtil.imageScalesFor = function()
    return {3, 2, 1}
  end
  GAME:refreshCanvasAndImagesForNewScale()
  bot:wait(5)
  bot:shot(name .. "-old")
  GraphicsUtil.imageScalesFor = newOrder
  GAME:refreshCanvasAndImagesForNewScale()
  bot:wait(5)
  bot:shot(name .. "-new-again")
  scene.update = originalUpdate
end

local function sameFrame(bot)
  shootBothOrders(bot, "main-menu")
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  bot:wait(60)
  shootBothOrders(bot, "character-select")
  if not menus.readyUp(bot, "CharacterSelectVsSelf") then
    bot:fail("could not ready up: " .. bot:stateSummary())
  end
  bot:waitForScene("VsSelfGame", menus.SCENE_FRAMES)
  bot:wait(240)
  shootBothOrders(bot, "match")
  bot:quit()
end

return function(bot)
  menus.toMainMenu(bot)
  if bot:arg("sameFrame", "0") == "1" then
    sameFrame(bot)
    return
  end
  local w, h = love.graphics.getDimensions()
  bot:log(string.format("window %dx%d pixels, canvas scale %.2f", w, h, GAME.canvasXScale))
  if bot:arg("diff", "1") == "1" then
    diffAll(bot)
  end

  local order = bot:arg("order", "new")
  if order == "old" then
    useOldOrder()
  end
  bot:log("loading order " .. order .. ": " .. (GraphicsUtil.imageScalesFor and table.concat(GraphicsUtil.imageScalesFor(GAME.canvasXScale), ",") or "3,2,1 (HEAD loader)"))
  logTextureMemory(bot, "before reload")
  GAME:refreshCanvasAndImagesForNewScale()
  logTextureMemory(bot, "after reload with order " .. order)
  logSampleScales(bot)

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  bot:wait(60)
  bot:shot("character-select-" .. order)
  if not menus.readyUp(bot, "CharacterSelectVsSelf") then
    bot:fail("could not ready up: " .. bot:stateSummary())
  end
  bot:waitForScene("VsSelfGame", menus.SCENE_FRAMES)
  bot:wait(240)
  bot:shot("match-" .. order)
  logTextureMemory(bot, "in match with order " .. order)
  bot:quit()
end
