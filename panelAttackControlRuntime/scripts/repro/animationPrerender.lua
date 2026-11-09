--- One-off: how much of an animation scene never moves, and what drawing each run of unmoving draws from a canvas made once saves
local AnimationLoader = require("client.src.graphics.AnimationLoader")
local Flux = require("client.lib.flux.flux")

local ROUNDS = 15
local ITERATIONS = 50

-- Marks each node moving when it or an ancestor has tracks or scrolls, and whether anything under it moves
local function markMoving(node, parentMoving)
  node.moving = parentMoving or #node.animationTracks > 0 or node.quad ~= nil
  node.movingInside = node.moving
  for _, child in ipairs(node.children) do
    if markMoving(child, node.moving) then
      node.movingInside = true
    end
  end
  return node.movingInside
end

-- Writes the node's world transform, skipping subtrees that don't move once they have one
local function updateTransforms(node, parentTransform, force)
  if node.worldTransform and not node.movingInside and not force then
    return
  end
  local px, py = AnimationLoader.anchorOffset(node, node.pivot)
  local wx, wy, wrot, xScale, yScale = AnimationLoader.objectTransform(node)
  node.worldTransform = node.worldTransform or love.math.newTransform()
  node.worldTransform:reset():apply(parentTransform)
  node.worldTransform:translate(wx, wy):translate(px, py):rotate(wrot):scale(xScale, yScale):translate(-px, -py)
  for _, child in ipairs(node.children) do
    updateTransforms(child, node.worldTransform, force)
  end
end

local IDENTITY = love.math.newTransform()

