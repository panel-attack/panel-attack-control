--- Count how many of every shipped puzzle a CPU solves, set by set
--- Every puzzle file the game ships, not only the missions, with the CPU's default configuration.
--- @required cpu  A folder under common/engine/computerPlayers
local puzzleStudy = require("client.src.debug.puzzleStudy")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

return function(bot)
  local cpuName = bot:getArg("cpu")
  local solved, total, bySet
  quietLogging.runQuietly(function()
    solved, total, bySet = puzzleStudy.benchmark(cpuName)
  end)
  bot:log(string.format("%s solved %d / %d", cpuName, solved, total))

  local names = {}
  for name in pairs(bySet) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    bot:log(string.format("  %3d/%3d  %s", bySet[name][1], bySet[name][2], name))
  end
end
