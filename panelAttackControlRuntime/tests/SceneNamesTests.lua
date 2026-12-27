local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")

---A filesystem holding only the files given
---@param paths string[]
local function filesystemWith(paths)
  local files = {}
  for _, path in ipairs(paths) do
    files[path] = true
  end
  return {getInfo = function(path)
    return files[path] and {type = "file"} or nil
  end}
end

local function testAnOlderSceneIsReadUnderItsNameEndingInScene()
  assert(sceneNames.getName({name = "MainMenu"}) == "MainMenuScene", "an older main menu reads as MainMenuScene")
  assert(sceneNames.getName({name = "MainMenuScene"}) == "MainMenuScene", "a renamed main menu reads as itself")
  assert(sceneNames.getName({name = "BootScene"}) == "BootScene", "a scene that always ended in Scene reads as itself")
  assert(sceneNames.getName(nil) == nil, "no scene has no name")
end

local function testTheScenesMatchSetupReplacedReadAsIt()
  for _, name in ipairs({"MatchSetupScene", "CharacterSelect2pScene", "CharacterSelectVsSelf", "EndlessMenu"}) do
    assert(sceneNames.getName({name = name}) == "MatchSetupScene", name .. " sets up a match")
  end
end

-- a menu on a scene of its own, such as Settings, is the menu of the scene that opened it, which older checkouts showed inside it
local function testAMenuSceneGoesByTheNameOfTheSceneOwningIt()
  local mainMenu = {name = "MainMenuScene", getOwner = function(self) return self end}
  local settings = {name = "MenuScene", owner = mainMenu, getOwner = function(self) return self.owner end}
  local name = sceneNames.getName(settings)
  assert(name == "MainMenuScene", "Settings reads as the main menu, read " .. tostring(name))
  assert(sceneNames.getName(mainMenu) == "MainMenuScene", "a scene owning itself reads as itself")
end

local function testAnOlderCheckoutLoadsASceneRequiredByItsNewName()
  local loaders = {}
  local loaded = {}
  sceneNames.findOlderModules(loaders, filesystemWith({"client/src/scenes/Lobby.lua"}), function(moduleName)
    loaded[#loaded + 1] = moduleName
    return {name = "Lobby"}
  end)
  local load = loaders[1]("client.src.scenes.LobbyScene")
  assert(type(load) == "function", "LobbyScene is found as the older Lobby")
  assert(load().name == "Lobby" and loaded[1] == "client.src.scenes.Lobby", "the older module is the one loaded")
  assert(type(loaders[1]("client.src.scenes.MainMenuScene")) == "string", "a scene the checkout lacks under both names is not found")
  assert(type(loaders[1]("client.src.ui.Label")) == "string", "a module that is not a scene is left to the other loaders")
end

local function testASceneExistsUnderEitherName()
  assert(sceneNames.exists("TrainingGameScene", filesystemWith({"client/src/scenes/TrainingGame.lua"})))
  assert(sceneNames.exists("TrainingGameScene", filesystemWith({"client/src/scenes/TrainingGameScene.lua"})))
  assert(not sceneNames.exists("TrainingGameScene", filesystemWith({})))
end

testAnOlderSceneIsReadUnderItsNameEndingInScene()
testTheScenesMatchSetupReplacedReadAsIt()
testAMenuSceneGoesByTheNameOfTheSceneOwningIt()
testAnOlderCheckoutLoadsASceneRequiredByItsNewName()
testASceneExistsUnderEitherName()
