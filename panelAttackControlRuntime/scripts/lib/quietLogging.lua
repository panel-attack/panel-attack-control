-- Runs a piece of work with the log turned down to warnings.
--
-- Its own module because the scripts that only want quiet - the puzzle capture, say - should not
-- have to load a CPU's mission machinery to get it, and a game branch without that machinery would
-- otherwise leave them unable to run at all.
local logger = require("common.lib.logger")

local quietLogging = {}

---Run fn with the log level raised to WARN, putting it back afterwards even if fn fails.
---@param fn function
function quietLogging.runQuietly(fn)
  local level = logger.logLevel
  logger.setLogLevel(logger.levels.WARN)
  local ok, message = pcall(fn)
  logger.setLogLevel(level)
  if not ok then
    error(message, 0)
  end
end

return quietLogging
