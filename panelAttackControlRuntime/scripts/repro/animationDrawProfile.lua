--- One-off: where a stage animation's per frame time goes, by drawing it with one more piece of drawNode's work at a time
--- Loads the stage's background.json and times, each as the median of rounds of repeated passes at 2560x1440: walking the
--- nodes, adding the transform calls, the colour, the draw, the batch flush, and the GPU finishing the frame, plus a draw from
--- transforms worked out once for parts that never move, and the tween update.
--- @required stage  the stage folder, relative to the game's root, such as client/assets/default_data/stages/Esme Terrace
local SceneAnimation = require("client.src.graphics.SceneAnimation")
local AnimationLoader = require("client.src.graphics.AnimationLoader")

local ROUNDS = 15
local ITERATIONS = 40
local WIDTH, HEIGHT = 2560, 1440

local anchorOffset = AnimationLoader.anchorOffset
local objectTransform = AnimationLoader.objectTransform

local function walk(d)
  local px, py = anchorOffset(d, d.pivot)
  local wx, wy, wrot, xScale, yScale = objectTransform(d)
  local _ = px + py + wx + wy + wrot + xScale + yScale
  for _, child in ipairs(d.children) do
    walk(child)
  end
end

local function transforms(d)
  love.graphics.push()
  local px, py = anchorOffset(d, d.pivot)
  local wx, wy, wrot, xScale, yScale = objectTransform(d)
  love.graphics.translate(wx, wy)
  love.graphics.translate(px, py)
  love.graphics.rotate(wrot)
  love.graphics.scale(xScale, yScale)
  love.graphics.translate(-px, -py)
  for _, child in ipairs(d.children) do
    transforms(child)
  end
  love.graphics.pop()
end

local function transformsAndColour(d)
  love.graphics.push()
  local px, py = anchorOffset(d, d.pivot)
  local wx, wy, wrot, xScale, yScale = objectTransform(d)
  love.graphics.translate(wx, wy)
  love.graphics.translate(px, py)
  love.graphics.rotate(wrot)
  love.graphics.scale(xScale, yScale)
  love.graphics.translate(-px, -py)
  if d.texture then
    love.graphics.setColor(d.tint[1], d.tint[2], d.tint[3], d.alpha)
  end
  for _, child in ipairs(d.children) do
    transformsAndColour(child)
  end
  love.graphics.pop()
end

-- Marks each node moving when it or an ancestor has tracks, and whether anything under it moves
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

-- Keeps each node's world transform, working it out again only where something under the node moves
local function updateWorld(node, parent, force)
  if node.world and not node.movingInside and not force then
    return
  end
  local px, py = anchorOffset(node, node.pivot)
  local wx, wy, wrot, xScale, yScale = objectTransform(node)
  node.world = node.world or love.math.newTransform()
  node.world:reset():apply(parent)
  node.world:translate(wx, wy):translate(px, py):rotate(wrot):scale(xScale, yScale):translate(-px, -py)
  for _, child in ipairs(node.children) do
    updateWorld(child, node.world, force)
  end
end

local function drawFromWorld(node)
  if node.texture then
    love.graphics.setColor(node.tint[1], node.tint[2], node.tint[3], node.alpha)
    if node.atlasQuad then
      love.graphics.draw(node.texture, node.atlasQuad, node.world)
    else
      love.graphics.draw(node.texture, node.world)
    end
  end
  for _, child in ipairs(node.children) do
    drawFromWorld(child)
  end
end

local function count(node, stats, scale)
  stats.nodes = stats.nodes + 1
  scale = scale * math.abs(node.xScale * node.yScale)
  if node.texture then
    stats.textured = stats.textured + 1
    stats.area = stats.area + node.width * node.height * scale
    if #node.animationTracks > 0 then
      stats.tracked = stats.tracked + 1
    end
  elseif #node.animationTracks > 0 then
    stats.tracked = stats.tracked + 1
  end
  if node.moving then
    stats.moving = stats.moving + 1
  end
  for _, child in ipairs(node.children) do
    count(child, stats, scale)
  end
