--- Measure update time, memory and the hottest functions of a fixed set of scenarios, for comparing one run with the last
--- Plays the engine's 10-minute replay and one CPU match headless, walks verify/screenTour's menus, and plays Vs Self on a
--- fixed seed with nobody pressing anything on each built-in stage. Each scenario records its update time per frame (p50,
--- p99 and max in ms), the Lua heap after a full collection before and after it (MB), the process footprint after it
--- (MB) and the functions jit.profile sampled most inside its updates. With --window=none nothing is drawn, so drawing is
--- not measured. Writes the scenarios as JSON for regressionChecks/perfRegressions.py to compare.
--- @arg out  An absolute JSON file to write, perf.json in the results folder by default
--- @arg only  Run only the scenarios whose name contains this text
--- @arg cpu  The computer player of the CPU match, DummyCpu by default
--- @arg repeats  How many times the replay, the CPU match and each Vs Self match are timed, 3 by default; the play with
---   the median p99 is kept, and one more is sampled
--- @arg matchFrames  How many frames each Vs Self match is measured for, 1200 by default
local FrameTimeRecorder = require("tools.panelAttackControlRuntime.scripts.perf.FrameTimeRecorder")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local screenTour = require("tools.panelAttackControlRuntime.scripts.verify.screenTour")
local computerPlayerModule = require("common.engine.computerPlayers.computerPlayer")
local StackReplayTestingUtils = require("common.tests.engine.StackReplayTestingUtils")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local FORMAT_VERSION = 1
local TEN_MINUTE_REPLAY = "common/tests/engine/replays/10min-v046-2022-07-25-00-23-46-Geminorum-L10-vs-Zyza-L10-Casual-P1wins.txt"
local BUILT_IN_STAGES = "client/assets/default_data/stages"
-- the panel seed of the CPU match and every Vs Self match
local SEED = 1
local CPU_LEVEL = 10
-- two minutes, longer than a CPU at level 10 lasts against itself, so its match ends rather than being cut
local CPU_MATCH_FRAMES = 60 * 120
-- a replay that stopped ending would otherwise never let the run finish; the replay is 10 minutes long
local REPLAY_FRAME_LIMIT = 60 * 60 * 15
local STARTUP_SETTLE_FRAMES = 120
-- How often a scenario's sampled play is sampled. It gathers over a thousand samples from the replay but only dozens from
-- a Vs Self match, whose updates are a fraction of each frame. Every 1ms stalled the game for good about once in ten
-- plays: the timer counts the CPU time of every thread, and the main thread spent all of its time taking the signals.
local SAMPLE_MILLIS = 10
local QUIT = {}

---@class PerfScenario
---@field name string
---@field kind "headless"|"client"
---@field updateMs {frames: integer, p50: number, p99: number, max: number, mean: number}
---@field memoryMB {luaBefore: number, luaAfter: number, luaGrowth: number, footprintAfter: number?}
---@field samples integer
---@field topFunctions {name: string, share: number}[]
---@field vmStates {name: string, share: number}[]

