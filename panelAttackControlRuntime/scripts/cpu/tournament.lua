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
--- @arg stacks  An absolute file to write one tab separated line per stack to, how each side played, and the mean rows each
---               side held to the log
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local stackStyle = require("tools.panelAttackControlRuntime.scripts.cpu.stackStyle")
local HeadlessMatch = require("client.src.debug.HeadlessMatch")

return function(bot)
  local challenger = bot:arg("cpu")
  local champion = bot:arg("opponent")
  local seedCount = cpuRun.number(bot, "seeds", 5)
  local maxFrames = cpuRun.number(bot, "frames", 7200)
  local startIndex = cpuRun.number(bot, "start", 0)
  local level = cpuRun.number(bot, "level", 10)
  local difficulties = {left = bot:arg("difficulty"), right = bot:arg("opponentDifficulty")}
  local stacksPath = bot:arg("stacks")
  cpuRun.switches(bot)

  bot:log(string.format("%s (%s) vs %s (%s) from common/engine/computerPlayers at level %d", challenger,
                        difficulties.left or "full strength", champion, difficulties.right or "full strength", level))

  quietLogging.quietly(function()
    local wins, losses, draws = 0, 0, 0
    local started = love.timer.getTime()
    local out = stacksPath and assert(io.open(stacksPath, "w"))
    local rows, frames = {0, 0}, {0, 0}

    for offset = 1, seedCount do
      local seed = cpuRun.seed(startIndex + offset)
      local tallies = out and {stackStyle.newTally(), stackStyle.newTally()}
      local onFrame = tallies and function(match)
        for side, stack in ipairs(match.stacks) do
          if not stack:game_ended() then
            stackStyle.tallyFrame(tallies[side], stack)
          end
        end
      end
      local winner = HeadlessMatch.play(challenger, champion, seed, maxFrames, level, difficulties, onFrame)
      local result = winner == "draw" and "draw" or (winner == "left" and "win" or "loss")
      if result == "draw" then
        draws = draws + 1
      elseif result == "win" then
        wins = wins + 1
      else
        losses = losses + 1
      end

      bot:log(string.format("seed %d: challenger %s", seed, result))
      if tallies then
        local game = string.format("%d:%s-vs-%s:%s", seed, challenger, champion, result)
        out:write(stackStyle.line(tallies[1], game, challenger) .. "\n")
        out:write(stackStyle.line(tallies[2], game, champion) .. "\n")
        out:flush()
        for side = 1, 2 do
          rows[side], frames[side] = rows[side] + tallies[side].rows, frames[side] + tallies[side].frames
        end
      end
    end

    bot:log(string.format("%s vs %s over %d games: %d wins, %d losses, %d draws (%.0fs)", challenger, champion,
                          seedCount, wins, losses, draws, love.timer.getTime() - started))
    if out then
      out:close()
      bot:log(string.format("mean rows held a frame: %s %.2f, %s %.2f", challenger, rows[1] / math.max(1, frames[1]), champion,
                            rows[2] / math.max(1, frames[2])))
    end
  end)
end
