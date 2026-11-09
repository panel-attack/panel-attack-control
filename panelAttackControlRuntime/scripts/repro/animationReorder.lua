--- One-off: how many draw calls a load-time reorder of an animation scene saves when it only moves draws past ones they never overlap
local AnimationLoader = require("client.src.graphics.AnimationLoader")
local Flux = require("client.lib.flux.flux")

local ROUNDS = 15
local ITERATIONS = 50
local SAMPLE_SECONDS = 60
local SAMPLE_STEP = 0.25

-- Walks the nested drawables the way drawNode does and writes each textured node's world transform into out, reusing its Transform
local function flattenInto(node, parentTransform, out, count)
  local px, py = AnimationLoader.anchorOffset(node, node.pivot)
  local wx, wy, wrot, xScale, yScale = AnimationLoader.objectTransform(node)
  local transform = node.worldTransform
  if not transform then
    transform = love.math.newTransform()
    node.worldTransform = transform
  end
  transform:reset():apply(parentTransform)
  transform:translate(wx, wy):translate(px, py):rotate(wrot):scale(xScale, yScale):translate(-px, -py)
  if node.texture then
    count = count + 1
    out[count] = node
  end
  for _, child in ipairs(node.children) do
    count = flattenInto(child, transform, out, count)
  end
  return count
end

local IDENTITY = love.math.newTransform()

local function flattenScene(drawables, out)
  local count = 0
  for _, d in ipairs(drawables) do
    count = flattenInto(d, IDENTITY, out, count)
  end
  return count
end

local function drawNodes(order)
  for _, d in ipairs(order) do
    local usesBlend = d.blendMode ~= "alpha" or d.alphaMode ~= "alphamultiply"
    if usesBlend then
      love.graphics.setBlendMode(d.blendMode, d.alphaMode)
    end
    love.graphics.setColor(d.tint[1], d.tint[2], d.tint[3], d.alpha)
    if d.quad then
      love.graphics.draw(d.texture, d.quad, d.worldTransform)
    else
      love.graphics.draw(d.texture, d.worldTransform)
    end
    if usesBlend then
      love.graphics.setBlendMode("alpha", "alphamultiply")
    end
  end
end

local function setStencilRecursively(node, value, stats)
  if node.originalStencil == nil then
    node.originalStencil = node.stencil
    if node.stencil then
      stats.stencils = stats.stencils + 1
    end
  end
  node.stencil = value and node.originalStencil or false
  for _, child in ipairs(node.children) do
    setStencilRecursively(child, value, stats)
  end
end

-- Grows each node's bounds to cover where its texture is drawn this frame
local function growBounds(nodes, count, bounds)
  for i = 1, count do
    local d = nodes[i]
    local b = bounds[d]
    if not b then
      b = {math.huge, math.huge, -math.huge, -math.huge}
      bounds[d] = b
    end
    for _, corner in ipairs({{0, 0}, {d.width, 0}, {0, d.height}, {d.width, d.height}}) do
      local x, y = d.worldTransform:transformPoint(corner[1], corner[2])
      b[1], b[2] = math.min(b[1], x), math.min(b[2], y)
      b[3], b[4] = math.max(b[3], x), math.max(b[4], y)
    end
  end
end

local function overlaps(a, b)
  return a[1] < b[3] and b[1] < a[3] and a[2] < b[4] and b[2] < a[4]
end

local function batchKey(d)
  return tostring(d.texture) .. d.blendMode .. d.alphaMode
end

