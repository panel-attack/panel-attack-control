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

-- Reports focus as active while claimsFocus is true, preventing the game from pausing on focus loss.
---@param focus fun(focused: boolean)?
---@param claimsFocus fun(): boolean
---@return fun(focused: boolean)
function hooks.wrapFocus(focus, claimsFocus)
  return function(focused)
    if focus then
      return focus(focused or claimsFocus())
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
function hooks.unattendedCrash(handler, log)
  return hooks.wrapCrash(handler, {
    log = log,
    exit = os.exit,
    system = love.system,
    stderr = io.stderr,
  })
end

return hooks
