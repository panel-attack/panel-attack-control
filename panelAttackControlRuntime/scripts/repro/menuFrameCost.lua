--- One-off: per-frame CPU cost, draw calls and texture memory of the main menu, plus how long the animation scenes take to load
--- @arg scene  MainMenu (default) or TitleScreen
local FRAMES = 600

local function percentile(sorted, p)
  return sorted[math.max(1, math.ceil(#sorted * p))]
end

local function summary(samples)
  local sorted = {}
  local total = 0
  for i, v in ipairs(samples) do
    sorted[i] = v
    total = total + v
  end
  table.sort(sorted)
  return string.format("mean %.3fms p50 %.3fms p95 %.3fms max %.3fms", total / #sorted, percentile(sorted, 0.5), percentile(sorted, 0.95), sorted[#sorted])
end

-- Times the scene's update and draw for FRAMES frames and counts the draw calls its draw makes
local function measureScene(bot, scene)
  local updates, draws, calls = {}, {}, {}
  local originalUpdate, originalDraw = scene.update, scene.draw
  scene.update = function(self, dt)
    local start = love.timer.getTime()
    originalUpdate(self, dt)
    updates[#updates + 1] = (love.timer.getTime() - start) * 1000
  end
  scene.draw = function(self)
    love.graphics.flushBatch()
    local before = love.graphics.getStats().drawcalls
    local start = love.timer.getTime()
    originalDraw(self)
    love.graphics.flushBatch()
    draws[#draws + 1] = (love.timer.getTime() - start) * 1000
    calls[#calls + 1] = love.graphics.getStats().drawcalls - before
  end
  bot:wait(FRAMES)
  scene.update, scene.draw = nil, nil
  return updates, draws, calls
end

-- Adds each textured node's on-screen area, in canvas pixels, and each distinct image's memory
local function walk(AnimationLoader, node, parentTransform, totals)
  local px, py = AnimationLoader.anchorOffset(node, node.pivot)
  local wx, wy, wrot, xScale, yScale = AnimationLoader.objectTransform(node)
  local transform = parentTransform:clone()
  transform:translate(wx, wy):translate(px, py):rotate(wrot):scale(xScale, yScale):translate(-px, -py)
  if node.texture then
    local m11, m12, _, _, m21, m22 = transform:getMatrix()
    totals.area = totals.area + node.width * node.height * math.abs(m11 * m22 - m12 * m21)
    totals.nodes = totals.nodes + 1
    if not totals.seen[node.texture] then
      totals.seen[node.texture] = true
      totals.images = totals.images + 1
      totals.bytes = totals.bytes + node.texture:getPixelWidth() * node.texture:getPixelHeight() * 4
    end
  end
  for _, child in ipairs(node.children) do
    walk(AnimationLoader, child, transform, totals)
  end
end

return function(bot)
  bot:waitForScene("MainMenu")
  local name = bot:arg("scene", "MainMenu")
  if name == "TitleScreen" then
    local TitleScreen = require("client.src.scenes.TitleScreen")
    local start = love.timer.getTime()
    local title = TitleScreen()
    bot:log(string.format("TitleScreen construct: %.1fms", (love.timer.getTime() - start) * 1000))
    GAME.navigationStack:push(title)
    bot:waitForScene("TitleScreen")
  end
  bot:wait(60)
  local scene = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  local updates, draws, calls = measureScene(bot, scene)
  table.sort(calls)
  bot:log(name .. " update: " .. summary(updates))
  bot:log(name .. " draw:   " .. summary(draws))
  bot:log(string.format(name .. " draw calls per frame: %d to %d", calls[1], calls[#calls]))
  collectgarbage("collect")
  collectgarbage("collect")
  bot:wait(2)
  bot:log(string.format("texture memory after GC: %.1f MB", love.graphics.getStats().texturememory / 1024 / 1024))
  if scene.tweens then
    local count = 0
    for _ in ipairs(scene.tweens) do
      count = count + 1
    end
    bot:log(name .. " running tweens: " .. count)
  end
  if scene.sceneAnimation then
    local count = 0
    for _ in ipairs(scene.sceneAnimation.tweens) do
      count = count + 1
    end
    bot:log(name .. " scene animation running tweens: " .. count)
  end

  local found, AnimationLoader = pcall(require, "client.src.graphics.AnimationLoader")
  if found then
    local Flux = require("client.lib.flux.flux")
    local themeFolder = themes[config.theme].path .. "/"
    for _, file in ipairs({"MainMenu.json", "MainMenuDay.json"}) do
      local start = love.timer.getTime()
      local drawables = AnimationLoader.loadFromFile(themeFolder, themeFolder .. "scenes/" .. file, Flux.group())
      local ms = (love.timer.getTime() - start) * 1000
      local totals = {area = 0, nodes = 0, images = 0, bytes = 0, seen = {}}
      for _, d in ipairs(drawables) do
        walk(AnimationLoader, d, love.math.newTransform(), totals)
      end
      bot:log(string.format("%s load: %.1fms | %d textured nodes, %d images, %.1f MB of images | overdraw %.1f screens a frame", file, ms,
        totals.nodes, totals.images, totals.bytes / 1024 / 1024, totals.area / (1280 * 720)))
    end
  end
  bot:quit()
end
