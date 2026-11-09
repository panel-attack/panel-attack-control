--- One-off: how long releasing a scene's animation images and loading them again takes, split into file decode and GPU upload
--- @arg file  the scene file to reload, MainMenu.json (default)
local ROUNDS = 10

local function median(samples)
  local sorted = {}
  for i, v in ipairs(samples) do
    sorted[i] = v
  end
  table.sort(sorted)
  return sorted[math.ceil(#sorted / 2)], sorted[1], sorted[#sorted]
end

local function releaseTextures(node, seen)
  if node.texture and not seen[node.texture] then
    seen[node.texture] = true
    node.texture:release()
  end
  for _, child in ipairs(node.children) do
    releaseTextures(child, seen)
  end
end

local function releaseAll(drawables)
  local seen = {}
  for _, d in ipairs(drawables) do
    releaseTextures(d, seen)
  end
end

local function megabytes()
  return love.graphics.getStats().texturememory / 1024 / 1024
end

return function(bot)
  bot:waitForScene("MainMenu")
  bot:wait(30)
  local AnimationLoader = require("client.src.graphics.AnimationLoader")
  local GraphicsUtil = require("client.src.graphics.graphics_util")
  local Flux = require("client.lib.flux.flux")
  local scene = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  local file = bot:arg("file", "MainMenu.json")
  local scenePath = themes[config.theme].path .. "/scenes/"

  local before = megabytes()
  releaseAll(scene.drawables)
  scene.drawables = {}
  bot:log(string.format("texture memory with the menu's images %.1f MB, after releasing them %.1f MB", before, megabytes()))

  local fileNames = {}
  local originalLoad = GraphicsUtil.privateLoadImage
  GraphicsUtil.privateLoadImage = function(fileName)
    fileNames[#fileNames + 1] = fileName
    return originalLoad(fileName)
  end

  local loads = {}
  local drawables
  for round = 1, ROUNDS do
    local start = love.timer.getTime()
    drawables = AnimationLoader.loadFromFile(scenePath, scenePath .. file, Flux.group())
    loads[round] = (love.timer.getTime() - start) * 1000
    if round < ROUNDS then
      releaseAll(drawables)
    end
    bot:wait(2)
  end
  GraphicsUtil.privateLoadImage = originalLoad
  local imageCount = #fileNames / ROUNDS

  local decodes, uploads = {}, {}
  local unique = {}
  for i = 1, imageCount do
    unique[i] = fileNames[i]
  end
  for round = 1, ROUNDS do
    local decode, upload = 0, 0
    for _, fileName in ipairs(unique) do
      local start = love.timer.getTime()
      local data = love.image.newImageData(fileName)
      local decoded = love.timer.getTime()
      local image = love.graphics.newImage(data)
      decode = decode + (decoded - start)
      upload = upload + (love.timer.getTime() - decoded)
      image:release()
      data:release()
    end
    decodes[round] = decode * 1000
    uploads[round] = upload * 1000
    bot:wait(2)
  end

  local m, lo, hi = median(loads)
  bot:log(string.format("%s reload (%d images): median %.0fms, min %.0fms, max %.0fms", file, imageCount, m, lo, hi))
  m, lo, hi = median(decodes)
  bot:log(string.format("  decode files to pixels: median %.0fms, min %.0fms, max %.0fms", m, lo, hi))
  m, lo, hi = median(uploads)
  bot:log(string.format("  upload pixels to GPU:   median %.0fms, min %.0fms, max %.0fms", m, lo, hi))
  scene.drawables = drawables
  bot:quit()
end
