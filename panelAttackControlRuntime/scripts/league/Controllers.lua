local inputManager = require("client.src.inputManager")

-- A league client plays on the machine somebody may be playing on, and every client hears every
-- controller plugged in: a challenger's presses on one host's set walked another host out of the lobby
-- into vs self and then quit it. A client driving its seat through the keyboard driver hears no pad.
local Controllers = {}

-- Drops every event from a physical controller for the rest of the run. Not for a script that drives
-- the pad itself, since the bot's pad presses arrive as the real controller's events.
function Controllers.ignore()
  for _, event in ipairs({"joystickpressed", "joystickreleased", "joystickaxis", "joystickhat", "joystickadded",
                          "gamepadpressed", "gamepadreleased", "gamepadaxis"}) do
    love[event] = function() end
  end
  inputManager.dPadToButtons = function() end
end

return Controllers
