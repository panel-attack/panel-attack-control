--- Play a CPU through the state-based CPU's situations and every variation of each
--- Prints, per variation, whether it lived, the frames it lasted and the block it cleared, then how many variations passed.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg filter  A fragment of a situation's name
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local CpuSituations = require("common.tests.engine.CpuSituations")
local situations = require("common.tests.engine.StateBasedCPUSituations")

return function(bot)
  local name = bot:getArg("cpu")
  local filter = bot:getArg("filter", "")
  bot:log(string.format("%s through its situations, level %d", name, CpuSituations.LEVEL))
  quietLogging.runQuietly(function()
    for _, situation in ipairs(situations) do
      if string.find(situation.name, filter, 1, true) then
        local lived, played = 0, 0
        for _, variation in ipairs(CpuSituations.variations(situation)) do
          local result = CpuSituations.play(name, variation)
          played = played + 1
          lived = lived + (result.passed and 1 or 0)
          local landings = {}
          for index, at in ipairs(result.landings) do
            landings[index] = at .. "+" .. tostring(result.answeredIn[index] or "never")
          end
          bot:log("         score " .. result.score .. ", first break took " .. tostring(result.firstBreakTook) .. ", landings "
                  .. table.concat(landings, " "))
          bot:log(string.format("  %-6s %-5s %5d frames  block=%4d landed=%s broke=%s  %s", result.passed and "pass" or "FAIL",
                                result.alive and "lived" or "died", result.frames, result.garbageCleared, tostring(result.landedAt),
                                tostring(result.brokeAt), variation.name))
        end
        bot:log(string.format("%s: %s passed %d of %d", situation.name, name, lived, played))
      end
    end
  end)
end
