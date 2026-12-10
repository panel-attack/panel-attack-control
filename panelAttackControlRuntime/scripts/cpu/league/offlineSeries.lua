--- Play a league series offline: every game on a seed of its own, the champion on the left and then on the right in turn, until a
--- sequential probability ratio test on the contender's score decides it, checked after every game. Both seats of a seed draw the
--- same panels, so a seed is never played twice: it would be the same game again rather than more evidence.
--- Each game is appended to the result file as it ends, "<seed> <champion seat> <champion|contender|draw>", for the league to score.
--- @required champion  The champion's folder under common/engine/computerPlayers
--- @required contender  The contender's folder under common/engine/computerPlayers
--- @required out  The result file, absolute; emptied first
--- @required seed  The first game's seed; each game after follows it in steps of 101
--- @arg elo0  The Elo the contender is no stronger than when the test rejects it, 0 by default
--- @arg elo1  The Elo the contender is at least that stronger when the test accepts it, 50 by default
--- @arg alpha  The chance of accepting a contender that is really at elo0, 0.05 by default
--- @arg beta  The chance of rejecting a contender that is really at elo1, 0.05 by default
--- @arg games  How many games end it whatever the score, 400 by default
--- @arg frames  The longest a game may run before it is a draw, 36000 by default
--- @arg level  The level both play at, 10 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")
local Sprt = require("tools.panelAttackControlRuntime.scripts.cpu.sprt")

local SEED_STEP = 101
-- A game's score for the contender, by who won it.
local CONTENDER_SCORE = {contender = 1, draw = 0.5, champion = 0}

---@param outcome string the side HeadlessMatch says won, or draw
---@param championSeat string
---@return string winner by role
local function toWinnerRole(outcome, championSeat)
  if outcome == "draw" then
    return "draw"
  end

  return outcome == championSeat and "champion" or "contender"
end

return function(bot)
  local champion = bot:getArg("champion")
  local contender = bot:getArg("contender")
  local out = bot:getArg("out")
  local firstSeed = cpuRun.getNumberArg(bot, "seed", 0)
  local test = Sprt.new({elo0 = cpuRun.getNumberArg(bot, "elo0", 0), elo1 = cpuRun.getNumberArg(bot, "elo1", 50),
                        alpha = cpuRun.getNumberArg(bot, "alpha", 0.05), beta = cpuRun.getNumberArg(bot, "beta", 0.05)})
  local maxGames = cpuRun.getNumberArg(bot, "games", 400)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 36000)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  if maxGames % 2 ~= 0 then
    bot:fail("--games must be even: each seat is played as often")
  end

  bot:log(string.format("%s against %s offline at level %d, until SPRT elo %g/%g decides or %d games", champion, contender,
                        level, test.elo0, test.elo1, maxGames))
  local file = assert(io.open(out, "w"))
  quietLogging.runQuietly(function()
    local wins = {champion = 0, contender = 0, draw = 0}
    local started = love.timer.getTime()
    local played, scored = 0, 0
    local verdict = nil
    while played < maxGames and not verdict do
      local seed = firstSeed + played * SEED_STEP
      local seat = played % 2 == 0 and "left" or "right"
      local left, right = champion, contender
      if seat == "right" then
        left, right = contender, champion
      end
      local winner = toWinnerRole(HeadlessMatch.play(left, right, seed, maxFrames, level), seat)
      wins[winner] = wins[winner] + 1
      file:write(string.format("%d %s %s\n", seed, seat, winner))
      file:flush()
      played = played + 1
      scored = scored + CONTENDER_SCORE[winner]
      verdict = test:getVerdict(scored, 0, played - scored)
    end
    bot:log(string.format("%s %d, %s %d, %d drawn over %d games, %s at LLR %.2f (%.0fs)", champion, wins.champion, contender,
                          wins.contender, wins.draw, played, verdict or "undecided", test:getLogLikelihoodRatio(scored, 0, played - scored),
                          love.timer.getTime() - started))
  end)
  file:close()
end
