--- Film a CPU and the recorded solution playing a mission, frame by frame
--- PNG frames and a decisions.txt per line, under cpuFilm/ in the save folder; the solution is filmed once and kept.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required mission  Every mission whose name contains this text
local cpuFilm = require("tools.panelAttackControlRuntime.scripts.cpu.cpuFilm")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")

return function(bot)
  local id = bot:arg("cpu")
  bot:log(id .. " = common/engine/computerPlayers/" .. id)

  local filmed
  quietLogging.quietly(function()
    filmed = cpuFilm.run(id, bot:arg("mission"))
  end)
  if #filmed == 0 then
    bot:fail("no mission matches " .. bot:arg("mission"))
  end

  bot:log("frames written under " .. love.filesystem.getSaveDirectory())
  for _, entry in ipairs(filmed) do
    bot:log(string.format("  %s  %s  %d frames, %d panels left", entry.attempt.reason, entry.mission,
                          entry.frames, entry.attempt.panelsLeft))
    bot:log("    " .. entry.directory)
    local swaps = {}
    for _, frame in ipairs(entry.swaps) do
      swaps[#swaps + 1] = tostring(frame)
    end
    bot:log("    swap frames: " .. table.concat(swaps, " "))
  end
end
