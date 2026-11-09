--- One-off: pick a stage in Vs Self character select, start a match on it, check its animated background runs, and optionally film or time it
--- Picks the stage through the stage carousel the way a player does, then checks the match scene drew
--- the stage's animation (or its background image, for a stage without one) and that the animation's
--- tracks move. --measure times the match scene's update and draw over 600 frames, and its background
--- draw on its own. --out films the match at a steady 60 frames a second, one PNG per frame.
--- @required stage  the id of the stage to pick
--- @arg out         an absolute directory to film the match into
--- @arg seconds     how long to film, 8 by default
--- @flag measure    time the match scene's frames
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local SceneAnimation = require("client.src.graphics.SceneAnimation")

local FRAME_SECONDS = 1 / 60
local MEASURE_FRAMES = 600
local GARBAGE_FRAMES = 10

local function percentile(sorted, p)
  return sorted[math.max(1, math.ceil(#sorted * p))]
end

local function summary(samples, unit)
  local sorted = {}
  local total = 0
  for i, v in ipairs(samples) do
    sorted[i] = v
    total = total + v
  end
  table.sort(sorted)
  return string.format("mean %.3fms p50 %.3fms p95 %.3fms max %.3fms over %d " .. (unit or "frames"), total / #sorted,
    percentile(sorted, 0.5), percentile(sorted, 0.95), sorted[#sorted], #sorted)
end

-- Appends each drawable's position, rotation, scale and alpha as one string, depth first
---@param drawables table[]
---@param into string[]
---@return string[]
local function snapshot(drawables, into)
  for _, drawable in ipairs(drawables) do
    into[#into + 1] = string.format("%.3f %.3f %.3f %.3f %.3f %.3f", drawable.x, drawable.y, drawable.rotation or 0,
      drawable.xScale, drawable.yScale, drawable.alpha)
    snapshot(drawable.children, into)
  end
  return into
end

-- Adds the distinct textures the node and its children draw into seen, returning how many bytes the new ones hold
local function textureBytes(node, seen)
  local bytes = 0
  if node.texture and not seen[node.texture] then
    seen[node.texture] = true
    bytes = node.texture:getPixelWidth() * node.texture:getPixelHeight() * 4
  end
  local baked = node.bakedRun and node.bakedRun.texture
  if baked and not seen[baked] then
    seen[baked] = true
    bytes = bytes + baked:getPixelWidth() * baked:getPixelHeight() * 4
  end
  for _, child in ipairs(node.children) do
    bytes = bytes + textureBytes(child, seen)
  end
  return bytes
end

-- Turns the stage carousel until the player's stage is the given one
---@param bot ScriptBot
---@param stageId string
local function pickStage(bot, stageId)
  menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap})
  local player = GAME.battleRoom.players[1]
  bot:log("cursor starts on " .. tostring(bot:state().cursorElement) .. ", stage " .. tostring(player.settings.selectedStageId))
  menus.moveCursorTo(bot, "readyButton", "right")
  menus.moveCursorTo(bot, "stageSelection", "left")
  local keys = menus.PLAYER_KEYS[1]
  bot:tap(keys.swap, 10)
  for _ = 1, 12 do
    if player.settings.selectedStageId == stageId then
      break
    end
    bot:tap("right", 8)
  end
  bot:tap(keys.swap, 10)
  if player.settings.selectedStageId ~= stageId then
    bot:fail("the stage carousel never reached " .. stageId .. ", it shows " .. tostring(player.settings.selectedStageId))
  end
  bot:log("picked stage " .. stageId)
end

-- Times the scene's update, draw and background draw for MEASURE_FRAMES frames
---@param bot ScriptBot
---@param scene table
local function measure(bot, scene)
  local updates, draws, backgrounds, calls = {}, {}, {}, {}
  local originalUpdate, originalDraw, originalBackground = scene.updateAnimations, scene.draw, scene.drawStageBackground
  scene.updateAnimations = function(self, dt)
    local start = love.timer.getTime()
    originalUpdate(self, dt)
    updates[#updates + 1] = (love.timer.getTime() - start) * 1000
  end
  scene.draw = function(self)
    love.graphics.flushBatch()
    local start = love.timer.getTime()
    originalDraw(self)
    love.graphics.flushBatch()
    draws[#draws + 1] = (love.timer.getTime() - start) * 1000
  end
  scene.drawStageBackground = function(self)
    love.graphics.flushBatch()
    local before = love.graphics.getStats().drawcalls
    local start = love.timer.getTime()
    originalBackground(self)
    love.graphics.flushBatch()
    backgrounds[#backgrounds + 1] = (love.timer.getTime() - start) * 1000
    calls[#calls + 1] = love.graphics.getStats().drawcalls - before
  end
  bot:wait(MEASURE_FRAMES)
  scene.updateAnimations, scene.draw, scene.drawStageBackground = nil, nil, nil
  table.sort(calls)
  bot:log("animations update: " .. summary(updates))
  bot:log("scene draw:        " .. summary(draws))
  bot:log("background draw:   " .. summary(backgrounds))
  bot:log(string.format("background draw calls: p50 %d max %d", percentile(calls, 0.5), calls[#calls]))
end

-- Films the match into out at a steady 60 frames a second, the game's clock held to the film's
---@param bot ScriptBot
---@param out string
---@param seconds number
local function film(bot, out, seconds)
  os.execute("mkdir -p '" .. out .. "'")
  local realGetTime = love.timer.getTime
  local gameUpdate = GAME.update
  local filmTime = realGetTime()
  love.timer.getTime = function()
    return filmTime
  end
  GAME.update = function(self)
    filmTime = filmTime + FRAME_SECONDS
    return gameUpdate(self, FRAME_SECONDS)
  end
  local frame = 0
  local frames = math.floor(seconds / FRAME_SECONDS)
  bot:watch(function()
    if frame >= frames then
      return
    end
    frame = frame + 1
    bot:shot(string.format("%s/%05d.png", out, frame))
    if frame % GARBAGE_FRAMES == 0 then
      collectgarbage("collect")
    end
  end)
  bot:waitForState(function()
    return frame >= frames
  end, frames * 4)
  love.timer.getTime = realGetTime
  GAME.update = nil
  bot:log("filmed " .. frame .. " frames into " .. out)
end

return function(bot)
  local stageId = bot:arg("stage")
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  pickStage(bot, stageId)
  bot:shot("character-select")
  menus.startMatch(bot, "CharacterSelectVsSelf", "VsSelfGame")
  menus.checkClockRuns(bot)

  local scene = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  local content = scene.stageBackground
  local animation = getmetatable(content) == SceneAnimation and content or nil
  bot:log("match stage " .. tostring(scene.stage.id) .. ", background " .. (animation and "animation" or "updating image"))
  collectgarbage("collect")
  collectgarbage("collect")
  local stats = love.graphics.getStats()
  bot:log(string.format("texture memory %.1f MB in %d textures and %d canvases", stats.texturememory / 1048576, stats.images or stats.textures or 0, stats.canvases or 0))
  if animation then
    local seen, bytes, count = {}, 0, 0
    for _, drawable in ipairs(animation.drawables) do
      bytes = bytes + textureBytes(drawable, seen)
    end
    for _ in pairs(seen) do
      count = count + 1
    end
    bot:log(string.format("the stage animation draws from %d textures holding %.1f MB", count, bytes / 1048576))
    local before = snapshot(animation.drawables, {})
    bot:wait(60)
    local after = snapshot(animation.drawables, {})
    local moved = 0
    for i = 1, #before do
      if before[i] ~= after[i] then
        moved = moved + 1
      end
    end
    bot:log(moved .. " of " .. #before .. " drawables moved over 60 frames")
    if moved == 0 then
      bot:fail("no drawable of the stage animation moved")
    end
  end
  bot:shot("match")

  if bot:arg("measure") then
    measure(bot, scene)
    if animation then
      local loads = {}
      for i = 1, 5 do
        local start = love.timer.getTime()
        SceneAnimation("background.json", scene.stage.path)
        loads[i] = (love.timer.getTime() - start) * 1000
        collectgarbage("collect")
      end
      bot:log("background load:   " .. summary(loads, "loads"))
    end
  end
  local out = bot:arg("out")
  if out then
    film(bot, out, tonumber(bot:arg("seconds", "8")))
  end
  bot:quit()
end
