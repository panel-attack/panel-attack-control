-- Wraps game callbacks to support scripted input, test save profiles, and unattended runs.
local hooks = {}

-- Makes every identity the game asks for the run's own, so conf.lua's hard coded player profile
-- becomes the testing identity before it reads or writes a config.
---@param filesystem table love.filesystem or a stand in
---@param identity string
function hooks.redirectIdentity(filesystem, identity)
  local setIdentity = filesystem.setIdentity
  filesystem.setIdentity = function(_, appendToPath)
    return setIdentity(identity, appendToPath)
  end
end

-- Makes the source the game asks for its own checkout rather than this runtime folder, which holds
-- none of its files, so the ones it reaches for beside its code are the ones it was launched with.
---@param filesystem table love.filesystem or a stand in
---@param source string
function hooks.redirectSource(filesystem, source)
  filesystem.getSource = function()
    return source
  end
end

-- Runs the script's frame before the game's, so the events it pushes are pumped on the next frame
---@param update fun(dt: number)?
---@param beforeUpdate fun()
---@return fun(dt: number)
function hooks.wrapUpdate(update, beforeUpdate)
  return function(dt)
    beforeUpdate()
    if update then
      return update(dt)
    end
  end
end

-- Reports focus as active whatever the window says, so the game never pauses a match on focus loss.
-- A loss between commands would otherwise stick and pause every match the next command starts.
---@param focus fun(focused: boolean)?
---@return fun(focused: boolean)
function hooks.wrapFocus(focus)
  return function()
    if focus then
      return focus(true)
    end
  end
end

-- Runs one step before the game loads and one after it
---@param load fun(...)?
---@param beforeLoad fun()
---@param afterLoad fun()
---@return fun(...)
function hooks.wrapLoad(load, beforeLoad, afterLoad)
  return function(...)
    beforeLoad()
    if load then
      load(...)
    end
    afterLoad()
  end
end

-- Counts a running command as a script driving the game's CPU seat, on a checkout that has one, so a
-- CPU chosen in the debug menu never plays a command's match. The game's own check still counts.
---@param loadModule fun(name: string): table require, or a stand in
---@param isRunning fun(): boolean
function hooks.shareScriptDriving(loadModule, isRunning)
  local found, CpuProvider = pcall(loadModule, "client.src.debug.CpuProvider")
  if not found then
    return
  end

  local gameCheck = CpuProvider.host.scriptIsDriving
  CpuProvider.host.scriptIsDriving = function()
    return isRunning() or gameCheck()
  end
end

-- Makes the game's links, such as its guides, Discord and save folder rows, only write their address to the log, so no run
-- opens the player's browser or file browser; the game is told the link opened
---@param system table love.system or a stand in
---@param log fun(message: string)
function hooks.blockLinks(system, log)
  system.openURL = function(url)
    log("blocked a link to " .. tostring(url))
    return true
  end
end

-- Keeps the master volume at zero, so a run nobody watches makes no sound, while the game reads back the volume it set
---@param audio table love.audio or a stand in
function hooks.silenceAudio(audio)
  local setVolume = audio.setVolume
  local requestedVolume = audio.getVolume()
  setVolume(0)
  audio.setVolume = function(volume)
    requestedVolume = volume
  end
  audio.getVolume = function()
    return requestedVolume
  end
end

---Has LÖVE open neither a window nor the controllers on the computer, for a windowless game. Loading its joystick module
---opens every controller, and each game that has one open makes the others wait whenever it writes to it.
---@param settings table what love.conf receives
function hooks.leaveWindowAndControllersClosed(settings)
  settings.window = false
  settings.modules.joystick = false
end

---@class CrashOptions
---@field log fun(message: string) where the tool reads a run's failure
---@field exit fun(status: integer)
---@field system table love.system, whose openURL is silenced while the game's handler runs
---@field stderr table io.stderr or a stand in

-- Reports the crash and exits instead of waiting on LÖVE's error screen.
-- Calls the game's handler for its logs, suppressing openURL and skipping its event loop.
---@param handler (fun(message: string): any)?
---@param options CrashOptions
---@return fun(message: string)
function hooks.wrapCrash(handler, options)
  return function(message)
    local trace = debug.traceback(tostring(message), 2)
    if handler then
      local openURL = options.system.openURL
      options.system.openURL = function() end
      pcall(handler, message)
      options.system.openURL = openURL
    end
    pcall(options.log, "FAILED crashed: " .. trace)
    options.stderr:write("crashed: " .. trace .. "\n")
    options.exit(1)
  end
end

-- The crash handler for a run in love itself
---@param handler (fun(message: string): any)?
---@param log fun(message: string) where the crash is reported, the running script's job for a game
---@return fun(message: string)
function hooks.wrapUnattendedCrash(handler, log)
  return hooks.wrapCrash(handler, {
    log = log,
    exit = os.exit,
    system = love.system,
    stderr = io.stderr,
  })
end

return hooks
