local CleanSlate = require("tools.panelAttackControlRuntime.CleanSlate")

local function scene(name)
  return {name = name}
end

local function sceneClass(name)
  local classTable = {}
  classTable.__index = classTable
  setmetatable(classTable, {__call = function(ct)
    return setmetatable({name = name, fresh = true}, ct)
  end})

  return classTable
end

local function fakeGame(scenes)
  local game = {calls = {}}
  game.navigationStack = {
    scenes = scenes,
    popToTop = function(stack, _, callback)
      for i = #stack.scenes, 2, -1 do
        stack.scenes[i] = nil
      end
      game.popCallback = callback
    end,
    replace = function(stack, newScene)
      stack.scenes[#stack.scenes] = newScene
      game.replaced = newScene
    end,
  }

  return game
end

local function slateFor(game, config)
  local deps = {events = {}, writes = 0, parks = 0}
  deps.config = config or {volume = 0}
  deps.slate = CleanSlate.new({
    game = function() return game end,
    config = function() return deps.config end,
    writeConfig = function() deps.writes = deps.writes + 1 end,
    pushEvent = function(...) deps.events[#deps.events + 1] = {...} end,
    parkWindow = function() deps.parks = deps.parks + 1 end,
  })
  deps.slate:begin()

  return deps
end

local function mainMenu()
  return setmetatable({name = "MainMenuScene"}, sceneClass("MainMenuScene"))
end

local function testNothingIsSettledWhileAScreenIsChanging()
  local game = fakeGame({mainMenu()})
  game.navigationStack.transition = {}
  assert(slateFor(game).slate:update() == false)
end

local function testNothingIsSettledWhileTheGameBoots()
  local deps = slateFor(nil)
  assert(deps.slate:update() == false)
  assert(slateFor(fakeGame({scene("BootScene")})).slate:update() == false)
end

local function testTheTitleScreenIsPressedThrough()
  local deps = slateFor(fakeGame({scene("TitleScreenScene")}))
  for _ = 1, 5 do
    deps.slate:update()
  end
  assert(deps.events[1][1] == "keypressed" and deps.events[1][2] == "return")
  assert(deps.events[2][1] == "keyreleased" and deps.events[2][2] == "return")
end

local function testReturnIsReleasedWhenTheTitleScreenLeavesOnThePress()
  local game = fakeGame({scene("TitleScreenScene")})
  local deps = slateFor(game)
  deps.slate:update()
  game.navigationStack.scenes[1] = mainMenu()
  deps.slate:update()
  local last = deps.events[#deps.events]
  assert(last[1] == "keyreleased" and last[2] == "return", "return is still held after the title screen left")
end

local function testScenesAboveTheMainMenuAreLeft()
  local game = fakeGame({mainMenu(), scene("CharacterSelectVsSelfScene"), scene("VsSelfGameScene")})
  slateFor(game).slate:update()
  assert(#game.navigationStack.scenes == 1)
end

local function testABattleRoomIsShutDownWhenItsScenesAreLeft()
  local game = fakeGame({mainMenu(), scene("VsSelfGameScene")})
  local shut = 0
  game.battleRoom = {shutdown = function() shut = shut + 1 end}
  slateFor(game).slate:update()
  game.popCallback()
  assert(shut == 1)
end

local function testABattleRoomLeftOnTheMainMenuIsShutDown()
  local game = fakeGame({mainMenu()})
  game.battleRoom = {shutdown = function(room) room.done = true; game.battleRoom = nil end}
  local room = game.battleRoom
  slateFor(game).slate:update()
  assert(room.done == true)
end

local function testAMatchWithoutARoomIsEndedWhenItsSceneIsLeft()
  local ended = false
  local game = fakeGame({mainMenu(), {name = "ReplayGameScene", match = {deinit = function() ended = true end}}})
  slateFor(game).slate:update()
  game.popCallback()
  assert(ended == true)
end

-- the menu remembers what was highlighted, so the next script gets a new one
local function testTheMainMenuIsBuiltAgain()
  local game = fakeGame({mainMenu()})
  local deps = slateFor(game)
  assert(deps.slate:update() == false)
  assert(game.replaced and game.replaced.fresh == true)
end

-- a checkout from before the game's scene rename calls its title screen and main menu TitleScreen and MainMenu
local function testACheckoutWithTheOlderSceneNamesSettlesOnItsMainMenu()
  local game = fakeGame({scene("TitleScreen")})
  local deps = slateFor(game)
  deps.slate:update()
  assert(deps.events[1] and deps.events[1][2] == "return", "the older title screen is pressed through")
  game.navigationStack.scenes[1] = setmetatable({name = "MainMenu"}, sceneClass("MainMenu"))
  assert(deps.slate:update() == false and game.replaced and game.replaced.fresh == true, "the older main menu is built again")
  assert(deps.slate:update() == true, "the slate settles on the older main menu")
end

local function testSettlingParksTheWindowAndWritesTheConfig()
  local game = fakeGame({mainMenu()})
  local deps = slateFor(game)
  deps.slate:update()
  assert(deps.slate:update() == true)
  assert(deps.writes == 1 and deps.parks == 1)
end

local function testTheConfigABootLeftIsPutBackBeforeTheNextScript()
  local game = fakeGame({mainMenu()})
  local deps = slateFor(game, {volume = 0, theme = "default", nested = {a = 1}})
  deps.slate:update()
  deps.slate:update()

  deps.config.theme = "changed"
  deps.config.added = true
  deps.config.nested.a = 2
  deps.slate:begin()
  deps.slate:update()
  assert(deps.slate:update() == true)
  assert(deps.config.theme == "default")
  assert(deps.config.added == nil)
  assert(deps.config.nested.a == 1)
end

testNothingIsSettledWhileAScreenIsChanging()
testNothingIsSettledWhileTheGameBoots()
testTheTitleScreenIsPressedThrough()
testReturnIsReleasedWhenTheTitleScreenLeavesOnThePress()
testScenesAboveTheMainMenuAreLeft()
testABattleRoomIsShutDownWhenItsScenesAreLeft()
testABattleRoomLeftOnTheMainMenuIsShutDown()
testAMatchWithoutARoomIsEndedWhenItsSceneIsLeft()
testTheMainMenuIsBuiltAgain()
testACheckoutWithTheOlderSceneNamesSettlesOnItsMainMenu()
testSettlingParksTheWindowAndWritesTheConfig()
testTheConfigABootLeftIsPutBackBeforeTheNextScript()
