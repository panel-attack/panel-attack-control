-- The CPU folder under common/engine/computerPlayers that plays every seat here.
local CPU = "StateBasedCPU"
local Catalog = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Catalog")
local OnlineReplays = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.OnlineReplays")
local Versus = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Versus")
local Solo = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Solo")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local ChallengeMode = require("client.src.ChallengeMode")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local PuzzleSet = require("client.src.PuzzleSet")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local SCRATCH = os.tmpname()
os.remove(SCRATCH)
SCRATCH = SCRATCH .. "-debuggerCatalog"
local realResultsDir, realSaveRoot = Versus.getResultsDir, OnlineReplays.saveRoot

---@param path string
---@param text string
local function writeFile(path, text)
  diskFiles.makeDirectory(string.match(path, "^(.*)/[^/]*$"))
  assert(diskFiles.writeFile(path, text), "cannot write " .. path)
end

-- Points the league branches at a scratch league: one offline series of two games, and replays saved by both show
-- clients and one lobby client
local function useScratchLeague()
  Versus.getResultsDir = function()
    return SCRATCH .. "/results"
  end
  OnlineReplays.saveRoot = function()
    return SCRATCH .. "/love"
  end
  writeFile(SCRATCH .. "/results/Modem-35-vs-Modem-36.lua", [[return {champion = "Modem-35", contender = "Modem-36",
    format = "offline", winner = "Modem-36",
    games = {[1] = {championSeat = "left", seed = 1001, winner = "champion"},
             [2] = {championSeat = "right", seed = 1102, winner = "contender"}}}]])
  writeFile(SCRATCH .. "/results/Old-1-vs-Old-2.lua", [[return {champion = "Old-1", contender = "Old-2",
    games = {[1] = {left = "Old-1", right = "Old-2", outcome = "left"}}}]])
  local show = "/replays/v049/2026/10/03/JamBoxModem_36-vs-JamBoxModem_37/"
  local first = "v049-2026-10-03-16-40-04-JamBoxModem_36-L10-JamBoxModem_37-L10-VScasual-P1wins.json"
  writeFile(SCRATCH .. "/love/panel-attack-league-left" .. show .. first, "{}")
  writeFile(SCRATCH .. "/love/panel-attack-league-right" .. show .. first, "{}")
  writeFile(SCRATCH .. "/love/panel-attack-league-left/replays/v049/2026/10/01/JamBoxModem_36-vs-JamBoxModem_37/"
            .. "v049-2026-10-01-09-00-00-JamBoxModem_36-L10-JamBoxModem_37-L10-VScasual-P2wins.json", "{}")
  writeFile(SCRATCH .. "/love/panel-attack-league-hard/replays/v049/2026/10/03/Bowser-vs-HARD_CPU/"
            .. "v049-2026-10-03-11-13-58-HARD_CPU-L10-Bowser-L10-VScasual-P2wins.json", "{}")
  Catalog.reload()
end

---@param id string
---@return TreeNode
local function found(id)
  local node = Catalog.find(id)
  assert(node, "no node " .. id)
  return node
end

---@param node TreeNode
---@return integer
local function leavesUnder(node)
  if not node.children then
    return 1
  end
  local count = 0
  for _, child in ipairs(node.children()) do
    count = count + leavesUnder(child)
  end
  return count
end

