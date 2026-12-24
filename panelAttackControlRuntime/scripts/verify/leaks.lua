--- Play every offline mode and fail if a battle room or a scene outlives it
--- Runs each verify/offline script in turn in this one game, then collects garbage and walks everything the
--- game still holds. Every battle room and match still reachable, and every scene not on the navigation stack, is
--- a leak and is logged with the path that holds it. The memory held after each script is logged too, so memory that
--- grows round over round shows as a leak of anything else.
--- @arg only  Run only the offline scripts whose name contains this text
--- @arg rounds  How many times to run the scripts, 1 if left out
local leaks = require("tools.panelAttackControlRuntime.scripts.lib.leaks")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- the offline scripts that open a mode or a menu; fullscreen only toggles the window
local SCRIPTS = {"challenge", "endless", "inputConfig", "localTimeAttack", "localVs", "options", "puzzle",
                 "replays", "setName", "timeAttack", "training", "vsSelf"}
-- frames to let the last scene transition and its callback finish before looking
local SETTLE_FRAMES = 30

local QUIT = {}

-- Runs an offline script with a bot whose quit hands control back here instead of ending the run
---@param bot ScriptBot
---@param name string
---@return boolean passed
local function runScript(bot, name)
  -- required by name here, since which of SCRIPTS run is up to --only
  local script = require("tools.panelAttackControlRuntime.scripts.verify.offline." .. name)
  local scriptBot = setmetatable({
    quit = function(_, status)
      error({[QUIT] = status or 0}, 0)
    end,
  }, {__index = bot})
  local ok, result = pcall(script, scriptBot)
  if ok then
    return true
  elseif type(result) == "table" and result[QUIT] ~= nil then
    return result[QUIT] == 0
  end
  bot:log(name .. " raised an error: " .. tostring(result))
  return false
end

return function(bot)
  local only = bot:getArg("only")
  local failures = {}
  for round = 1, tonumber(bot:getArg("rounds", "1")) do
    for _, name in ipairs(SCRIPTS) do
      if not only or name:find(only, 1, true) then
        menus.waitForMainMenu(bot)
        local passed = runScript(bot, name)
        menus.waitForMainMenu(bot)
        bot:wait(SETTLE_FRAMES)
        local leakCount = leaks.report(bot, name)
        bot:log("round " .. round .. " " .. name .. ": " .. (passed and "played" or "did not finish") .. ", " .. leakCount
                .. " leaked, holding " .. leaks.describeHeldMemory())
        if not passed or leakCount > 0 then
          failures[#failures + 1] = name
        end
      end
    end
  end

  if #failures > 0 then
    bot:fail("leaks or failures in " .. table.concat(failures, ", "))
  end
  bot:quit()
end
