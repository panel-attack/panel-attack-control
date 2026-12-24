-- Reports what a mode left behind once the player has left it
local LeakCheck = require("tools.panelAttackControlRuntime.LeakCheck")
local Match = require("common.engine.Match")
local ClientMatch = require("client.src.ClientMatch")
local Scene = require("client.src.scenes.Scene")
local UIElement = require("client.src.ui.UIElement")

local MEGABYTE = 1024 * 1024

local leaks = {}

-- Logs every battle room and match the game still holds, and every scene not on the navigation stack, with the path that holds it
---@param bot ScriptBot
---@param name string what was played, for the log
---@return integer count
function leaks.report(bot, name)
  local ignore = {}
  for _, scene in ipairs(GAME.navigationStack.scenes) do
    ignore[scene] = true
  end
  local findings = LeakCheck.find({BattleRoom = BattleRoom, ClientMatch = ClientMatch, Match = Match, Scene = Scene}, ignore)
  for _, finding in ipairs(findings) do
    bot:log(name .. " leaks a " .. finding.class .. " (" .. tostring(finding.object.name or "") .. ") through "
            .. finding.path)
  end
  return #findings
end

-- The Lua heap after a full collection, the texture memory and the UI elements the game holds
---@return string
function leaks.describeHeldMemory()
  local elementCount = #LeakCheck.find({UIElement = UIElement})
  collectgarbage("collect")
  collectgarbage("collect")
  return string.format("%.0f KB of Lua, %.1f MB of textures, %d UI elements", collectgarbage("count"),
                       love.graphics.getStats().texturememory / MEGABYTE, elementCount)
end

return leaks
