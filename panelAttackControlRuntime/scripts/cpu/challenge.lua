--- Measure how far a CPU gets through challenge mode on a number of continues
--- Plays the game's own stages for a difficulty in order: a stage lost costs a continue and is played again on a new seed, and the run ends when the last stage is beaten or the continues are spent. The same arguments play the same run every time. Each game's line carries what held the stack up at the ceiling, its panels and its attack, and every game's measurements, with a snapshot of each death, go to challenge.json in the results folder. Each game there carries the md5 of the CPU's confirmed inputs and its think time, so two checkouts' sweeps compare game by game with cpu/compareSweeps.py challenge.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg difficulty  Which challenge difficulty to play, 1 to 8, 6 by default: the first played at level 10
--- @arg continues  How many continues the run may spend, 10 by default
--- @arg frames  The longest one game may run before it counts as lost, 36000 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
--- @arg seeds  Set to play every stage on this many seeds instead and print each stage's wins: no continues, and the same seeds for every CPU
--- @arg close  The cover in frames at or under which a topped-out frame counts as a close call, 10 by default
--- @arg replays  Set to lost to save each game lost as a replay under this identity's replays folder, or all for every game; each saved game logs its replay's path and the trace command that plays it again
local challengeMeter = require("tools.panelAttackControlRuntime.scripts.cpu.challengeMeter")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ChallengeMode = require("client.src.ChallengeMode")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local tableUtils = require("common.lib.tableUtils")
local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")
local ReplayV3 = require("common.data.ReplayV3")
local consts = require("common.engine.consts")
local fileUtils = require("client.src.FileUtils")
local json = require("common.lib.dkjson")

---@class ChallengeGameResult : table what challengeMeter:report measured, besides these
---@field stage integer
---@field seed integer
---@field outcome "won"|"lost"|"tied"|"timed out" a tie is both dying on one frame, which the client replays for free
---@field won boolean
---@field frames integer
---@field toppedOut integer frames the stack stood topped out
---@field worstMillis number
---@field thinkSeconds number what the CPU's thinking cost over the whole game, wall clock
---@field inputs string md5 of the CPU stack's confirmed input stream: two CPUs that played a game alike print the same
---@field replayPath string? where the game was written as a replay, when it was

---Writes a challenge game as a replay the game's replay browser lists, and returns where it went.
---@param match Match
---@param name string
---@param seed integer
---@param stage table
---@return string path
local function saveReplay(match, name, seed, stage)
  local replay = match:createNewReplay()
  replay:setDuration(match.clock)
  replay:setTimestamp(os.time())
  replay.metadata.gameModeName = "challenge"
  replay.metadata.stacks[1] = {
    stackIndex = 1,
    renderIndex = 1,
    characterId = consts.RANDOM_CHARACTER_SPECIAL_VALUE,
    panelId = "",
    name = string.format("%s-stage%d-seed%d", name, stage.index, seed),
    publicId = -1,
    wins = 0,
    level = stage.playerLevel,
  }
  ReplayV3.finalizeReplay(match, replay)
  fileUtils.saveReplay(replay)

  return love.filesystem.getSaveDirectory() .. "/" .. replay:generatePath("/") .. "/" .. replay:generateFileName() .. ".json"
end

