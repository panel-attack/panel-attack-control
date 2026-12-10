-- Checks a script states one by one, logging each that holds.
local checks = {}

-- Logs the message as checked when the condition holds, and fails the script with it and the game's state when not
---@param bot ScriptBot
---@param condition any
---@param message string what holds, such as "the lobby has the focus"
function checks.expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:summarizeState())
  end
  bot:log("ok: " .. message)
end

return checks
