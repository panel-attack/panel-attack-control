--- One-off: film the main menu, its theme's animated scene included, at a steady frame rate into capture/mainMenu in the save folder
--- @arg seconds  how long to film, 48 by default
--- @arg fps      frames a second, 30 by default
local PIXEL_SCALE = 1.5

return function(bot)
  bot:waitForScene("MainMenu")
  local MainMenu = require("client.src.scenes.MainMenu")
  local consts = require("common.engine.consts")
  -- a menu of its own, so the game's loop doesn't also advance the animation between frames
  local mainMenu = MainMenu()
  local frameSeconds = 1 / tonumber(bot:arg("fps", "30"))
  local frameCount = math.floor(tonumber(bot:arg("seconds", "48")) / frameSeconds)
  local directory = "capture/mainMenu"
  love.filesystem.createDirectory(directory)
  for _, name in ipairs(love.filesystem.getDirectoryItems(directory)) do
    love.filesystem.remove(directory .. "/" .. name)
  end
  local canvas = love.graphics.newCanvas(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT, {dpiscale = PIXEL_SCALE})

  for frame = 1, frameCount do
    love.graphics.push("all")
    love.graphics.setCanvas({canvas, stencil = true})
    love.graphics.clear(0, 0, 0, 1)
    mainMenu:draw()
    love.graphics.pop()
    -- released at once: Lua's collector sees only a small handle, so the screen-sized pixels pile up past the memory limit
    local imageData = love.graphics.readbackTexture(canvas)
    imageData:encode("png", string.format("%s/frame%04d.png", directory, frame)):release()
    imageData:release()
    mainMenu:updateAnimations(frameSeconds)
    bot:wait(1)
  end
  bot:log("filmed " .. frameCount .. " frames into " .. love.filesystem.getSaveDirectory() .. "/" .. directory)
  bot:quit()
end