local function collect(node, out)
  if node.texture then
    out[#out + 1] = node
  end
  for _, child in ipairs(node.children) do
    collect(child, out)
  end
end

local function drawNode(d)
  local usesBlend = d.blendMode ~= "alpha" or d.alphaMode ~= "alphamultiply"
  if usesBlend then
    love.graphics.setBlendMode(d.blendMode, d.alphaMode)
  end
  love.graphics.setColor(d.tint[1], d.tint[2], d.tint[3], d.alpha)
  if d.quad then
    d.quad:setViewport(d.scrollX, d.scrollY, d.width, d.height)
    love.graphics.draw(d.texture, d.quad, d.worldTransform)
  else
    love.graphics.draw(d.texture, d.worldTransform)
  end
  if usesBlend then
    love.graphics.setBlendMode("alpha", "alphamultiply")
  end
end

-- Only plain alpha blending composes the same drawn into a transparent canvas first, so other blend modes and stencils draw live
local function bakeable(d)
  return not d.moving and not d.stencil and d.blendMode == "alpha" and d.alphaMode == "alphamultiply"
end

-- Splits the draw order into runs of bakeable draws, each drawn once into a canvas, and the draws between them
local function buildSegments(nodes, width, height)
  local segments = {}
  local run
  for _, d in ipairs(nodes) do
    if bakeable(d) then
      if not run then
        run = {nodes = {}}
        segments[#segments + 1] = run
      end
      run.nodes[#run.nodes + 1] = d
    else
      run = nil
      segments[#segments + 1] = {node = d}
    end
  end
  local canvases, baked, bytes = 0, 0, 0
  for _, segment in ipairs(segments) do
    if segment.nodes then
      local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
      for _, d in ipairs(segment.nodes) do
        for _, corner in ipairs({{0, 0}, {d.width, 0}, {0, d.height}, {d.width, d.height}}) do
          local x, y = d.worldTransform:transformPoint(corner[1], corner[2])
          x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
        end
      end
      x0, y0 = math.max(0, math.floor(x0)), math.max(0, math.floor(y0))
      x1, y1 = math.min(width, math.ceil(x1)), math.min(height, math.ceil(y1))
      local canvas = love.graphics.newCanvas(x1 - x0, y1 - y0)
      love.graphics.push("all")
      love.graphics.setCanvas(canvas)
      love.graphics.clear(0, 0, 0, 0)
      love.graphics.setBlendMode("alpha", "alphamultiply")
      love.graphics.translate(-x0, -y0)
      for _, d in ipairs(segment.nodes) do
        drawNode(d)
      end
      love.graphics.pop()
      segment.image = love.graphics.newImage(canvas:newImageData())
      canvas:release()
      segment.x, segment.y = x0, y0
      canvases = canvases + 1
      baked = baked + #segment.nodes
      bytes = bytes + (x1 - x0) * (y1 - y0) * 4
    end
  end
  return segments, canvases, baked, bytes
end

local function drawSegments(drawables, segments)
  love.graphics.push("all")
  for _, d in ipairs(drawables) do
    updateTransforms(d, IDENTITY)
  end
  for _, segment in ipairs(segments) do
    if segment.image then
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.setBlendMode("alpha", "premultiplied")
      love.graphics.draw(segment.image, segment.x, segment.y)
      love.graphics.setBlendMode("alpha", "alphamultiply")
    else
      drawNode(segment.node)
    end
  end
  love.graphics.pop()
end

local function measure(bot, canvas, drawPass)
  local calls
  local times = {}
  for round = 1, ROUNDS do
    love.graphics.push("all")
    love.graphics.setCanvas({canvas, stencil = true})
    love.graphics.clear()
    love.graphics.flushBatch()
    local before = love.graphics.getStats().drawcalls
    drawPass()
    love.graphics.flushBatch()
    calls = love.graphics.getStats().drawcalls - before
    local start = love.timer.getTime()
    for _ = 1, ITERATIONS do
      drawPass()
    end
    love.graphics.flushBatch()
    times[round] = (love.timer.getTime() - start) * 1000 / ITERATIONS
    love.graphics.pop()
    bot:wait(2)
  end
  table.sort(times)
  return calls, times[math.ceil(ROUNDS / 2)]
end

-- The largest difference of any channel between two canvases, 0 to 255
local function largestDifference(a, b)
  local imageA, imageB = a:newImageData(), b:newImageData()
  local largest = 0
  for y = 0, imageA:getHeight() - 1 do
    for x = 0, imageA:getWidth() - 1 do
      local r1, g1, b1, a1 = imageA:getPixel(x, y)
      local r2, g2, b2, a2 = imageB:getPixel(x, y)
      largest = math.max(largest, math.abs(r1 - r2), math.abs(g1 - g2), math.abs(b1 - b2), math.abs(a1 - a2))
    end
  end
  return math.floor(largest * 255 + 0.5)
end

local function renderInto(canvas, drawPass)
  love.graphics.push("all")
  love.graphics.setCanvas({canvas, stencil = true})
  love.graphics.clear(0, 0, 0, 1)
  drawPass()
  love.graphics.pop()
end

return function(bot)
  local width, height = love.graphics.getDimensions()
  local canvas = love.graphics.newCanvas(width, height)
  local themeFolder = themes[config.theme].path .. "/"
  for _, file in ipairs({"TitleScreen.json", "MainMenu.json"}) do
    local filePath = themeFolder .. "scenes/" .. file
    if love.filesystem.getInfo(filePath) then
      local tweens = Flux.group()
      local drawables = AnimationLoader.loadFromFile(themeFolder, filePath, tweens)
      local nodes = {}
      for _, d in ipairs(drawables) do
        markMoving(d, false)
        collect(d, nodes)
        updateTransforms(d, IDENTITY, true)
      end
      local moving = 0
      for _, d in ipairs(nodes) do
        if d.moving then
          moving = moving + 1
        end
      end

      local bakeStart = love.timer.getTime()
      local segments, canvases, baked, bytes = buildSegments(nodes, width, height)
      local bakeMs = (love.timer.getTime() - bakeStart) * 1000

      local function nestedPass()
        AnimationLoader.drawDrawables(drawables)
      end
      local function prerenderedPass()
        drawSegments(drawables, segments)
      end

      local nestedCalls, nestedMs = measure(bot, canvas, nestedPass)
      local prerenderedCalls, prerenderedMs = measure(bot, canvas, prerenderedPass)

      local nestedCanvas = love.graphics.newCanvas(width, height)
      local prerenderedCanvas = love.graphics.newCanvas(width, height)
      local largest = 0
      for _ = 1, 8 do
        tweens:update(1.7)
        renderInto(nestedCanvas, nestedPass)
        renderInto(prerenderedCanvas, prerenderedPass)
        largest = math.max(largest, largestDifference(nestedCanvas, prerenderedCanvas))
      end

      bot:log(string.format("%s: %d textured nodes, %d move, %d prerendered into %d images cropped to their bounds (%.1f MB, a full screen is %.1f MB), %.1fms to prerender",
        file, #nodes, moving, baked, canvases, bytes / 1024 / 1024, width * height * 4 / 1024 / 1024, bakeMs))
      bot:log(string.format("  as the scene draws it: %d draw calls, %.3fms CPU per frame", nestedCalls, nestedMs))
      bot:log(string.format("  unmoving runs from prerendered images: %d draw calls, %.3fms CPU per frame", prerenderedCalls, prerenderedMs))
      bot:log(string.format("  largest pixel difference prerendered vs nested over 8 frames: %d of 255", largest))
    end
  end
  bot:quit()
end
