--- Play two CPUs against each other over a set of seeds
--- Each seed is played once: both sides are dealt the same panels, so neither side is the better seat.
--- @required cpu  The challenger, a folder under common/engine/computerPlayers
--- @required opponent  The champion, a folder under common/engine/computerPlayers
--- @arg seeds  How many seeds to play, 5 by default
--- @arg frames  The longest a game may run, 7200 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg level  The level both play at, 10 by default
--- @arg difficulty  The challenger's difficulty, a name from Difficulty.NAMES; full strength when not given
--- @arg opponentDifficulty  The champion's difficulty, the same way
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
  local difficulties = {left = bot:arg("difficulty"), right = bot:arg("opponentDifficulty")}
  cpuRun.switches(bot)

  bot:log(string.format("%s (%s) vs %s (%s) from common/engine/computerPlayers at level %d", challenger,
                        difficulties.left or "full strength", champion, difficulties.right or "full strength", level))

  quietLogging.quietly(function()
    local wins, losses, draws = 0, 0, 0
    local started = love.timer.getTime()

    for offset = 1, seedCount do
      local seed = cpuRun.seed(startIndex + offset)
      local winner = HeadlessMatch.play(challenger, champion, seed, maxFrames, level, difficulties)
      local result = winner == "draw" and "draw" or (winner == "left" and "win" or "loss")
      if result == "draw" then
        draws = draws + 1
      elseif result == "win" then
        wins = wins + 1
      else
        losses = losses + 1
      end

      bot:log(string.format("seed %d: challenger %s", seed, result))
    end

    bot:log(string.format("%s vs %s over %d games: %d wins, %d losses, %d draws (%.0fs)", challenger, champion,
                          seedCount, wins, losses, draws, love.timer.getTime() - started))
  end)
end