---One game against one stage, wired the way the client wires it: the stage's attack pattern sends
---at the CPU, and what the CPU sends wears the stage's health down.
---@param name string
---@param seed integer
---@param stage table a stage as ChallengeMode builds it
---@param maxFrames integer
---@param closeCover integer
---@param replays string? "lost" to save the game as a replay when it is lost, "all" to save it whatever its result
---@return ChallengeGameResult
local function play(name, seed, stage, maxFrames, closeCover, replays)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
  stack:setMaxRunsPerFrame(1)
  local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
  match:addTarget(challenger, stack)
  match:addTarget(stack, challenger)
  match:start()
  local player = ComputerPlayer.load(name, stack, match)
  match.computerPlayers[1] = player

  local meter = challengeMeter.new(stack, challenger, closeCover)
  local outcome = "timed out"
  for _ = 1, maxFrames do
    HeadlessMatch.runFrame(match)
    meter:measure()
    if match:hasEnded() then
      local winners = match:getWinners()
      outcome = not tableUtils.contains(winners, stack) and "lost" or #winners == 1 and "won" or "tied"
      break
    end
  end
  local result = meter:report(outcome == "lost" or outcome == "tied")
  result.stage, result.seed, result.outcome, result.won = stage.index, seed, outcome, outcome == "won"
  result.frames, result.worstMillis = meter.frames, player.thinkBudget:worst() * 1000
  result.thinkSeconds = player.thinkBudget.totalCharged
  result.inputs = love.data.encode("string", "hex", love.data.hash("md5", table.concat(stack.confirmedInput)))
  if replays == "all" or (replays == "lost" and not result.won) then
    result.replayPath = saveReplay(match, name, seed, stage)
  end

  return result
end

---A game's measurements on one line, after what the line about it already says.
---@param result ChallengeGameResult
---@return string
local function formatMeasurements(result)
  return string.format("thin=%d close=%d low=%s long=%d stock=%d/%.0f gpm=%.1f recv=%.1f", result.thin, result.closeCalls,
                       result.lowestCover or "-", result.longestToppedOut, result.stock.min, result.stock.mean, result.gpm,
                       result.received)
end

---Logs how a game the stack lost ended: the cover of its last frames, oldest first, and the board it died on.
---@param bot ScriptBot
---@param result ChallengeGameResult
local function logDeath(bot, result)
  local death = result.death
  if death then
    bot:log(string.format("  %s on frame %d, stock %d, %d incoming; last frames %s", result.outcome, death.frame, death.stock,
                          death.incoming, death.protection))
    bot:log(death.board)
  end
end

---Logs where a saved game's replay went and the command that traces the game again.
---@param bot table
---@param result ChallengeGameResult
---@param name string
---@param difficulty integer
---@param stage table
---@param seed integer
local function logReproduction(bot, result, name, difficulty, stage, seed)
  if not result.replayPath then
    return
  end
  bot:log("  replay: " .. result.replayPath)
  bot:log(string.format("  trace: panelAttackControl --window=none cpu/trace/challenge --cpu=%s --difficulty=%d --stage=%d --seed=%d", name,
                        difficulty, stage.index, seed))
end

---Logs the run's totals over every game it played, and writes every game to challenge.json in the results folder.
---@param bot ScriptBot
---@param games ChallengeGameResult[]
---@param run table what the run was asked to play
local function report(bot, games, run)
  local summary = {games = #games, won = 0, lost = 0, tied = 0, ["timed out"] = 0, thin = 0, closeCalls = 0, gpm = 0,
                   frames = 0}
  for _, game in ipairs(games) do
    summary[game.outcome] = summary[game.outcome] + 1
    summary.thin, summary.closeCalls = summary.thin + game.thin, summary.closeCalls + game.closeCalls
    summary.lowestCover = game.lowestCover and math.min(summary.lowestCover or game.lowestCover, game.lowestCover)
                          or summary.lowestCover
    summary.gpm, summary.frames = summary.gpm + game.gpm / #games, summary.frames + game.frames / #games
  end
  bot:log(string.format("measured: %d lost, %d tied, %d timed out of %d games; thin=%d close=%d (cover <= %d) lowest cover %s; mean gpm %.1f, mean %.0f frames a game",
                        summary.lost, summary.tied, summary["timed out"], #games, summary.thin, summary.closeCalls,
                        run.closeCover, summary.lowestCover or "-", summary.gpm, summary.frames))

  local path = bot:getResultsPath("challenge.json")
  if path then
    run.summary, run.games = summary, games
    local file = assert(io.open(path, "w"))
    file:write(json.encode(run, {indent = true}))
    file:close()
  end
end

