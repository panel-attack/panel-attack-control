local logger = require("common.lib.logger")

-- Runs a LÖVE main file such as testLauncher.lua inside a script, in the game that is already open.
-- The launcher's love callbacks are captured instead of installed: its update runs once per frame,
-- the window shows its draw in place of the game's, and love.event.quit or os.exit end the launcher
-- rather than the game.
---@class Launcher
local Launcher = {}

---@class LauncherOptions
---@field load boolean? false to skip the launcher's love.load, for one that would rebuild the running game
---@field love table? the love the launcher sees through, love by default
---@field loadFile (fun(path: string): function?, string?)? loads the launcher, from the repository by default

local EXIT = {}

-- Runs fn with the modules whose names start with prefix unloaded, then puts package.loaded back as
-- it was, dropping anything loaded meanwhile so the next run loads it again
---@param prefix string? nil unloads nothing up front
---@param fn fun()
function Launcher.isolateModules(prefix, fn)
  local saved = {}
  for name, module in pairs(package.loaded) do
    saved[name] = module
  end
  if prefix then
    for name in pairs(saved) do
      if name:sub(1, #prefix) == prefix then
        package.loaded[name] = nil
      end
    end
  end

  local ok, message = pcall(fn)

  for name in pairs(package.loaded) do
    if saved[name] == nil then
      package.loaded[name] = nil
    end
  end
  for name, module in pairs(saved) do
    package.loaded[name] = module
  end
  if not ok then
    error(message, 0)
  end
end

---@param path string
---@return function? chunk
---@return string? loadError
local function loadFromRepository(path)
  return loadfile(love.filesystem.getWorkingDirectory() .. "/" .. path)
end

---@param status any what os.exit or love.event.quit was given
---@return integer
local function toExitCode(status)
  if status == nil or status == true then
    return 0
  elseif status == false then
    return 1
  end

  return tonumber(status) or 0
end

---@param bot ScriptBot
---@param path string the launcher, relative to the repository
---@param args string[] what the launcher would get on the love command line after its own path
---@param options LauncherOptions?
---@return integer status
function Launcher.run(bot, path, args, options)
  options = options or {}
  local realLove = options.love or love
  local chunk = assert((options.loadFile or loadFromRepository)(path))
  local source = debug.getinfo(chunk, "S").source

  local callbacks = {}
  ---@type integer?
  local status = nil
  local quitRequested = false

  local event = setmetatable({quit = function(quitStatus)
    if status == nil then
      status = toExitCode(quitStatus)
      quitRequested = true
    end
  end}, {__index = realLove.event})
  local loveView = setmetatable({}, {
    __index = function(_, key)
      if key == "event" then
        return event
      end
      return callbacks[key] or realLove[key]
    end,
    __newindex = function(_, key, value)
      callbacks[key] = value
    end,
  })
  local osView = setmetatable({exit = function(exitStatus)
    error({[EXIT] = toExitCode(exitStatus)}, 0)
  end}, {__index = os})
  local argView = {path}
  for i, value in ipairs(args) do
    argView[i + 1] = value
  end
  setfenv(chunk, setmetatable({love = loveView, os = osView, arg = argView}, {__index = _G}))

  -- runs one of the launcher's functions, turning os.exit into the launcher's status
  local function call(fn, ...)
    if not fn then
      return
    end
    local ok, message = pcall(fn, ...)
    if not ok then
      -- os.exit ends the process in love, so it wins over a quit status set earlier
      if type(message) == "table" and message[EXIT] then
        status = message[EXIT]
        quitRequested = false
      else
        error(message, 0)
      end
    end
  end

  local savedLogger = {}
  for key, value in pairs(logger) do
    savedLogger[key] = value
  end
  -- only what the launcher logs itself, since tests log errors on purpose
  ---@diagnostic disable-next-line: duplicate-set-field
  logger.error = function(message)
    if debug.getinfo(2, "S").source == source then
      bot:log(tostring(message))
    end
    return savedLogger.error(message)
  end

  -- the game draws the launcher while it runs, from a clean graphics state as love would give it
  local gameDraw = realLove.draw
  local drawError = nil
  realLove.draw = function()
    if not callbacks.draw then
      if gameDraw then
        gameDraw()
      end
      return
    end
    if drawError then
      return
    end
    local graphics = realLove.graphics
    if graphics.push then
      graphics.push("all")
      graphics.reset()
    end
    local ok, message = pcall(call, callbacks.draw)
    if graphics.pop then
      graphics.pop()
    end
    if not ok then
      drawError = message
    end
  end

  local ok, message = pcall(Launcher.isolateModules, nil, function()
    call(chunk)
    if status == nil and options.load ~= false then
      call(callbacks.load, args)
    end
    while status == nil do
      call(callbacks.update, realLove.timer and realLove.timer.getDelta() or 1 / 60)
      if status == nil then
        bot:wait(1)
        -- with no window the game never draws, and testLauncher decides it is done while drawing
        if realLove.graphics and realLove.graphics.isActive and not realLove.graphics.isActive() then
          realLove.draw()
        end
        if drawError then
          error(drawError, 0)
        end
      end
    end
    if quitRequested then
      call(callbacks.quit)
    end
  end)

  realLove.draw = gameDraw
  for key in pairs(logger) do
    logger[key] = nil
  end
  for key, value in pairs(savedLogger) do
    logger[key] = value
  end
  if not ok then
    error(message, 0)
  end

  -- the loop above only ends once the launcher set a status
  return status --[[@as integer]]
end

return Launcher
