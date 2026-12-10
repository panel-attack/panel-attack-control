local Sprt = require("tools.panelAttackControlRuntime.scripts.cpu.sprt")

local function close(actual, expected)
  return math.abs(actual - expected) < 1e-9
end

local function testTheBoundsFollowFromTheTwoErrorRates()
  local test = Sprt.new({elo0 = 0, elo1 = 50, alpha = 0.05, beta = 0.05})
  assert(close(test.lower, math.log(0.05 / 0.95)), tostring(test.lower))
  assert(close(test.upper, math.log(0.95 / 0.05)), tostring(test.upper))
end

-- At elo0 0 and elo1 50 a win is worth ln(0.5715 / 0.5) and a loss ln(0.4285 / 0.5): twenty two straight wins stop short of
-- the upper bound of ln 19, and the twenty third crosses it.
local function testAChallengerThatWinsEveryGameIsAcceptedOnTheTwentyThird()
  local test = Sprt.new({elo0 = 0, elo1 = 50, alpha = 0.05, beta = 0.05})
  assert(test:getVerdict(22, 0, 0) == nil, tostring(test:getLogLikelihoodRatio(22, 0, 0)))
  assert(test:getVerdict(23, 0, 0) == "accepted", tostring(test:getLogLikelihoodRatio(23, 0, 0)))
end

local function testAChallengerThatLosesEveryGameIsRejectedOnTheTwentieth()
  local test = Sprt.new({elo0 = 0, elo1 = 50, alpha = 0.05, beta = 0.05})
  assert(test:getVerdict(0, 0, 19) == nil, tostring(test:getLogLikelihoodRatio(0, 0, 19)))
  assert(test:getVerdict(0, 0, 20) == "rejected", tostring(test:getLogLikelihoodRatio(0, 0, 20)))
end

-- A drawn game is half a win and half a loss.
local function testADrawCountsHalfAWinAndHalfALoss()
  local test = Sprt.new({elo0 = 0, elo1 = 50, alpha = 0.05, beta = 0.05})
  assert(close(test:getLogLikelihoodRatio(0, 2, 0), test:getLogLikelihoodRatio(1, 0, 1)), string.format("%f %f", test:getLogLikelihoodRatio(0, 2, 0), test:getLogLikelihoodRatio(1, 0, 1)))
end

-- Even play is the elo0 side of the question, so it leans towards rejecting.
local function testASeriesWonAndLostEvenlyLeansTowardsRejecting()
  local test = Sprt.new({elo0 = 0, elo1 = 50, alpha = 0.05, beta = 0.05})
  assert(test:getLogLikelihoodRatio(10, 0, 10) < 0, tostring(test:getLogLikelihoodRatio(10, 0, 10)))
end

testTheBoundsFollowFromTheTwoErrorRates()
testAChallengerThatWinsEveryGameIsAcceptedOnTheTwentyThird()
testAChallengerThatLosesEveryGameIsRejectedOnTheTwentieth()
testADrawCountsHalfAWinAndHalfALoss()
testASeriesWonAndLostEvenlyLeansTowardsRejecting()
