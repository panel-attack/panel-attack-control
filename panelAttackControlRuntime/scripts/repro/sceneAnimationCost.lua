--- One-off: what one of the current theme's animation scenes costs to load, update and draw, on its own
--- Loads the scene through SceneAnimation the way the title screen does, then times, each as the median of rounds of repeated
--- passes into a 1280x720 canvas at the game's canvas density: the Lua and LÖVE calls of a draw, the GPU finishing it, and the
--- tween update. Also logs the draw calls a draw makes, the image parts and baked runs it draws, and its textures' memory.
--- @arg file  the scene file in the theme's scenes folder, TitleScreen.json by default
--- @arg shot  an absolute path to save the first frame to as a PNG
local SceneAnimation = require("client.src.graphics.SceneAnimation")

local ROUNDS = 15
local ITERATIONS = 200
local LOADS = 5

local function median(times)
  table.sort(times)
  return times[math.ceil(#times / 2)]
end

-- Adds up the distinct textures the node and its children draw, baked run images included, and the parts drawn each frame
local function count(node, totals)
  for _, texture in ipairs({node.texture or false, node.bakedRun and node.bakedRun.texture or false}) do
    if texture and not totals.seen[texture] then
      totals.seen[texture] = true
      totals.textures = totals.textures + 1
      totals.bytes = totals.bytes + texture:getPixelWidth() * texture:getPixelHeight() * 4
    end
  end
  if node.bakedRun then
    totals.runs = totals.runs + 1
  end
  if node.texture then
    totals.parts = totals.parts + 1
  end
  for _, child in ipairs(node.children) do
    count(child, totals)
  end
end

-- Reads one pixel back, which waits for the GPU to finish everything drawn into the canvas so far
local function readOnePixel(canvas)
  love.graphics.setCanvas()
  if love.graphics.readbackTexture then
    love.graphics.readbackTexture(canvas, 1, 1, 0, 0, 1, 1)
  else
    canvas:newImageData(1, 1, 0, 0, 1, 1)
  end
  love.graphics.setCanvas({canvas, stencil = true})
end

return function(bot)
  bot:waitForScene("MainMenu")
  local file = bot:arg("file", "TitleScreen.json")

  local loads = {}
  local animation
  for i = 1, LOADS do
    collectgarbage("collect")
    local start = love.timer.getTime()
    animation = SceneAnimation(file)
    loads[i] = (love.timer.getTime() - start) * 1000
  end

  local totals = {seen = {}, textures = 0, bytes = 0, runs = 0, parts = 0}
  for _, drawable in ipairs(animation.drawables) do
    count(drawable, totals)
  end
  bot:log(string.format("%s at canvas density %.1f: draws %d image parts and %d baked runs a frame from %d textures holding %.2f MB",
    file, GAME:newCanvasSnappedScale(), totals.parts, totals.runs, totals.textures, totals.bytes / 1048576))
  bot:log(string.format("load: %.2fms median of %d loads", median(loads), LOADS))

  local canvas = love.graphics.newCanvas(1280, 720, {dpiscale = GAME:newCanvasSnappedScale()})
  local shot = bot:arg("shot")
  if shot then
    love.graphics.push("all")
    love.graphics.setCanvas({canvas, stencil = true})
    love.graphics.clear(0, 0, 0, 1)
    animation:draw()
    love.graphics.pop()
    local file = io.open(shot, "wb")
    file:write(canvas:newImageData():encode("png"):getString())
    file:close()
    bot:log("wrote the first frame to " .. shot)
  end
  local cpu, gpu, calls = {}, {}, 0
  for round = 1, ROUNDS do
    love.graphics.push("all")
    love.graphics.setCanvas({canvas, stencil = true})
    love.graphics.clear()
    love.graphics.flushBatch()
    readOnePixel(canvas)
    local before = love.graphics.getStats().drawcalls
    local start = love.timer.getTime()
    for _ = 1, ITERATIONS do
      animation:draw()
    end
    love.graphics.flushBatch()
    local drawn = love.timer.getTime()
    calls = (love.graphics.getStats().drawcalls - before) / ITERATIONS
    readOnePixel(canvas)
    local finished = love.timer.getTime()
    cpu[round] = (drawn - start) * 1000 / ITERATIONS
    gpu[round] = (finished - drawn) * 1000 / ITERATIONS
    love.graphics.pop()
    bot:wait(2)
  end
  bot:log(string.format("draw: %.4fms Lua and LÖVE calls, %.4fms waiting for the GPU, %.1f draw calls, per frame", median(cpu),
    median(gpu), calls))

  local updates = {}
  for round = 1, ROUNDS do
    local start = love.timer.getTime()
    for _ = 1, ITERATIONS do
      animation:update(1 / 60)
    end
    updates[round] = (love.timer.getTime() - start) * 1000 / ITERATIONS
  end
  bot:log(string.format("tween update: %.4fms per frame", median(updates)))
  bot:quit()
end
