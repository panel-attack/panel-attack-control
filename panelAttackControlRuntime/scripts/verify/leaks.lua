--- Play every offline mode and fail if a battle room or a scene outlives it
--- Runs each verify/offline script in turn in this one game, then collects garbage and walks everything the
--- game still holds. Every battle room still reachable, and every scene not on the navigation stack, is a leak
--- and is logged with the path that holds it.
--- @arg only  Run only the offline scripts whose name contains this text
local LeakCheck = require("tools.panelAttackControlRuntime.LeakCheck")
local Scene = require("client.src.scenes.Scene")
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

-- The battle rooms and stray scenes the game still holds, logged with how it holds each
---@param bot ScriptBot
---@param name string
---@return integer count
local function reportLeaks(bot, name)
  local ignore = {}
  for _, scene in ipairs(GAME.navigationStack.scenes) do
    ignore[scene] = true
  end
  local findings = LeakCheck.find({BattleRoom = BattleRoom, Scene = Scene}, ignore)
  for _, finding in ipairs(findings) do
    bot:log(name .. " leaks a " .. finding.class .. " (" .. tostring(finding.object.name or "") .. ") through "
            .. finding.path)
  end
  return #findings
end

return function(bot)
  local only = bot:getArg("only")
  local failures = {}
  for _, name in ipairs(SCRIPTS) do
    if not only or name:find(only, 1, true) then
      menus.waitForMainMenu(bot)
      local passed = runScript(bot, name)
      menus.waitForMainMenu(bot)
      bot:wait(SETTLE_FRAMES)
      local leaks = reportLeaks(bot, name)
      bot:log(name .. ": " .. (passed and "played" or "did not finish") .. ", " .. leaks .. " leaked")
      if not passed or leaks > 0 then
        failures[#failures + 1] = name
      end
    end
  end

  if #failures > 0 then
    bot:fail("leaks or failures in " .. table.concat(failures, ", "))
  end
  bot:quit()
end