-- Puts each draw in the last batch sharing its texture and blend state, as long as no draw it overlaps is in a later batch
local function reorder(nodes, count, bounds)
  local batches = {}
  local batchOf = {}
  local lastBatchByKey = {}
  for i = 1, count do
    local d = nodes[i]
    local mustFollow = 0
    for j = 1, i - 1 do
      local other = nodes[j]
      if batchOf[other] > mustFollow and overlaps(bounds[d], bounds[other]) then
        mustFollow = batchOf[other]
      end
    end
    local key = batchKey(d)
    local target = lastBatchByKey[key]
    if not target or target < mustFollow then
      target = #batches + 1
      batches[target] = {}
      lastBatchByKey[key] = target
    end
    local batch = batches[target]
    batch[#batch + 1] = d
    batchOf[d] = target
  end
  local order = {}
  for _, batch in ipairs(batches) do
    for _, d in ipairs(batch) do
      order[#order + 1] = d
    end
  end
  return order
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
  love.graphics.clear(0, 0, 0, 0)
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
      local stats = {stencils = 0}
      for _, d in ipairs(drawables) do
        setStencilRecursively(d, true, stats)
      end
      local nodes = {}

      local loadStart = love.timer.getTime()
      local bounds = {}
      local count
      for _ = 0, SAMPLE_SECONDS / SAMPLE_STEP do
        count = flattenScene(drawables, nodes)
        growBounds(nodes, count, bounds)
        tweens:update(SAMPLE_STEP)
      end
      local sampleMs = (love.timer.getTime() - loadStart) * 1000
      local reorderStart = love.timer.getTime()
      local order = reorder(nodes, count, bounds)
      local reorderMs = (love.timer.getTime() - reorderStart) * 1000

      local firstSeen = {}
      local sorted = {}
      for i = 1, count do
        sorted[i] = nodes[i]
        firstSeen[batchKey(nodes[i])] = firstSeen[batchKey(nodes[i])] or i
      end
      local position = {}
      for i = 1, count do
        position[nodes[i]] = i
      end
      table.sort(sorted, function(a, b)
        local ka, kb = firstSeen[batchKey(a)], firstSeen[batchKey(b)]
        if ka ~= kb then
          return ka < kb
        end
        return position[a] < position[b]
      end)

      local function nestedPass()
        AnimationLoader.drawDrawables(drawables)
      end
      local function flatPass()
        flattenScene(drawables, nodes)
        drawNodes(nodes)
      end
      local function reorderedPass()
        flattenScene(drawables, nodes)
        drawNodes(order)
      end

      local asDrawnCalls, asDrawnMs = measure(bot, canvas, nestedPass)
      for _, d in ipairs(drawables) do
        setStencilRecursively(d, false, stats)
      end
      local plainCalls, plainMs = measure(bot, canvas, nestedPass)
      local flatCalls, flatMs = measure(bot, canvas, flatPass)
      local reorderedCalls, reorderedMs = measure(bot, canvas, reorderedPass)
      local sortedCalls, sortedMs = measure(bot, canvas, function()
        flattenScene(drawables, nodes)
        drawNodes(sorted)
      end)

      local nestedCanvas = love.graphics.newCanvas(width, height)
      local reorderedCanvas = love.graphics.newCanvas(width, height)
      local largest = 0
      for _ = 1, 8 do
        tweens:update(1.7)
        renderInto(nestedCanvas, nestedPass)
        renderInto(reorderedCanvas, reorderedPass)
        largest = math.max(largest, largestDifference(nestedCanvas, reorderedCanvas))
      end
      for _, d in ipairs(drawables) do
        setStencilRecursively(d, true, stats)
      end

      bot:log(string.format("%s: %d textured nodes, %d stencil nodes", file, count, stats.stencils))
      bot:log(string.format("  as the scene draws it (nested, stencils on): %d draw calls, %.3fms CPU per frame", asDrawnCalls, asDrawnMs))
      bot:log(string.format("  nested, stencils off: %d draw calls, %.3fms CPU per frame", plainCalls, plainMs))
      bot:log(string.format("  flat, same order, transforms every frame: %d draw calls, %.3fms CPU per frame", flatCalls, flatMs))
      bot:log(string.format("  flat, reordered at load, transforms every frame: %d draw calls, %.3fms CPU per frame", reorderedCalls, reorderedMs))
      bot:log(string.format("  flat, sorted by texture ignoring overlap (changes the picture), transforms every frame: %d draw calls, %.3fms CPU per frame", sortedCalls, sortedMs))
      bot:log(string.format("  load-time cost: %.1fms sampling %ds of animation, %.1fms reordering", sampleMs, SAMPLE_SECONDS, reorderMs))
      bot:log(string.format("  largest pixel difference reordered vs nested over 8 frames: %d of 255", largest))
    end
  end
  bot:quit()
end