return function(bot)
  local name = bot:getArg("cpu")
  local difficulty = cpuRun.getNumberArg(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY)
  local continuesAllowed = cpuRun.getNumberArg(bot, "continues", cpuRun.CHALLENGE_CONTINUES)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 36000)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  local closeCover = cpuRun.getNumberArg(bot, "close", 10)
  cpuRun.applySwitches(bot)
  local replays = bot:getArg("replays", "")
  if replays ~= "" and replays ~= "lost" and replays ~= "all" then
    bot:fail("--replays must be lost or all")
  end
  replays = replays ~= "" and replays or nil
  if difficulty < 1 or difficulty > ChallengeMode.numDifficulties or difficulty % 1 ~= 0 then
    bot:fail("--difficulty must be a whole number from 1 to " .. ChallengeMode.numDifficulties)
  end

  -- the stage table is the client's own, read off the class: building the mode itself would seat a
  -- local player and open a battle room
  local stages = ChallengeMode.createStages(ChallengeMode, difficulty)
  bot:log(string.format("%s in challenge mode, difficulty %d, %d stages at level %d, %d continues", name, difficulty, #stages,
                        stages[1].playerLevel, continuesAllowed))
  local seeds = cpuRun.getNumberArg(bot, "seeds", 0)
  local run = {cpu = name, difficulty = difficulty, start = startIndex, frames = maxFrames, closeCover = closeCover}
  local played = {}
  if seeds > 0 then
    run.mode, run.seeds = "seeds", seeds
    quietLogging.runQuietly(function()
      local total = 0
      for _, stage in ipairs(stages) do
        local wins, frames = 0, 0
        for index = 1, seeds do
          local seed = cpuRun.getSeed(startIndex + index)
          local result = play(name, seed, stage, maxFrames, closeCover, replays)
          played[#played + 1] = result
          wins, frames = wins + (result.won and 1 or 0), frames + result.frames
          bot:log(string.format("game stage %d seed %d: %s in %d frames, toppedOut=%d %s", stage.index, seed, result.outcome,
                                result.frames, result.toppedOut, formatMeasurements(result)))
          logDeath(bot, result)
          logReproduction(bot, result, name, difficulty, stage, seed)
        end
        total = total + wins
        bot:log(string.format("stage %2d: won %d of %d, mean %.1fs a game", stage.index, wins, seeds, frames / seeds / 60))
      end
      report(bot, played, run)
      bot:log(string.format("%s difficulty %d: won %d of %d games over %d stages", name, difficulty, total, seeds * #stages, #stages))
    end)

    return
  end
  run.mode, run.continues = "continues", continuesAllowed
  quietLogging.runQuietly(function()
    local continues, games, totalFrames, worst, beaten = 0, 0, 0, 0, 0
    local started = love.timer.getTime()
    for _, stage in ipairs(stages) do
      local won = false
      while not won and continues <= continuesAllowed do
        games = games + 1
        local seed = cpuRun.getSeed(startIndex + games)
        local result = play(name, seed, stage, maxFrames, closeCover, replays)
        played[#played + 1] = result
        won = result.won
        totalFrames, worst = totalFrames + result.frames, math.max(worst, result.worstMillis)
        if not won then
          continues = continues + 1
        end
        local spent = continues > continuesAllowed and "no continues left" or "continues " .. continues
        bot:log(string.format("stage %2d seed %d: %s in %d frames (%.1fs), toppedOut=%d worst=%.1fms %s, %s", stage.index, seed,
                              result.outcome, result.frames, result.frames / 60, result.toppedOut, result.worstMillis,
                              formatMeasurements(result), spent))
        logDeath(bot, result)
        logReproduction(bot, result, name, difficulty, stage, seed)
      end
      if not won then
        break
      end
      beaten = beaten + 1
    end
    report(bot, played, run)
    local verdict = beaten == #stages and "cleared" or "stopped at stage " .. (beaten + 1)
    bot:log(string.format("%s difficulty %d: %s, %d of %d stages beaten, %d continues, %d games, %.1f minutes played, worst=%.1fms (%.0fs)",
                          name, difficulty, verdict, beaten, #stages, math.min(continues, continuesAllowed), games,
                          totalFrames / 3600, worst, love.timer.getTime() - started))
  end)
end
