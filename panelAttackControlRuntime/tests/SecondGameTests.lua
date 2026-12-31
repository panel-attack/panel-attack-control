local secondGame = require("tools.panelAttackControlRuntime.scripts.lib.secondGame")

-- Booting frees the panel sheets it finds in the globals, which are the first game's if the second one sees them
local function testTheSecondGameStartsWithoutTheFirstGamesGlobals()
  local firstGame, loadedImages = GAME, {}
  rawset(_G, "GAME", nil)
  secondGame.rememberStartingGlobals()
  rawset(_G, "GAME", firstGame)
  rawset(_G, "firstGameImages", loadedImages)

  local imagesInSecond, secondsGame
  secondGame.run(function()
    imagesInSecond, secondsGame = rawget(_G, "firstGameImages"), GAME
  end)
  local imagesAfter = rawget(_G, "firstGameImages")
  rawset(_G, "firstGameImages", nil)

  assert(imagesInSecond == nil, "the second game should not see what the first one loaded")
  assert(secondsGame ~= nil and secondsGame ~= firstGame, "the second game should have a GAME of its own")
  assert(GAME == firstGame and imagesAfter == loadedImages, "the first game should have its globals back")
end

testTheSecondGameStartsWithoutTheFirstGamesGlobals()
