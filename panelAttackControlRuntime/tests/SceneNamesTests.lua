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
  assert(sceneNames.of({name = "MainMenu"}) == "MainMenuScene", "an older main menu reads as MainMenuScene")
  assert(sceneNames.of({name = "MainMenuScene"}) == "MainMenuScene", "a renamed main menu reads as itself")
  assert(sceneNames.of({name = "BootScene"}) == "BootScene", "a scene that always ended in Scene reads as itself")
  assert(sceneNames.of(nil) == nil, "no scene has no name")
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
testAnOlderCheckoutLoadsASceneRequiredByItsNewName()
testASceneExistsUnderEitherName()