-- Starts a track's match with the working copy in every CPU seat and runs it a few frames, so a setup that the engine
-- or a CPU cannot play fails here rather than in a recording
---@param item DebuggerItem
---@param spec TrackSpec
---@return MatchSetup
local function playBriefly(item, spec)
  local setup = item.buildMatch(spec)
  assert(setup.match and setup.level and setup.maxFrames, item.id .. " built no complete setup")
  assert(#setup.match.stacks >= #spec.seats, item.id .. " has fewer stacks than seats")
  setup.match:start()
  for seat = 1, #spec.seats do
    local player = ComputerPlayer.load(CPU, setup.match.stacks[seat], setup.match)
    player.strict = false
    setup.match.computerPlayers[seat] = player
  end
  for _ = 1, 30 do
    setup.match:run()
  end
  assert(setup.match.stacks[1].clock > 0, item.id .. " did not run")
  return setup
end

local function testTheRootsAreTheFiveBranchesInOrder()
  local ids = {}
  for _, root in ipairs(Catalog.getRoots()) do
    ids[#ids + 1] = root.id
  end
  assert(table.concat(ids, ",") == "missions,challenge,versus,solo,replays", table.concat(ids, ","))
end

local function testBuiltInHoldsEveryMissionTheGameRuns()
  local mission = found("missions/builtin/mission")
  local count = leavesUnder(mission)
  assert(count == #HeadlessMission.loadGameMissions(), count .. " leaves, " .. #HeadlessMission.loadGameMissions() .. " missions")
  assert(found("missions/builtin/mission/beginner/beginner_combos/1").item.kind == "puzzle")
end

local function testCpuHoldsEverySetOfBuiltMissions()
  local sets = PuzzleSet.loadFromFile(cpuRun.BUILT_MISSIONS)
  local children = found("missions/cpu").children()
  local branches, ids = 0, {}
  for _, child in ipairs(children) do
    branches = branches + (child.children and 1 or 0)
    ids[child.id] = true
  end
  assert(branches == #sets, branches .. " set nodes, " .. #sets .. " sets")
  assert(children[1].id == "missions/cpu/" .. sets[1].setName, children[1].id)
  for name in string.gmatch(love.filesystem.read(cpuRun.BUILT_MISSIONS), '"Set Name"%s*:%s*"([^"]+)"') do
    assert(ids["missions/cpu/" .. name], name .. " is in the file but not in the tree, not even as hidden")
  end
end

local function testAPuzzleLeafPlaysOnEachOfItsThreeTracks()
  local item = found("missions/cpu/bridge/1").item
  assert(#item.tracks == 3 and item.tracks[1].seats[1] == "player", "tracks")
  assert(item.source.puzzleFile == cpuRun.BUILT_MISSIONS and item.source.setPath[1] == "bridge" and item.source.puzzleIndex == 1)
  for _, spec in ipairs(item.tracks) do
    local setup = playBriefly(item, spec)
    assert(setup.puzzle and setup.level == 10, "puzzle setup")
  end
end

local function testChallengeListsEveryStageOfEveryDifficulty()
  assert(#found("challenge").children() == ChallengeMode.numDifficulties)
  local stages = ChallengeMode.createStages(ChallengeMode, 6)
  assert(#found("challenge/6").children() == #stages)
end

local function testAChallengeStagePlaysAgainstItsChallenger()
  local item = found("challenge/6/3/5").item
  assert(item.source.difficulty == 6 and item.source.stage == 3 and item.source.seed == cpuRun.getSeed(5))
  local setup = playBriefly(item, item.tracks[3])
  assert(#setup.match.stacks == 2 and setup.seed == cpuRun.getSeed(5), "challenger")
end

-- a stage is played on any seed the league's climb can reach it on after a loss, and on the seeds mode's seeds
local function testAChallengeStageListsEverySeedTheLeagueCanPlayItOn()
  local stages = ChallengeMode.createStages(ChallengeMode, 6)
  local games = found("challenge/6/" .. #stages).children()
  assert(#games >= #stages + cpuRun.CHALLENGE_CONTINUES, #games .. " games under the last stage")
  for number, game in ipairs(games) do
    assert(game.item.source.seed == cpuRun.getSeed(number), game.id)
  end
end

-- a keep test drawn from the seed log is listed under its --start, its games numbered as cpu/tournament numbers them
local function testAKeepDrawIsListedWithItsOwnSeeds()
  local log = love.filesystem.getSaveDirectory() .. "/debuggerCatalogSeeds.tsv"
  assert(diskFiles.writeFile(log, "2026-10-07\tr7 keep cc2\t5000\t480\n2026-10-07\tr7 deaths\t9000\t60\n"))
  local seedLogPath = Versus.getSeedLogPath
  Versus.getSeedLogPath = function()
    return log
  end
  Catalog.reload()
  local draw = found("versus/keep/5000")
  Versus.getSeedLogPath = seedLogPath
  os.remove(log)
  Catalog.reload()
  assert(draw, "the keep draw is listed")
  local leaf = draw.children()[1].children()[1]
  assert(leaf.item.source.seed == cpuRun.getSeed(5001), "its first game is the tournament's first game from --start=5000")
end

local function testKeepTestSeedsAreTheTournamentsWorkingCopyAgainstChampion()
  local pages = {}
  for _, node in ipairs(found("versus/keep").children()) do
    if string.match(node.id, "^versus/keep/%d+%-%d+$") then
      pages[#pages + 1] = node
    end
  end
  assert(#pages * Versus.KEEP_PAGE >= Versus.KEEP_SEEDS and Versus.KEEP_SEEDS >= 480, #pages .. " pages")
  local last = pages[#pages].children()
  assert(last[#last].item.source.seed == cpuRun.getSeed(Versus.KEEP_SEEDS), "the last page ends on the last keep seed")
  local item = found("versus/keep/1-60/1").item
  local spec = item.tracks[1]
  assert(#item.tracks == 1 and spec.seats[1] == "working" and spec.seats[2] == "champion")
  local setup = playBriefly(item, spec)
  assert(#setup.match.stacks == 2 and setup.seed == cpuRun.getSeed(1))
end

local function testASeriesGameSeatsItsEntriesAsTheyPlayed()
  useScratchLeague()
  local series = found("versus/series").children()
  assert(#series == 1 and series[1].id == "versus/series/Modem-35-vs-Modem-36", "only the seeded series is listed")
  local item = found("versus/series/Modem-35-vs-Modem-36/2").item
  local spec = item.tracks[1]
  assert(spec.entries[1] == "Modem-36" and spec.entries[2] == "Modem-35", "champion sat right in game 2")
  assert(item.source.seed == 1102 and item.source.gameIndex == 2 and item.source.mode == "series")
  local setup = playBriefly(item, spec)
  assert(setup.seed == 1102 and setup.maxFrames == 36000)
end

local function testSoloModesPlayTheLeagueSeeds()
  for _, mode in ipairs({"vsSelf", "timeAttack", "training"}) do
    assert(#found("solo/" .. mode).children() == Solo.SEEDS, mode)
    local item = found("solo/" .. mode .. "/2").item
    assert(item.source.mode == mode and item.source.seed == cpuRun.getSeed(2), mode)
    local setup = playBriefly(item, item.tracks[2])
    assert(#setup.match.stacks == (mode == "training" and 2 or 1), mode .. " stacks")
  end
end

local function testReplaysAreGroupedByPairingThenDateWithoutDuplicates()
  useScratchLeague()
  local pairings = found("replays/show").children()
  assert(#pairings == 1, #pairings .. " show pairings")
  local dates = pairings[1].children()
  assert(#dates == 2 and dates[1].id == "replays/show/JamBoxModem_36-vs-JamBoxModem_37/2026-10-03", "newest date first")
  assert(#dates[1].children() == 1, "the right client's copy is not listed")
  local leaf = dates[1].children()[1]
  assert(leaf.item.kind == "replay" and not leaf.item.buildMatch)
  assert(io.open(leaf.item.replayPath, "r"), leaf.item.replayPath)
  assert(leaf.label == "16:40:04  JamBoxModem_36 L10 vs JamBoxModem_37 L10, JamBoxModem_36 won", leaf.label)
  assert(#found("replays/lobby").children() == 1)
  assert(found("replays/lobby/Bowser-vs-HARD_CPU/2026-10-03").children()[1].item.tracks[1].seats[2] == "recorded")
end

local function testABadgeIsShownOnAReadNodeAndKeptAcrossFinds()
  local node = found("solo/vsSelf/1")
  Catalog.setBadge("solo/vsSelf/1", "Y+ C- W+")
  assert(node.badge == "Y+ C- W+")
  Catalog.reload()
  assert(found("solo/vsSelf/1").badge == "Y+ C- W+")
  Catalog.setBadge("solo/vsSelf/1", nil)
end

local function testMarkedMissionsAreBadgedAndTheirBranchesCountThem()
  Catalog.markMissions({["puzzle_set_name_novice_clear_puzzles_1#9"] = "W- f493",
                        ["puzzle_set_name_novice_clear_puzzles_2#6"] = "W- timeout"})
  assert(found("missions/builtin/mission/novice/novice_clear_puzzles_1/9").badge == "W- f493")
  assert(found("missions/builtin/mission/novice/novice_clear_puzzles_1").badge == "1 marked")
  assert(found("missions/builtin/mission/novice").badge == "2 marked")
  assert(found("missions").badge == "2 marked")
  assert(found("missions/builtin/mission/novice/novice_clear_puzzles_1/8").badge == nil)
end

local function testMarkedTreeIdsAreBadgedAndTheirBranchesCountThem()
  Catalog.markMissions({["challenge/8/3/20"] = "worse", ["challenge/8/1/25"] = "better"})
  assert(found("challenge/8/3/20").badge == "worse")
  assert(found("challenge/8/1/25").badge == "better")
  assert(found("challenge/8/3").badge == "1 marked")
  assert(found("challenge/8").badge == "2 marked")
  assert(found("challenge").badge == "2 marked")
  assert(found("challenge/8/3/19").badge == nil)
end

local function testAMissingIdIsNotFound()
  assert(Catalog.find("missions/cpu/noSuchSet/1") == nil)
  assert(Catalog.find("nowhere") == nil)
end

-- every identity's save directory sits in one folder, wherever the platform puts it
local function testTheSaveRootHoldsThisGamesSaveDirectory()
  assert(realSaveRoot() .. "/" .. love.filesystem.getIdentity() == love.filesystem.getSaveDirectory(), realSaveRoot())
end

local function testTheLeagueResultsAreInTheLeaguesSaveDirectory()
  if os.getenv("CPU_LEAGUE_RESULTS") then
    return
  end
  assert(realResultsDir() == realSaveRoot() .. "/panel-attack-league/results", realResultsDir())
end

testTheRootsAreTheFiveBranchesInOrder()
testBuiltInHoldsEveryMissionTheGameRuns()
testCpuHoldsEverySetOfBuiltMissions()
testAPuzzleLeafPlaysOnEachOfItsThreeTracks()
testChallengeListsEveryStageOfEveryDifficulty()
testAChallengeStagePlaysAgainstItsChallenger()
testAChallengeStageListsEverySeedTheLeagueCanPlayItOn()
testKeepTestSeedsAreTheTournamentsWorkingCopyAgainstChampion()
testAKeepDrawIsListedWithItsOwnSeeds()
testASeriesGameSeatsItsEntriesAsTheyPlayed()
testSoloModesPlayTheLeagueSeeds()
testReplaysAreGroupedByPairingThenDateWithoutDuplicates()
testABadgeIsShownOnAReadNodeAndKeptAcrossFinds()
testMarkedMissionsAreBadgedAndTheirBranchesCountThem()
testMarkedTreeIdsAreBadgedAndTheirBranchesCountThem()
testAMissingIdIsNotFound()
testTheSaveRootHoldsThisGamesSaveDirectory()
testTheLeagueResultsAreInTheLeaguesSaveDirectory()
Versus.getResultsDir, OnlineReplays.saveRoot = realResultsDir, realSaveRoot
Catalog.reload()
os.execute("rm -rf " .. diskFiles.quoteForShell(SCRATCH))