end

-- Counts the image drawing parts drawn before the first part that moves or blends differently, and the screens they cover
local function leadingStill(node, run, scale)
  scale = scale * math.abs(node.xScale * node.yScale)
  if node.texture and not run.ended then
    if node.moving or node.quad or node.stencil or node.blendMode ~= "alpha" or node.alphaMode ~= "alphamultiply" then
      run.ended = node.id or "?"
    else
      run.count = run.count + 1
      run.area = run.area + node.width * node.height * scale
    end
  end
  for _, child in ipairs(node.children) do
    leadingStill(child, run, scale)
  end
end

-- Splits the image drawing parts, in draw order, into runs of still ones and the moving ones between them, giving each still
-- run its bounds on the 1280x720 canvas
local function stillRuns(node, runs, state)
  if node.texture then
    local still = not (node.moving or node.quad or node.stencil or node.blendMode ~= "alpha" or node.alphaMode ~= "alphamultiply")
    if still then
      if not state.run then
        state.run = {count = 0, x0 = math.huge, y0 = math.huge, x1 = -math.huge, y1 = -math.huge}
        runs[#runs + 1] = state.run
      end
      local run = state.run
      run.count = run.count + 1
      for _, corner in ipairs({{0, 0}, {node.width, 0}, {0, node.height}, {node.width, node.height}}) do
        local x, y = node.world:transformPoint(corner[1], corner[2])
        run.x0, run.y0, run.x1, run.y1 = math.min(run.x0, x), math.min(run.y0, y), math.max(run.x1, x), math.max(run.y1, y)
      end
    else
      state.run = nil
      state.moving = state.moving + 1
    end
  end
  for _, child in ipairs(node.children) do
    stillRuns(child, runs, state)
  end
end

-- Reads one pixel back, which waits for the GPU to finish everything drawn into the canvas so far
local function readOnePixel(canvas)
  local active = love.graphics.getCanvas()
  love.graphics.setCanvas()
  if love.graphics.readbackTexture then
    love.graphics.readbackTexture(canvas, 1, 1, 0, 0, 1, 1)
  else
    canvas:newImageData(1, 1, 0, 0, 1, 1)
  end
  love.graphics.setCanvas(active)
end

return function(bot)
  bot:waitForScene("MainMenu")
  local animation = SceneAnimation("background.json", bot:arg("stage"))
  local drawables = animation.drawables
  local IDENTITY = love.math.newTransform()
  local stats = {nodes = 0, textured = 0, tracked = 0, moving = 0, area = 0}
  for _, d in ipairs(drawables) do
    markMoving(d, false)
    updateWorld(d, IDENTITY, true)
    count(d, stats, 1)
  end
  bot:log(string.format("%d nodes, %d draw an image, %d have tracks, %d move with an ancestor's track; images cover %.1f screens of 1280x720",
    stats.nodes, stats.textured, stats.tracked, stats.moving, stats.area / (1280 * 720)))
  local run = {count = 0, area = 0}
  for _, d in ipairs(drawables) do
    leadingStill(d, run, 1)
  end
  bot:log(string.format("before the first moving part (%s): %d image parts covering %.1f screens", tostring(run.ended), run.count,
    run.area / (1280 * 720)))
  local runs, state = {}, {moving = 0}
  for _, d in ipairs(drawables) do
    stillRuns(d, runs, state)
  end
  local sizes = {}
  local bakedParts, screens = 0, 0
  for _, r in ipairs(runs) do
    local w = math.max(0, math.min(1280, r.x1) - math.max(0, r.x0))
    local h = math.max(0, math.min(720, r.y1) - math.max(0, r.y0))
    if r.count >= 2 then
      bakedParts = bakedParts + r.count
      screens = screens + w * h / (1280 * 720)
    end
    sizes[#sizes + 1] = string.format("%d parts %.2f", r.count, w * h / (1280 * 720))
  end
  bot:log(string.format("%d still runs between %d moving image parts; runs of 2 or more hold %d parts in images covering %.1f screens",
    #runs, state.moving, bakedParts, screens))
  bot:log("runs (parts, screens): " .. table.concat(sizes, "; "))

  local canvas = love.graphics.newCanvas(WIDTH, HEIGHT, {dpiscale = 1})
  local function scene(pass)
    return function()
      love.graphics.push("all")
      love.graphics.scale(WIDTH / 1280, HEIGHT / 720)
      for _, d in ipairs(drawables) do
        pass(d)
      end
      love.graphics.pop()
    end
  end

  local passes = {
    {"walk the nodes, no LÖVE calls", scene(walk)},
    {"+ push, translate, rotate, scale, pop", scene(transforms)},
    {"+ setColor", scene(transformsAndColour)},
    {"+ draw (drawDrawables as shipped)", function()
      love.graphics.push("all")
      love.graphics.scale(WIDTH / 1280, HEIGHT / 720)
      AnimationLoader.drawDrawables(drawables)
      love.graphics.pop()
    end, true},
    {"world transforms kept for unmoving parts, draw", function()
      love.graphics.push("all")
      love.graphics.scale(WIDTH / 1280, HEIGHT / 720)
      for _, d in ipairs(drawables) do
        updateWorld(d, IDENTITY, false)
      end
      for _, d in ipairs(drawables) do
        drawFromWorld(d)
      end
      love.graphics.pop()
    end},
  }

  local function median(times)
    table.sort(times)
    return times[math.ceil(#times / 2)]
  end

  for _, entry in ipairs(passes) do
    local name, pass, measureFinish = entry[1], entry[2], entry[3]
    local cpu, flush, finish = {}, {}, {}
    for round = 1, ROUNDS do
      love.graphics.push("all")
      love.graphics.setCanvas(canvas)
      love.graphics.clear()
      love.graphics.flushBatch()
      readOnePixel(canvas)
      local start = love.timer.getTime()
      for _ = 1, ITERATIONS do
        pass()
      end
      local drawn = love.timer.getTime()
      love.graphics.flushBatch()
      local flushed = love.timer.getTime()
      readOnePixel(canvas)
      local finished = love.timer.getTime()
      cpu[round] = (drawn - start) * 1000 / ITERATIONS
      flush[round] = (flushed - drawn) * 1000 / ITERATIONS
      finish[round] = (finished - flushed) * 1000 / ITERATIONS
      love.graphics.pop()
      bot:wait(2)
    end
    if measureFinish then
      bot:log(string.format("%-48s %.3fms Lua and LÖVE calls, %.3fms last flush, %.3fms waiting for the GPU, per frame",
        name, median(cpu), median(flush), median(finish)))
    else
      bot:log(string.format("%-48s %.3fms per frame", name, median(cpu)))
    end
  end

  -- the GPU cost of the scene alone: clear, draw once, wait, against clear and wait
  local empty, full = {}, {}
  for round = 1, ROUNDS do
    for _, target in ipairs({empty, full}) do
      love.graphics.push("all")
      love.graphics.setCanvas(canvas)
      love.graphics.clear()
      readOnePixel(canvas)
      local start = love.timer.getTime()
      love.graphics.clear()
      if target == full then
        passes[4][2]()
      end
      love.graphics.flushBatch()
      readOnePixel(canvas)
      target[round] = (love.timer.getTime() - start) * 1000
      love.graphics.pop()
    end
    bot:wait(2)
  end
  bot:log(string.format("one frame drawn and waited for: %.3fms, an empty frame: %.3fms", median(full), median(empty)))

  local updates = {}
  for round = 1, ROUNDS do
    local start = love.timer.getTime()
    for _ = 1, ITERATIONS do
      animation:update(1 / 60)
    end
    updates[round] = (love.timer.getTime() - start) * 1000 / ITERATIONS
  end
  bot:log(string.format("tween update: %.3fms per frame", median(updates)))
  bot:quit()
end
