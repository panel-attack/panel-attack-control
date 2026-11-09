--- One-off: open the title screen in the game and leave it there for a person to try
return function(bot)
  bot:waitForScene("MainMenu")
  local TitleScreen = require("client.src.scenes.TitleScreen")
  GAME.navigationStack:push(TitleScreen())
  bot:waitForScene("TitleScreen")
  bot:log("title screen open, press any button to go on to the main menu")
end
