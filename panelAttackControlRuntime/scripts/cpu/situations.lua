--- Play a CPU through the Modem's situations and every variation of each
--- Prints, per variation, whether it lived, the frames it lasted and the block it cleared, then how many variations lived.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg filter  A fragment of a situation's name
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local CpuSituations = require("common.tests.engine.CpuSituations")
local situations = require("common.tests.engine.ModemSituations")

return function(bot)
  local name = bot:arg("cpu")
  local filter = bot:arg("filter", "")
  bot:log(string.format("%s through its situations, level %d", name, CpuSituations.LEVEL))
  quietLogging.quietly(function()
    for _, situation in ipairs(situations) do
      if string.find(situation.name, filter, 1, true) then
        local lived, played = 0, 0
        for _, variation in ipairs(CpuSituations.variations(situation)) do
          local result = CpuSituations.play(name, variation)
          played = played + 1
          lived = lived + (result.alive and 1 or 0)
          bot:log(string.format("  %-5s %5d frames  block=%4d landed=%d  %s", result.alive and "lived" or "DIED", result.frames,
                                result.garbageCleared, result.blocksLanded, variation.name))
        end
        bot:log(string.format("%s: %s lived %d of %d", situation.name, name, lived, played))
      end
    end
  end)
end
