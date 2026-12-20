local json = require("common.lib.dkjson")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- Reads the save identity, window settings, whether the game is a debug build, and queue paths from control.json.
local runConfig = {}

-- The environment variable naming the run file
runConfig.ENVIRONMENT = "PANEL_ATTACK_CONTROL_RUN"

---@class ControlRun
---@field identity string the love save directory the run writes to
---@field window string? WxH or WxH@X,Y
---@field behind boolean? whether the window opens behind every other one
---@field log string the file the game's output goes to
---@field debug boolean? whether the game runs as a debug build, with DEBUG_ENABLED on
---@field queue string the folder the tool queues scripts in
---@field jobs string the folder each claimed script's log, shots and result go in

---@param run table
---@param field string
local function requireString(run, field)
  if type(run[field]) ~= "string" or #run[field] == 0 then
    error("the control run has no " .. field)
  end
end

-- Parses and checks the text of a run file
---@param text string
---@return ControlRun
function runConfig.decode(text)
  local run, _, decodeError = json.decode(text)
  if type(run) ~= "table" then
    error("the control run is not valid JSON: " .. tostring(decodeError))
  end
  requireString(run, "identity")
  requireString(run, "queue")
  requireString(run, "jobs")
  requireString(run, "log")

  return run
end

-- Reads the run file by its full path, without requiring a LÖVE filesystem mount.
---@param path string?
---@return ControlRun
function runConfig.read(path)
  if not path or #path == 0 then
    error(runConfig.ENVIRONMENT .. " is not set: start this folder with panelAttackControl, not with love")
  end
  local text = diskFiles.readFile(path)
  if not text then
    error("no control run at " .. path)
  end

  return runConfig.decode(text)
end

return runConfig
