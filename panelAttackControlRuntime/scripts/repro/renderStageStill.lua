--- One-off: draw a stage's animated background as it stands when a match starts and save it as the stage's still background and thumbnail
--- Loads background.json from the stage folder and writes background@2x.png (2560x1440) and
--- thumbnail@2x.png (320x180) into --out, for a stage that needs a still image as its fallback.
--- @required stage  the stage folder, relative to the game's root, such as client/assets/default_data/stages/Esme Terrace
--- @required out    an absolute directory to write the images into
local SceneAnimation = require("client.src.graphics.SceneAnimation")

local BACKGROUND_SCALE = 2

local function render(animation, width, height, scale, path)
  local canvas = love.graphics.newCanvas(width, height, {dpiscale = scale})
  love.graphics.push("all")
  love.graphics.setCanvas({canvas, stencil = true})
  love.graphics.clear(0, 0, 0, 1)
  if width ~= 1280 then
    love.graphics.scale(width / 1280, height / 720)
  end
  animation:draw()
  love.graphics.pop()
  local data = canvas:newImageData()
  local file = io.open(path, "wb")
  file:write(data:encode("png"):getString())
  file:close()
end

return function(bot)
  bot:waitForScene("MainMenu")
  local stage = bot:arg("stage")
  local out = bot:arg("out")
  local animation = SceneAnimation("background.json", stage)
  animation:update(0)
  os.execute("mkdir -p '" .. out .. "'")
  render(animation, 1280, 720, BACKGROUND_SCALE, out .. "/background@2x.png")
  render(animation, 160, 90, 2, out .. "/thumbnail@2x.png")
  bot:log("wrote background@2x.png and thumbnail@2x.png into " .. out)
  bot:quit()
end
