--- One-off: what packing a stage animation's images into atlas pages does to its draw calls, draw time and texture memory
--- Loads the stage's background.json, copies every image it draws into atlas pages drawn once on load, points each node at
--- its page with a quad, and compares draw calls, CPU time per frame, texture memory and pixels against drawing it as loaded.
--- @required stage  the stage folder, relative to the game's root, such as client/assets/default_data/stages/Esme Terrace
--- @arg width       the widest an atlas page may be in pixels, 4096 by default
local SceneAnimation = require("client.src.graphics.SceneAnimation")
local AnimationLoader = require("client.src.graphics.AnimationLoader")

local ROUNDS = 15
local ITERATIONS = 50
local EXTRUDE = 1

-- Lists the node's textures in the order they are first drawn
local function collectTextures(node, seen, out)
  if node.texture and not seen[node.texture] then
    seen[node.texture] = true
    out[#out + 1] = node.texture
  end
  for _, child in ipairs(node.children) do
    collectTextures(child, seen, out)
  end
end

-- Places textures in shelves, tallest first, on pages no wider and taller than maxSize pixels
local function pack(textures, maxSize)
  local sorted = {}
  for i, texture in ipairs(textures) do
    sorted[i] = texture
  end
  table.sort(sorted, function(a, b)
    if a:getPixelHeight() ~= b:getPixelHeight() then
      return a:getPixelHeight() > b:getPixelHeight()
    end
    return a:getPixelWidth() > b:getPixelWidth()
  end)
  local pages = {}
  local page = {width = 0, height = 0, shelfY = 0, shelfHeight = 0, x = 0, slots = {}}
  pages[1] = page
  local placements = {}
  for _, texture in ipairs(sorted) do
    local w = texture:getPixelWidth() + EXTRUDE * 2
    local h = texture:getPixelHeight() + EXTRUDE * 2
    if page.x + w > maxSize then
      page.shelfY = page.shelfY + page.shelfHeight
      page.shelfHeight = 0
      page.x = 0
    end
    if page.shelfY + h > maxSize then
      page = {width = 0, height = 0, shelfY = 0, shelfHeight = 0, x = 0, slots = {}}
      pages[#pages + 1] = page
    end
    placements[texture] = {page = page, x = page.x + EXTRUDE, y = page.shelfY + EXTRUDE}
    page.slots[#page.slots + 1] = texture
    page.x = page.x + w
    page.shelfHeight = math.max(page.shelfHeight, h)
    page.width = math.max(page.width, page.x)
    page.height = math.max(page.height, page.shelfY + page.shelfHeight)
  end
  return pages, placements
end

-- Copies a texture into the page canvas at x, y in pixels, its edge pixels repeated around it so linear filtering clamps as it did
local function blit(texture, x, y)
  local w, h = texture:getPixelWidth(), texture:getPixelHeight()
  local quad = love.graphics.newQuad(0, 0, w, h, w, h)
  local function strip(sx, sy, sw, sh, dx, dy, scaleX, scaleY)
    quad:setViewport(sx, sy, sw, sh, w, h)
    love.graphics.draw(texture, quad, dx, dy, 0, scaleX, scaleY)
  end
  -- the quad's reference size is in pixels, so a viewport draws one unit per pixel on the 1x page canvas
  local e = EXTRUDE
  strip(0, 0, w, h, x, y, 1, 1)
  strip(0, 0, 1, h, x - e, y, e, 1)
  strip(w - 1, 0, 1, h, x + w, y, e, 1)
  strip(0, 0, w, 1, x, y - e, 1, e)
  strip(0, h - 1, w, 1, x, y + h, 1, e)
  strip(0, 0, 1, 1, x - e, y - e, e, e)
  strip(w - 1, 0, 1, 1, x + w, y - e, e, e)
  strip(0, h - 1, 1, 1, x - e, y + h, e, e)
  strip(w - 1, h - 1, 1, 1, x + w, y + h, e, e)
end

-- Draws every page's textures into a canvas per page, returning each texture's page image and quad
local function buildAtlas(pages, placements)
  local regions = {}
  for _, page in ipairs(pages) do
    local canvas = love.graphics.newCanvas(page.width, page.height, {dpiscale = 1})
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.setColor(1, 1, 1, 1)
    for _, texture in ipairs(page.slots) do
      local filter = {texture:getFilter()}
      texture:setFilter("nearest", "nearest")
      local place = placements[texture]
      blit(texture, place.x, place.y)
      texture:setFilter(filter[1], filter[2])
    end
    love.graphics.pop()
    -- the page is drawn at the textures' dpi scale, so its quads are in the same points the nodes were sized in
    local scale = page.slots[1]:getDPIScale()
    local image = love.graphics.newImage(canvas:newImageData(), {dpiscale = scale})
    image:setFilter(page.slots[1]:getFilter())
    canvas:release()
    for _, texture in ipairs(page.slots) do
      local place = placements[texture]
      regions[texture] = {
        image = image,
        quad = love.graphics.newQuad(place.x / scale, place.y / scale, texture:getWidth(), texture:getHeight(), image:getWidth(), image:getHeight())
      }
    end
  end
  return regions
end

-- Points every node drawing one of the textures at its page and quad instead
local function retarget(node, regions)
  if node.texture and regions[node.texture] then
    local region = regions[node.texture]
    node.texture = region.image
    node.quad = region.quad
    node.scrollX, node.scrollY = node.quad:getViewport()
  end
  for _, child in ipairs(node.children) do
    retarget(child, regions)
  end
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

-- The largest difference of any channel between two canvases, 0 to 255, and how many pixels differ by more than 2
local function difference(a, b)
  local imageA, imageB = a:newImageData(), b:newImageData()
  local largest, over = 0, 0
  for y = 0, imageA:getHeight() - 1 do
    for x = 0, imageA:getWidth() - 1 do
      local r1, g1, b1, a1 = imageA:getPixel(x, y)
      local r2, g2, b2, a2 = imageB:getPixel(x, y)
      local d = math.max(math.abs(r1 - r2), math.abs(g1 - g2), math.abs(b1 - b2), math.abs(a1 - a2))
      largest = math.max(largest, d)
      if d * 255 > 2 then
        over = over + 1
      end
    end
  end
  return math.floor(largest * 255 + 0.5), over
end

local function renderInto(canvas, animation)
  love.graphics.push("all")
  love.graphics.setCanvas({canvas, stencil = true})
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.scale(canvas:getWidth() / 1280, canvas:getHeight() / 720)
  animation:draw()
  love.graphics.pop()
end

local function textureBytes(textures)
  local bytes = 0
  for _, texture in ipairs(textures) do
    bytes = bytes + texture:getPixelWidth() * texture:getPixelHeight() * 4
  end
  return bytes
end

return function(bot)
  bot:waitForScene("MainMenu")
  local stage = bot:arg("stage")
  local maxSize = math.min(tonumber(bot:arg("width", "4096")), love.graphics.getSystemLimits().texturesize)
  local original = SceneAnimation("background.json", stage)
  local atlased = SceneAnimation("background.json", stage)

  local textures = {}
  local seen = {}
  for _, d in ipairs(atlased.drawables) do
    collectTextures(d, seen, textures)
  end
  local buildStart = love.timer.getTime()
  local pages, placements = pack(textures, maxSize)
  local regions = buildAtlas(pages, placements)
  for _, d in ipairs(atlased.drawables) do
    retarget(d, regions)
  end
  local buildMs = (love.timer.getTime() - buildStart) * 1000

  local pageBytes = 0
  local sizes = {}
  for _, page in ipairs(pages) do
    pageBytes = pageBytes + page.width * page.height * 4
    sizes[#sizes + 1] = page.width .. "x" .. page.height
  end
  bot:log(string.format("%d images, %.1f MB as loaded; %d atlas pages (%s, texture size limit %d), %.1f MB, %.0fms to build",
    #textures, textureBytes(textures) / 1048576, #pages, table.concat(sizes, ", "), love.graphics.getSystemLimits().texturesize,
    pageBytes / 1048576, buildMs))

  local width, height = 2560, 1440
  local canvas = love.graphics.newCanvas(width, height, {dpiscale = 1})
  local function pass(animation)
    return function()
      love.graphics.push("all")
      love.graphics.scale(width / 1280, height / 720)
      animation:draw()
      love.graphics.pop()
    end
  end
  local originalCalls, originalMs = measure(bot, canvas, pass(original))
  local atlasCalls, atlasMs = measure(bot, canvas, pass(atlased))
  bot:log(string.format("as loaded: %d draw calls, %.3fms CPU per frame", originalCalls, originalMs))
  bot:log(string.format("atlas:     %d draw calls, %.3fms CPU per frame", atlasCalls, atlasMs))

  local a = love.graphics.newCanvas(width, height, {dpiscale = 1})
  local b = love.graphics.newCanvas(width, height, {dpiscale = 1})
  local largest, over = 0, 0
  for frame = 1, 6 do
    original:update(1.3)
    atlased:update(1.3)
    renderInto(a, original)
    renderInto(b, atlased)
    local l, o = difference(a, b)
    largest, over = math.max(largest, l), math.max(over, o)
    if frame == 1 then
      a:newImageData():encode("png", "atlasCompareOriginal.png")
      b:newImageData():encode("png", "atlasCompareAtlas.png")
    end
  end
  bot:log(string.format("pixels at 2560x1440 over 6 frames: largest channel difference %d of 255, at most %d pixels differ by more than 2",
    largest, over))
  bot:quit()
end
