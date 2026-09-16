-- What the CPU measurement commands share: reading their numbers, the seeds and patterns they play,
-- the puzzles they score against, and the quiet logging their runs need
local HeadlessMission = require("client.src.debug.HeadlessMission")
local logger = require("common.lib.logger")

local cpuRun = {}

-- every runner's seeds start here, so a game with the same index is the same game in any of them
local FIRST_SEED = 20260826
local SEED_STEP = 101

---A number the command was given, or the default when it was not; anything else fails the command.
---@param bot ScriptBot
---@param name string
---@param default number
---@return number
function cpuRun.number(bot, name, default)
  local value = bot:arg(name)
  if value == nil then
    return default
  end
  local number = tonumber(value)
  if not number then
    bot:fail("--" .. name .. " must be a number, got " .. value)
  end

  return number --[[@as number]]
end

---The seed of a run's nth game.
---@param index integer
---@return integer
function cpuRun.seed(index)
  return FIRST_SEED + index * SEED_STEP
end

---The missions a run plays: every one whose name, set or tier contains the filter, or all of them
---when the command was given none. A filter that matches nothing fails the command rather than
---quietly scoring a CPU against an empty suite.
---@param bot ScriptBot
---@param filter string?
---@return table[] missions
function cpuRun.missionsMatching(bot, filter)
  local missions = HeadlessMission.all()
  if not filter then
    return missions
  end

  local kept = {}
  for _, mission in ipairs(missions) do
    -- a fragment of a puzzle's name counts too, so one board of a tier can be run on its own
    if mission.name == filter or string.find(mission.name, filter, 1, true)
    or string.find(mission.set, filter, 1, true)
    or string.find(mission.tier, filter, 1, true) then
      kept[#kept + 1] = mission
    end
  end
  if #kept == 0 then
    bot:fail("no mission matches " .. filter)
  end

  return kept
end

---A run's tally, a line per name in name order.
---@param bot ScriptBot
---@param tally table<string, {solved: integer, attempted: integer}>
---@param title string
function cpuRun.reportTally(bot, tally, title)
  local names = {}
  for name in pairs(tally) do
    names[#names + 1] = name
  end
  table.sort(names)

  bot:log(title)
  for _, name in ipairs(names) do
    bot:log(string.format("  %-52s %2d/%2d", name, tally[name].solved, tally[name].attempted))
  end
end

---The attack settings the training menu builds for its named patterns: a volley of fifty blocks,
---one a frame, after a delay, repeated after a longer one. Shared, so that the command which traces
---a training game plays the same pattern as the command which scored it - a trace that explains a
---score it did not actually measure is worth less than no trace at all.
---@param width integer
---@param height integer
---@return table
function cpuRun.trainingPattern(width, height)
  local attackPatterns = {}
  for i = 1, 50 do
    attackPatterns[#attackPatterns + 1] = {width = width, height = height, startTime = i, metal = false, chain = false, endsChain = false}
  end

  return {delayBeforeStart = 150, delayBeforeRepeat = 900, attackPatterns = attackPatterns}
end

---Runs fn with the logger at WARN, since the engine's per frame chatter would bury a run's report,
---and puts the level back however fn ends.
---@param fn fun()
function cpuRun.quietly(fn)
  local level = logger.logLevel
  logger.setLogLevel(logger.levels.WARN)
  local ok, message = pcall(fn)
  logger.setLogLevel(level)
  if not ok then
    error(message, 0)
  end
end

return cpuRun