---The ids of the stages the game ships with, by their folder's name.
---@return string[]
local function listBuiltInStageIds()
  local ids = {}
  local folders = love.filesystem.getDirectoryItems(BUILT_IN_STAGES)
  table.sort(folders)
  for _, folder in ipairs(folders) do
    local text = love.filesystem.read(BUILT_IN_STAGES .. "/" .. folder .. "/config.json")
    local id = text and string.match(text, '"id"%s*:%s*"([^"]+)"')
    if id then
      ids[#ids + 1] = id
    end
  end

  return ids
end

---Assembles a scenario's entry from its frame times, its recorder's samples and the memory read around it.
---@param name string
---@param kind "headless"|"client"
---@param updateMs {frames: integer, p50: number, p99: number, max: number, mean: number}
---@param recorder FrameTimeRecorder
---@param luaBefore number
---@return PerfScenario
local function buildScenarioEntry(name, kind, updateMs, recorder, luaBefore)
  local luaAfter = FrameTimeRecorder.measureSettledLuaHeapMB()
  local sampleSummary = recorder:summarizeSamples()

  return {
    name = name,
    kind = kind,
    updateMs = updateMs,
    memoryMB = {luaBefore = luaBefore, luaAfter = luaAfter, luaGrowth = luaAfter - luaBefore,
                footprintAfter = FrameTimeRecorder.measureFootprintMB()},
    samples = sampleSummary.samples,
    topFunctions = sampleSummary.topFunctions,
    vmStates = sampleSummary.vmStates,
  }
end

---Plays a scenario `repeats` times unsampled and keeps the play with the median p99, so one disturbed play does not
---decide the run, then once more sampled for its hottest functions, whose frame times are dropped. The timed plays go
---without the sampler so its signals add nothing to their frames. The heap after is read once all plays are done.
---@param name string
---@param kind "headless"|"client"
---@param repeats integer
---@param playOnce fun(recorder: FrameTimeRecorder) plays the scenario once, measuring its frames through the recorder
---@return PerfScenario
local function measureScenario(name, kind, repeats, playOnce)
  local luaBefore = FrameTimeRecorder.measureSettledLuaHeapMB()
  local recorder = FrameTimeRecorder()
  local plays = {}
  for _ = 1, repeats do
    playOnce(recorder)
    plays[#plays + 1] = recorder:takeFrameStats()
    collectgarbage("collect")
  end
  recorder:startSampling(SAMPLE_MILLIS)
  local ok, message = pcall(playOnce, recorder)
  recorder:stopSampling()
  if not ok then
    error(message, 0)
  end
  recorder:takeFrameStats()
  table.sort(plays, function(a, b)
    return a.p99 < b.p99
  end)

  return buildScenarioEntry(name, kind, plays[math.ceil(#plays / 2)], recorder, luaBefore)
end

---@param recorder FrameTimeRecorder
local function playTenMinuteReplay(recorder)
  local match = StackReplayTestingUtils:setupReplayWithPath(TEN_MINUTE_REPLAY)
  local frames = 0
  while not match:hasEnded() do
    frames = frames + 1
    if frames > REPLAY_FRAME_LIMIT then
      error("the 10-minute replay did not end within " .. REPLAY_FRAME_LIMIT .. " frames", 0)
    end
    recorder:measure(function()
      match:run()
    end)
  end
end

---A one-stack Vs Self match with a computer player pressing for the stack, seated the way the checkout seats one: a
---checkout with ComputerPlayer.load asks it through the match, an older one is run by hand before each frame.
---@param cpu string
---@return fun(recorder: FrameTimeRecorder)
local function makeCpuMatchPlayer(cpu)
  return function(recorder)
    -- an older checkout's module sets the global instead of returning the class
    local ComputerPlayer = type(computerPlayerModule) == "table" and computerPlayerModule or rawget(_G, "ComputerPlayer")
    local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_VS_SELF)
    local match = Match(GeneratorSource(SEED, true), mode.matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(CPU_LEVEL), false, "controller")
    stack:setMaxRunsPerFrame(1)
    match:addTarget(stack, stack)
    match:start()
    local runByHand
    if ComputerPlayer.load then
      ---@type table a checkout without a computer player has no field for them
      local cpuMatch = match
      cpuMatch.computerPlayers[1] = ComputerPlayer.load(cpu, stack, match)
    else
      -- the older class only knows DummyCpu, whose one config is DummyConfig
      runByHand = ComputerPlayer(cpu, "DummyConfig", stack)
    end
    for _ = 1, CPU_MATCH_FRAMES do
      recorder:measure(function()
        if runByHand then
          runByHand:run(stack)
        end
        match:run()
      end)
      if match:hasEnded() then
        break
      end
    end
  end
end

---Times every GAME:update while `during` runs, through the recorder, with a match advancing one frame per update.
---@param recorder FrameTimeRecorder
---@param during fun()
local function measureGameUpdates(recorder, during)
  local update = GAME.update
  GAME.update = function(game, dt)
    -- A match scene runs as many frames as the time since the match started calls for, so on a busy machine one update
    -- would run several and a match nobody plays would top out before it is measured. Its start is kept a second
    -- after the frames it has run, so each update runs one.
    -- there is no active scene during a transition
    local scene = game.navigationStack:getActiveScene()
    local frameInfo = scene and scene.frameInfo
    if frameInfo and frameInfo.startTime then
      frameInfo.startTime = love.timer.getTime() - frameInfo.frameCount / 60 + 1
    end
    recorder:measure(function()
      update(game, dt)
    end)
  end
  local ok, message = pcall(during)
  GAME.update = nil
  if not ok then
    error(message, 0)
  end
end

---Runs verify/screenTour in this game with its photographs left out and its quit handed back here, then aborts the
---Vs Self match it ends in and returns to the main menu.
---@param bot ScriptBot
local function runScreenTour(bot)
  local tourBot = setmetatable({
    takeShot = function()
    end,
    quit = function(_, status)
      error({[QUIT] = status or 0}, 0)
    end,
  }, {__index = bot})
  local ok, result = pcall(screenTour, tourBot)
  if not ok and not (type(result) == "table" and result[QUIT] == 0) then
    error(type(result) == "table" and ("verify/screenTour quit with status " .. tostring(result[QUIT])) or result, 0)
  end
  menus.abortMatch(bot, "CharacterSelectVsSelfScene")
  menus.leaveSetup(bot, "CharacterSelectVsSelfScene")
  menus.waitForMainMenu(bot)
end

---Plays Vs Self on a stage with the panel seed fixed and nobody pressing anything, measures matchFrames frames of the
---match from when its scene opens, then aborts it and returns to the main menu.
---@param bot ScriptBot
---@param recorder FrameTimeRecorder
---@param stageId string
---@param matchFrames integer
local function playVsSelf(bot, recorder, stageId, matchFrames)
  local characterIds = shallowcpy(visibleCharacters)
  table.sort(characterIds)
  GAME.localPlayer:setCharacter(characterIds[1])
  GAME.localPlayer:setStage(stageId)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  -- the match's panel seed comes from math.random
  math.randomseed(SEED)
  love.math.setRandomSeed(SEED)
  if not menus.readyUp(bot, "CharacterSelectVsSelfScene") then
    bot:fail("could not ready up on CharacterSelectVsSelfScene: " .. bot:summarizeState())
  end
  bot:waitForScene("VsSelfGameScene", menus.SCENE_FRAMES)
  measureGameUpdates(recorder, function()
    bot:wait(matchFrames)
  end)
  menus.abortMatch(bot, "CharacterSelectVsSelfScene")
  menus.leaveSetup(bot, "CharacterSelectVsSelfScene")
  menus.waitForMainMenu(bot)
end


---@param bot ScriptBot
---@param scenario PerfScenario
local function logScenario(bot, scenario)
  local update, memory = scenario.updateMs, scenario.memoryMB
  bot:log(string.format("%s: %d frames, update p50 %.3fms p99 %.3fms max %.2fms; Lua heap %.1fMB -> %.1fMB; footprint %s",
    scenario.name, update.frames, update.p50, update.p99, update.max, memory.luaBefore, memory.luaAfter,
    memory.footprintAfter and string.format("%.0fMB", memory.footprintAfter) or "unknown"))
  for index = 1, math.min(5, #scenario.topFunctions) do
    local row = scenario.topFunctions[index]
    bot:log(string.format("  %5.1f%%  %s", row.share * 100, row.name))
  end
end

return function(bot)
  local only = bot:getArg("only")
  local cpu = bot:getArg("cpu", "DummyCpu")
  local repeats = math.max(1, tonumber(bot:getArg("repeats", "3")) or 3)
  local matchFrames = tonumber(bot:getArg("matchFrames", "1200")) or 1200
  local out = bot:getArg("out") or bot:getResultsPath("perf.json")
  if not out then
    bot:fail("no --out given and no results folder to write perf.json to")
  end

  local scenarios = {}
  local function run(name, measure)
    if only and not string.find(name, only, 1, true) then
      return
    end
    bot:log("measuring " .. name)
    local scenario = measure()
    scenarios[#scenarios + 1] = scenario
    logScenario(bot, scenario)
  end

  menus.waitForMainMenu(bot)
  -- the main menu is still settling when it opens, and the first scenario's heap before would count that
  bot:wait(STARTUP_SETTLE_FRAMES)
  run("replay10min", function()
    -- the log is turned down for the headless scenarios, since a replay logs every frame
    return measureScenario("replay10min", "headless", repeats, function(recorder)
      quietLogging.runQuietly(function()
        playTenMinuteReplay(recorder)
      end)
    end)
  end)
  run("cpuMatch-" .. cpu, function()
    local playCpuMatch = makeCpuMatchPlayer(cpu)
    return measureScenario("cpuMatch-" .. cpu, "headless", repeats, function(recorder)
      quietLogging.runQuietly(function()
        playCpuMatch(recorder)
      end)
    end)
  end)
  -- Each tour takes a minute, and its p99 held within 5% across passes when timed once.
  run("screenTour", function()
    return measureScenario("screenTour", "client", 1, function(recorder)
      measureGameUpdates(recorder, function()
        runScreenTour(bot)
      end)
    end)
  end)
  for _, stageId in ipairs(listBuiltInStageIds()) do
    local name = "vsSelf-" .. stageId
    run(name, function()
      return measureScenario(name, "client", repeats, function(recorder)
        playVsSelf(bot, recorder, stageId, matchFrames)
      end)
    end)
  end

  assert(diskFiles.writeJSON(out, {
    formatVersion = FORMAT_VERSION,
    jitVersion = jit and jit.version or nil,
    loveVersion = string.format("%d.%d", love.getVersion()),
    repeats = repeats,
    matchFrames = matchFrames,
    scenarios = scenarios,
  }), "cannot write " .. out)
  bot:log("wrote " .. out)
  bot:quit()
end
