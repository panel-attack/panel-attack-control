local logger = require("common.lib.logger")

-- Starts the game over in the same process and window, for the tool's next command.
-- LÖVE's own restart closes the Lua state, which frees everything the game loaded, and boots again from disk. It
-- closes the window too unless something else still holds LÖVE's window module.
local windowReuse = {}

---@type love.Thread[] the threads the game started, which a closed Lua state does not stop
local threads = {}

---@type any the renderer setting the game started with
local startingRenderer = nil

-- Keeps every thread the game makes, so startOver can tell whether one still runs
---@param threadModule table love.thread or a stand in
function windowReuse.trackThreads(threadModule)
  local newThread = threadModule.newThread
  threadModule.newThread = function(...)
    local thread = newThread(...)
    threads[#threads + 1] = thread

    return thread
  end
end

---@param config table
function windowReuse.rememberRenderer(config)
  startingRenderer = config.renderer
end

-- Why the process cannot run another command the way a new one would, nil when it can
---@param config table
---@return string?
function windowReuse.findObstacle(config)
  -- it would keep its whole Lua state in memory, and go on reading files for a game that is gone
  for _, thread in ipairs(threads) do
    if thread:isRunning() then
      return "a thread is still running"
    end
  end
  -- LÖVE picks its renderer once in a process
  if config.renderer ~= startingRenderer then
    return "the renderer setting changed"
  end

  return nil
end

-- Leaves LÖVE's window module, and the font module its graphics still use, without the finalizer that would release
-- them as the Lua state closes. The graphics module stays with the window, so its state goes back to LÖVE's defaults, as
-- do the settings SDL keeps on an open window.
local function keepWindowOpen()
  love.graphics.reset()
  love.mouse.setRelativeMode(false)
  love.mouse.setVisible(true)
  love.window.setDisplaySleepEnabled(false)
  ---@type table LÖVE keeps its modules here, which its annotations leave out
  local loveInternals = love
  debug.setmetatable(loveInternals._modules.window, nil)
  debug.setmetatable(loveInternals._modules.font, nil)
end

-- Quits the game as closing it does, then boots it again in the same window, where conf.lua waits for the next run.
-- Ends the process instead when it could not give the next command a clean start.
function windowReuse.startOver()
  local obstacle = windowReuse.findObstacle(config)
  if obstacle then
    logger.info("closing instead of waiting for another command: " .. obstacle)
    love.event.quit(0)
    return
  end

  local quit = love.quit
  love.quit = function()
    quit()
    keepWindowOpen()
  end
  love.event.quit("restart")
end

return windowReuse
