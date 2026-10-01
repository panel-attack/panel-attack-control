--- Play CPU difficulties against each other, every pair over a set of seeds, and fit an Elo to every game
--- Each pair is a Modem at one difficulty against a copy of it at the other, so no CPU plays itself. A game that reaches
--- the frame limit counts as a draw and is reported. The ratings are fitted to all games at once, so each one rests on
--- every opponent a difficulty met, with one difficulty pinned to an anchor.
--- @required difficulties  The difficulties to play, names from Difficulty.NAMES separated by commas
--- @arg cpu  The CPU, a folder under common/engine/computerPlayers, Modem by default
--- @arg copy  A second folder of the same CPU to seat opposite it, ModemFull by default
--- @arg seeds  How many seeds each pair plays, 20 by default
--- @arg frames  The longest a game may run, 21600 (six minutes) by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg level  The level both play at, 10 by default
--- @arg anchor  The difficulty whose rating is pinned, gold by default
--- @arg rating  The rating it is pinned to, 1400 by default
--- @arg stacks  An absolute file to write one tab separated line per stack to, how each side played
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local stackStyle = require("tools.panelAttackControlRuntime.scripts.cpu.stackStyle")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local HeadlessMatch = require("client.src.debug.HeadlessMatch")

-- rounds of the rating fit; each moves every rating toward what its games say, and it settles long before this
local FIT_ROUNDS = 2000

---Ratings that best explain the scores, by Elo's expected score, with the anchor held at its rating.
---@param names string[]
---@param games {a: string, b: string, score: number}[] score is a's: 1, 0.5 or 0
---@param anchor string
---@param anchorRating number
---@return table<string, number>
local function fitRatings(names, games, anchor, anchorRating)
  local ratings = {}
  for _, name in ipairs(names) do
    ratings[name] = anchorRating
  end
  for _ = 1, FIT_ROUNDS do
    local pull = {}
    for _, name in ipairs(names) do
      pull[name] = 0
    end
    for _, game in ipairs(games) do
      local expected = 1 / (1 + 10 ^ ((ratings[game.b] - ratings[game.a]) / 400))
      pull[game.a] = pull[game.a] + game.score - expected
      pull[game.b] = pull[game.b] - (game.score - expected)
    end
    for _, name in ipairs(names) do
      ratings[name] = ratings[name] + 4 * pull[name]
    end
    local shift = anchorRating - ratings[anchor]
    for _, name in ipairs(names) do
      ratings[name] = ratings[name] + shift
    end
  end

  return ratings
end

return function(bot)
  local names = {}
  for name in string.gmatch(bot:arg("difficulties"), "[^,]+") do
    names[#names + 1] = name
  end
  local cpu = bot:arg("cpu") or "Modem"
  local copy = bot:arg("copy") or "ModemFull"
  local seedCount = cpuRun.number(bot, "seeds", 20)
  local maxFrames = cpuRun.number(bot, "frames", 21600)
  local startIndex = cpuRun.number(bot, "start", 0)
  local level = cpuRun.number(bot, "level", 10)
  local anchor = bot:arg("anchor") or "gold"
  local anchorRating = cpuRun.number(bot, "rating", 1400)
  local stacksFile = bot:arg("stacks")
  local out = stacksFile and assert(io.open(stacksFile, "w"))

  bot:log(string.format("%s round robin of %s at level %d, %d seeds a pair, games up to %d frames", cpu,
                        table.concat(names, ", "), level, seedCount, maxFrames))

  quietLogging.quietly(function()
    local games, timedOut = {}, 0
    local started = love.timer.getTime()
    for i = 1, #names do
      for j = i + 1, #names do
        local wins, losses, draws = 0, 0, 0
        for offset = 1, seedCount do
          local seed = cpuRun.seed(startIndex + offset)
          -- which folder plays which difficulty alternates by seed, so neither copy carries one side
          local swapped = offset % 2 == 0
          local leftName, rightName = names[i], names[j]
          if swapped then
            leftName, rightName = rightName, leftName
          end
          local tallies = {stackStyle.newTally(), stackStyle.newTally()}
          local winner = HeadlessMatch.play(cpu, copy, seed, maxFrames, level, {left = leftName, right = rightName},
                                            function(match)
            for side, stack in ipairs(match.stacks) do
              if not stack:game_ended() then
                stackStyle.tallyFrame(tallies[side], stack)
              end
            end
          end)
          local leftScore = winner == "left" and 1 or (winner == "right" and 0 or 0.5)
          if winner == "draw" and tallies[1].frames >= maxFrames then
            timedOut = timedOut + 1
          end
          local score = swapped and 1 - leftScore or leftScore
          games[#games + 1] = {a = names[i], b = names[j], score = score}
          if score == 1 then
            wins = wins + 1
          elseif score == 0 then
            losses = losses + 1
          else
            draws = draws + 1
          end
          if out then
            local game = string.format("%d:%s-vs-%s:%s", seed, leftName, rightName, winner)
            out:write(stackStyle.line(tallies[1], game, leftName) .. "\n")
            out:write(stackStyle.line(tallies[2], game, rightName) .. "\n")
            out:flush()
          end
        end
        bot:log(string.format("%s vs %s: %d-%d-%d", names[i], names[j], wins, losses, draws))
      end
    end
    if out then
      out:close()
    end

    local ratings = fitRatings(names, games, anchor, anchorRating)
    bot:log(string.format("%d games, %d reached the %d frame limit (%.0fs)", #games, timedOut, maxFrames,
                          love.timer.getTime() - started))
    for _, name in ipairs(names) do
      bot:log(string.format("  %s %.0f", name, ratings[name]))
    end
  end)
end
