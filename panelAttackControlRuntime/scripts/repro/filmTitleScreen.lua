--- One-off: film the title screen at a steady 60 frames a second into capture/titleScreen in the save folder
--- @arg seconds  how long to film, 8 by default
local FRAME_SECONDS = 1 / 60
local PIXEL_SCALE = 1.5

return function(bot)
  bot:waitForScene("MainMenu")
  local TitleScreen = require("client.src.scenes.TitleScreen")
  local consts = require("common.engine.consts")
  local titleScreen = TitleScreen()
  local frameCount = math.floor(tonumber(bot:arg("seconds", "8")) / FRAME_SECONDS)
  local directory = "capture/titleScreen"
  love.filesystem.createDirectory(directory)
  for _, name in ipairs(love.filesystem.getDirectoryItems(directory)) do
    love.filesystem.remove(directory .. "/" .. name)
  end
  local canvas = love.graphics.newCanvas(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT, {dpiscale = PIXEL_SCALE})

  for frame = 1, frameCount do
    love.graphics.push("all")
    love.graphics.setCanvas({canvas, stencil = true})
    love.graphics.clear(0, 0, 0, 1)
    titleScreen:draw()
    love.graphics.pop()
    canvas:newImageData():encode("png", string.format("%s/frame%04d.png", directory, frame))
    titleScreen:updateAnimations(FRAME_SECONDS)
    bot:wait(1)
  end
  bot:log("filmed " .. frameCount .. " frames into " .. love.filesystem.getSaveDirectory() .. "/" .. directory)
  bot:quit()
end
