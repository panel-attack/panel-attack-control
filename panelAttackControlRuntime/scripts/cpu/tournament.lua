--- Play two CPUs against each other over a set of seeds
--- Each seed is played twice with the sides swapped, so a starting board that favours one side cannot decide the result.
--- @required cpu  The challenger, a folder under common/engine/computerPlayers
--- @required opponent  The champion, a folder under common/engine/computerPlayers
--- @arg seeds  How many seeds to play, 5 by default
--- @arg frames  The longest a game may run, 7200 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg level  The level both play at, 10 by default
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local HeadlessMatch = require("client.src.debug.HeadlessMatch")

return function(bot)
  local challenger = bot:arg("cpu")
  local champion = bot:arg("opponent")
  local seedCount = cpuRun.number(bot, "seeds", 5)
  local maxFrames = cpuRun.number(bot, "frames", 7200)
  local startIndex = cpuRun.number(bot, "start", 0)
  local level = cpuRun.number(bot, "level", 10)
  cpuRun.switches(bot)

  bot:log(string.format("%s vs %s from common/engine/computerPlayers at level %d", challenger, champion, level))

  quietLogging.quietly(function()
    local wins, losses, draws = 0, 0, 0
    local started = love.timer.getTime()

    for offset = 1, seedCount do
      local seed = cpuRun.seed(startIndex + offset)
      -- challenger on the left, then the same seed with the sides swapped
      local asLeft = HeadlessMatch.play(challenger, champion, seed, maxFrames, level)
      local asRight = HeadlessMatch.play(champion, challenger, seed, maxFrames, level)

      for _, outcome in ipairs({{asLeft, "left"}, {asRight, "right"}}) do
        if outcome[1] == "draw" then
          draws = draws + 1
        elseif outcome[1] == outcome[2] then
          wins = wins + 1
        else
          losses = losses + 1
        end
      end

      bot:log(string.format("seed %d: challenger %s as left, %s as right", seed, asLeft, asRight))
    end

    bot:log(string.format("%s vs %s over %d games: %d wins, %d losses, %d draws (%.0fs)", challenger, champion,
                          seedCount * 2, wins, losses, draws, love.timer.getTime() - started))
  end)
end
