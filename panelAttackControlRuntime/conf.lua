-- Waits for the tool's next run when the game was started over, then loads the configuration.
-- A game keeps its window between commands by closing its whole Lua state and starting again in the same process
-- (windowReuse.lua). Nothing but this file is loaded while it waits, so the next command's game and runtime code all
-- comes from disk as it is when the command starts.
io.stdout:setvbuf("line")

-- how long a window without a command stays open
local WAIT_SECONDS = 600

-- The tool removes the run file once it has no more scripts for a run, and writes it again for the next one.
---@param path string
---@return boolean
local function isRunFileThere(path)
  local handle = io.open(path, "r")
  if handle then
    handle:close()
  end

  return handle ~= nil
end

-- Tells the tool this game is waiting, and returns once there is a run; ends the process when none comes
---@param path string the run file
local function waitForRun(path)
  require("love.event")
  require("love.timer")
  assert(io.open(path .. ".waiting", "w")):close()
  local deadline = love.timer.getTime() + WAIT_SECONDS
  while not isRunFileThere(path) do
    love.event.pump()
    for name in love.event.poll() do
      if name == "quit" then
        os.exit(0)
      end
    end
    if love.timer.getTime() > deadline then
      os.exit(0)
    end
    love.timer.sleep(0.05)
  end
end

local runFile = os.getenv("PANEL_ATTACK_CONTROL_RUN")
local isReusingWindow = runFile ~= nil and not isRunFileThere(runFile)
if runFile and isReusingWindow then
  waitForRun(runFile)
end

love.filesystem.load("gameConf.lua")(isReusingWindow)
