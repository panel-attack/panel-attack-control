--- One-off: draw calls and CPU time of the animation scenes drawn nested, flattened in the same order, and flattened sorted by texture
local AnimationLoader = require("client.src.graphics.AnimationLoader")
local Flux = require("client.lib.flux.flux")

local ITERATIONS = 50
local COPIES = {1, 10}

-- Walks the nested drawables the way drawNode does and records each textured node's world transform in draw order
local function flatten(node, parentTransform, out)
  local px, py = AnimationLoader.anchorOffset(node, node.pivot)
  local wx, wy, wrot, xScale, yScale = AnimationLoader.objectTransform(node)
  local transform = parentTransform:clone()
  transform:translate(wx, wy):translate(px, py):rotate(wrot):scale(xScale, yScale):translate(-px, -py)
  if node.texture then
    out[#out + 1] = {node = node, transform = transform}
  end
  for _, child in ipairs(node.children) do
    flatten(child, transform, out)
  end
end

local function drawFlat(list)
  for _, item in ipairs(list) do
    local d = item.node
    local usesBlend = d.blendMode ~= "alpha" or d.alphaMode ~= "alphamultiply"
    if usesBlend then
      love.graphics.setBlendMode(d.blendMode, d.alphaMode)
    end
    love.graphics.setColor(d.tint[1], d.tint[2], d.tint[3], d.alpha)
    if d.quad then
      love.graphics.draw(d.texture, d.quad, item.transform)
    else
      love.graphics.draw(d.texture, item.transform)
    end
    if usesBlend then
      love.graphics.setBlendMode("alpha", "alphamultiply")
    end
  end
end

local function setStencilRecursively(node, value)
  node.stencil = value and node.originalStencil or false
  for _, child in ipairs(node.children) do
    setStencilRecursively(child, value)
  end
end

local function rememberStencil(node)
  node.originalStencil = node.stencil
  for _, child in ipairs(node.children) do
    rememberStencil(child)
  end
end

-- Draws one variant ITERATIONS times into the canvas and returns draw calls of one pass and ms per pass
local ROUNDS = 15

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

local function textureCount(list)
  local seen, count = {}, 0
  for _, item in ipairs(list) do
    if not seen[item.node.texture] then
      seen[item.node.texture] = true
      count = count + 1
    end
  end
  return count
end

return function(bot)
  local canvas = love.graphics.newCanvas(1280, 720)
  local themeFolder = themes[config.theme].path .. "/"
  for _, file in ipairs({"TitleScreen.json"}) do
    local drawables = AnimationLoader.loadFromFile(themeFolder, themeFolder .. "scenes/" .. file, Flux.group())
    for _, d in ipairs(drawables) do
      rememberStencil(d)
    end

    for _, copies in ipairs(COPIES) do
      local offsets = {}
      for i = 1, copies do
        offsets[i] = {(i % 10) * 7, math.floor(i / 10) * 7}
      end

      local flat = {}
      for _, offset in ipairs(offsets) do
        for _, d in ipairs(drawables) do
          flatten(d, love.math.newTransform(offset[1], offset[2]), flat)
        end
      end
      local sorted = {}
      for i, item in ipairs(flat) do
        sorted[i] = item
        item.order = i
      end
      local ids = {}
      for _, item in ipairs(flat) do
        if not ids[item.node.texture] then
          ids[item.node.texture] = item.order
        end
      end
      table.sort(sorted, function(a, b)
        local ta, tb = ids[a.node.texture], ids[b.node.texture]
        if ta ~= tb then
          return ta < tb
        end
        return a.order < b.order
      end)

      local function nestedPass()
        for _, offset in ipairs(offsets) do
          love.graphics.push()
          love.graphics.translate(offset[1], offset[2])
          if AnimationLoader.drawDrawables then
            AnimationLoader.drawDrawables(drawables)
          else
            for _, d in ipairs(drawables) do
              AnimationLoader.drawNode(d)
            end
          end
          love.graphics.pop()
        end
      end

      for _, d in ipairs(drawables) do
        setStencilRecursively(d, true)
      end
      local nestedCalls, nestedMs = measure(bot, canvas, nestedPass)
      for _, d in ipairs(drawables) do
        setStencilRecursively(d, false)
      end
      local plainCalls, plainMs = measure(bot, canvas, nestedPass)
      local flatCalls, flatMs = measure(bot, canvas, function() drawFlat(flat) end)
      local sortedCalls, sortedMs = measure(bot, canvas, function() drawFlat(sorted) end)
      for _, d in ipairs(drawables) do
        setStencilRecursively(d, true)
      end

      bot:log(string.format(
        "%s x%d: %d textured nodes, %d textures | as the scene draws it %d calls %.3fms | nested, no stencil %d calls %.3fms | flat same order, no stencil %d calls %.3fms | flat sorted by texture, no stencil %d calls %.3fms",
        file, copies, #flat, textureCount(flat), nestedCalls, nestedMs, plainCalls, plainMs, flatCalls, flatMs, sortedCalls, sortedMs))
      bot:wait(1)
    end
  end
  bot:quit()
end
