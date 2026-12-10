local class = require("common.lib.class")

-- A sequential probability ratio test on a challenger's score, for stopping a series of games as soon as it has said
-- whether the challenger is elo1 stronger than its opponent or no stronger than elo0.
--
-- Each game is a draw from a score of 1 for a win, 0 for a loss and a half for a draw, and the two hypotheses are the
-- challenger's expected score at elo0 and at elo1 on the logistic Elo curve. The log likelihood ratio adds ln(s1 / s0)
-- for a win and ln((1 - s1) / (1 - s0)) for a loss, a draw half of each: exact for a series without draws, and never
-- divided by a variance that a short one-sided series has not got yet. The series stops when the ratio leaves the
-- bounds Wald's test sets from the two error rates.

---@class Sprt
---@field elo0 number
---@field elo1 number
---@field alpha number the chance of accepting a challenger that is really at elo0
---@field beta number the chance of rejecting a challenger that is really at elo1
---@field lower number ln(beta / (1 - alpha)): at or below it the challenger is rejected
---@field upper number ln((1 - beta) / alpha): at or above it the challenger is accepted
---@overload fun(settings: {elo0: number, elo1: number, alpha: number, beta: number}): Sprt
local Sprt = class(
  ---A test of elo0 against elo1 at the given error rates.
  ---@param self Sprt
  ---@param settings {elo0: number, elo1: number, alpha: number, beta: number}
  function(self, settings)
    self.elo0, self.elo1, self.alpha, self.beta = settings.elo0, settings.elo1, settings.alpha, settings.beta
    self.lower = math.log(settings.beta / (1 - settings.alpha))
    self.upper = math.log((1 - settings.beta) / settings.alpha)
  end
)

---The expected score of a player the given Elo stronger than its opponent.
---@param elo number
---@return number
local function getExpectedScore(elo)
  return 1 / (1 + 10 ^ (-elo / 400))
end

---The log likelihood ratio of elo1 over elo0 for a series.
---@param wins integer
---@param draws integer
---@param losses integer
---@return number
function Sprt:getLogLikelihoodRatio(wins, draws, losses)
  local s0, s1 = getExpectedScore(self.elo0), getExpectedScore(self.elo1)
  local onWin, onLoss = math.log(s1 / s0), math.log((1 - s1) / (1 - s0))

  return (wins + draws / 2) * onWin + (losses + draws / 2) * onLoss
end

---What the series says so far: accepted when the challenger is shown elo1 stronger, rejected when shown no stronger than
---elo0, and nil while it has not said either.
---@param wins integer
---@param draws integer
---@param losses integer
---@return "accepted"|"rejected"|nil
function Sprt:getVerdict(wins, draws, losses)
  local ratio = self:getLogLikelihoodRatio(wins, draws, losses)
  if ratio >= self.upper then
    return "accepted"
  elseif ratio <= self.lower then
    return "rejected"
  end

  return nil
end

return Sprt
