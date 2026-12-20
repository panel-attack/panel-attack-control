local Launcher = require("tools.panelAttackControlRuntime.Launcher")

-- Starts the checkout's game again from its main.lua inside the one a command runs in, to check how it boots, and puts the
-- first game back after
local secondGame = {}

local BOOT_FRAMES = 3000

-- Returns a copy of the table's own entries, the values themselves shared
---@param source table
---@return table
local function copyEntries(source)
  local entries = {}
  for key, value in pairs(source) do
    entries[key] = value
  end
  return entries
end

-- Makes the table hold exactly the entries copied from it earlier
---@param target table
---@param entries table
local function restoreEntries(target, entries)
  for key in pairs(copyEntries(target)) do
    if entries[key] == nil then
      rawset(target, key, nil)
    end
  end
  for key, value in pairs(entries) do
    rawset(target, key, value)
  end
end

-- Loads the game's modules, config and main.lua afresh and calls play, in which GAME and the love callbacks are the second
-- game's. An error there is raised again with its trace once the first game is back.
---@param play fun()
function secondGame.run(play)
  local globals, loveEntries, font = copyEntries(_G), copyEntries(love), love.graphics.getFont()
  local ok, trace
  Launcher.isolateModules("client.", function()
    Launcher.isolateModules("common.", function()
      ok, trace = xpcall(function()
        rawset(_G, "GAME", nil)
        require("client.src.config")
        readConfigFile(config)
        assert(loadfile(love.filesystem.getWorkingDirectory() .. "/main.lua"))()
        play()
      end, debug.traceback)
      if not ok and GAME and GAME.crashTrace then
        trace = trace .. "\nraised in a coroutine: " .. GAME.crashTrace
      end
    end)
  end)
  restoreEntries(love, loveEntries)
  restoreEntries(_G, globals)
  love.graphics.reset()
  love.graphics.setFont(font)
  if not ok then
    error(trace, 0)
  end
end

-- Runs the second game's frames until its boot scene is done, and fails if it never is
---@return string sceneName the scene it booted to
function secondGame.finishBoot()
  for _ = 1, BOOT_FRAMES do
    love.update(1 / 60)
    love.draw()
    local sceneName = GAME.navigationStack:getActiveScene().name
    if sceneName ~= "BootScene" then
      return sceneName
    end
  end
  error("the game was still booting after " .. BOOT_FRAMES .. " frames")
end

return secondGame
