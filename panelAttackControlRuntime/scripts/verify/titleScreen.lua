--- Open the title screen over the main menu, shoot it as its prompt fades, then press a key to go on, and again with a click
--- Shoots at 30 frame steps across one fade in and out of the prompt, then checks a key press reaches the main menu, and
--- that a click in the middle of a second title screen does too.
local TitleScreenScene = require("client.src.scenes.TitleScreenScene")

local function toWindow(x, y)
  local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
  return (x - canvasWidth / 2) * GAME.canvasXScale + GAME.canvasX, (y - canvasHeight / 2) * GAME.canvasYScale + GAME.canvasY
end

return function(bot)
  bot:waitForScene("MainMenuScene")
  GAME.navigationStack:push(TitleScreenScene())
  bot:waitForScene("TitleScreenScene")
  bot:wait(60)
  for i = 1, 3 do
    bot:takeShot("title-" .. i)
    bot:wait(30)
  end
  bot:tap("space", 10)
  bot:waitForScene("MainMenuScene", 120)
  bot:log("a key press went on to the main menu")

  GAME.navigationStack:push(TitleScreenScene())
  bot:waitForScene("TitleScreenScene")
  bot:wait(30)
  local windowX, windowY = toWindow(640, 360)
  love.event.push("mousepressed", windowX, windowY, 1, false, 1)
  bot:wait(2)
  love.event.push("mousereleased", windowX, windowY, 1, false, 1)
  bot:waitForScene("MainMenuScene", 120)
  bot:log("a click went on to the main menu")
  bot:quit()
end
