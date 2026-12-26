-- The runtime and its scripts name every scene the way the game does since its scene rename, ending in Scene
-- (MainMenuScene). Checkouts from before the rename name some scenes without it (MainMenu), and the runtime serves
-- every checkout, so it reads their names and finds their modules under the newer name.
local sceneNames = {}

local SUFFIX = "Scene"
-- the scenes MatchSetupScene replaced, each of which set up the matches of some modes
local OLDER_MATCH_SETUP_SCENES = {
  CharacterSelectScene = true, CharacterSelect2pScene = true, CharacterSelectVsSelfScene = true, CharacterSelectChallengeScene = true,
  EndlessMenuScene = true, TimeAttackMenuScene = true
}
local SCENES_MODULE = "client.src.scenes."
local SCENES_FOLDER = "client/src/scenes/"

-- The scene's name, ending in Scene whichever name the checkout gives it, and MatchSetupScene for every scene it replaced. A menu on a scene of its own, such as Settings, goes by
-- the name of the scene whose menu it is, the main menu for Settings, as older checkouts showed those menus inside that scene.
---@param scene table?
---@return string?
function sceneNames.getName(scene)
  local owner = scene and scene.getOwner and scene:getOwner() or scene
  local name = owner and owner.name
  if name == nil then
    return nil
  end
  if name:sub(-#SUFFIX) ~= SUFFIX then
    name = name .. SUFFIX
  end
  if OLDER_MATCH_SETUP_SCENES[name] then
    return "MatchSetupScene"
  end
  return name
end

-- The name a checkout from before the rename gives a scene named here, or nil for a name not ending in Scene
---@param name string
---@return string?
local function toOlderName(name)
  if name:sub(-#SUFFIX) ~= SUFFIX then
    return nil
  end
  return name:sub(1, -#SUFFIX - 1)
end

---@param name string a scene's name, ending in Scene
---@param filesystem table love.filesystem or a stand in
---@return boolean
local function hasFile(name, filesystem)
  return filesystem.getInfo(SCENES_FOLDER .. name:gsub("%.", "/") .. ".lua") ~= nil
end

-- Whether the checkout has the scene, under its name or the one it had before the rename
---@param name string a scene's name, ending in Scene
---@param filesystem table? love.filesystem or a stand in, love.filesystem by default
---@return boolean
function sceneNames.exists(name, filesystem)
  filesystem = filesystem or love.filesystem
  local older = toOlderName(name)
  return hasFile(name, filesystem) or (older ~= nil and hasFile(older, filesystem))
end

-- Adds a loader that, when no other loader found a scene module required by its name ending in Scene, loads the
-- module the checkout has under the name before the rename, so a script's require works on both kinds of checkout
---@param loaders function[] package.loaders, or a stand in
---@param filesystem table love.filesystem or a stand in
---@param loadModule (fun(moduleName: string): any)? require, or a stand in
function sceneNames.findOlderModules(loaders, filesystem, loadModule)
  loadModule = loadModule or require
  loaders[#loaders + 1] = function(moduleName)
    local name = moduleName:sub(1, #SCENES_MODULE) == SCENES_MODULE and moduleName:sub(#SCENES_MODULE + 1) or nil
    local older = name and toOlderName(name)
    if not older or not hasFile(older, filesystem) then
      return "\n\tno scene of an older name for " .. moduleName
    end
    return function()
      return loadModule(SCENES_MODULE .. older)
    end
  end
end

return sceneNames
