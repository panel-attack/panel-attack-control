--- Cut a clear puzzle out of a game at a frame
--- Plays a mission or a challenge stage with a CPU, or a saved replay, headless to a frame and logs the board, the
--- puzzle entry it makes for BuiltMissions.json (the stack with its blocks, start timing, stop, shake and cursor), and
--- the rows the block reveals next.
--- @required frame  The frame the board is cut at, read off the stack's clock
--- @arg mission  The first mission whose name contains this text, from the game's missions and the built ones
--- @arg file  A puzzle file to look in instead of the game's missions and the built ones
--- @arg cpu  A folder under common/engine/computerPlayers, that plays the mission or the stage; needed with --mission and --stage
--- @arg stage  A challenge stage to play instead of a mission, with --seed
--- @arg seed  The seed the stage is dealt from, as cpu/challenge prints it
--- @arg difficulty  Which challenge difficulty the stage is from, 6 by default
--- @arg replay  A replay file to play instead of a mission: an absolute path, or one under the save directory
--- @arg player  Which of the replay's stacks is cut, 1 by default
--- @arg settled  Set to play on past the frame, idle, until no panel is clearing, falling or swapping, and cut there
--- @arg reveals  How many of the block's next revealed rows are shown, 2 by default
--- @arg out  An absolute path to also write the puzzle to, as a puzzle file of one set holding only it
--- @arg draft  Set to also write the cut to the debugger's puzzle queue as a draft, with this text as its note: the puzzle
---   as the debugger cuts it, blocks on their way included
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local Puzzle = require("common.engine.Puzzle")
local PuzzleCut = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleCut")
local PuzzleQueue = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleQueue")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
local puzzlePaths = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzlePaths")

-- how long --settled waits for the board to come to rest before cutting it anyway
local SETTLE_LIMIT = 600

-- A mission played by the CPU to the frame, with the stack it plays and the puzzle it came from.
local function startMissionGame(bot)
  local cpu, fragment = bot:getArg("cpu"), bot:getArg("mission")
  if not cpu then
    bot:fail("--mission needs --cpu to play it")
  end
  cpuRun.applySwitches(bot)
  local mission = cpuRun.findMission(bot, fragment)
  local match, stack = cpuRun.startPuzzleMatch(mission.puzzle, 10)
  local player = HeadlessMission.loadPlayer(cpu, match, stack)
  player.strict = false
  match.computerPlayers[1] = player

  return {match = match, stack = stack, index = 1, name = mission.name .. " played by " .. cpu, puzzle = mission.puzzle}
end

-- A challenge stage played by the CPU to the frame, as cpu/challenge plays it.
local function startChallengeGame(bot)
  local cpu = bot:getArg("cpu")
  if not cpu then
    bot:fail("--stage needs --cpu to play it")
  end
  local difficulty = cpuRun.getNumberArg(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY)
  local stageIndex = cpuRun.getNumberArg(bot, "stage", 1)
  local seed = cpuRun.getNumberArg(bot, "seed", 1)
  local match, stack = cpuRun.startChallengeMatch(seed, cpuRun.getStageArg(bot))
  local player = ComputerPlayer.load(cpu, stack, match)
  player.strict = false
  match.computerPlayers[1] = player

  return {match = match, stack = stack, index = 1,
          name = string.format("challenge %d stage %d seed %d played by %s", difficulty, stageIndex, seed, cpu),
          source = {kind = "challenge", difficulty = difficulty, stage = stageIndex, seed = seed, cpu = cpu}}
end

-- A saved replay played to the frame, with the stack of the player being cut.
local function startReplayGame(bot)
  local path = bot:getArg("replay")
  local index = cpuRun.getNumberArg(bot, "player", 1)
  local match = cpuRun.startReplayMatch(cpuRun.loadReplay(bot, path))
  local stack = match.stacks[index]
  if not stack or not stack.panels then
    bot:fail("the replay has no player stack " .. index)
  end

  return {match = match, stack = stack, index = index, name = path:match("[^/]+$") .. " player " .. index, replaying = true}
end

-- Holds the CPU still so the board can come to rest without it moving anything.
local IDLE_PLAYER = {
  run = function(_, stack)
    stack:receiveConfirmedInput(KeyDataEncoding.idle)
  end
}

-- Runs the match a frame, returning whether the stack's clock moved: a replay whose inputs have run out stands still
---@return boolean
local function runFrame(game)
  local clock = game.stack.clock
  game.match:run()

  return game.stack.clock > clock
end

-- Plays on, the CPU held still or the replay's own inputs kept playing, until no panel is clearing, falling or swapping,
-- the game ends, the replay's inputs run out or SETTLE_LIMIT frames pass
local function settle(game)
  if not game.replaying then
    game.match.computerPlayers[game.index] = IDLE_PLAYER
  end
  local limit = game.stack.clock + SETTLE_LIMIT
  while #PuzzleCut.listUnsettledPanels(game.stack) > 0 and game.stack.clock < limit and not game.match:hasEnded() do
    if not runFrame(game) then
      return
    end
  end
end

-- The puzzle entry as it reads in BuiltMissions.json, with the stack one row to a line.
local function formatEntry(entry, lines)
  local fields = {
    string.format("\"Puzzle Type\": \"clear\""),
    string.format("\"StartTiming\": %q", entry.startTiming),
  }
  if entry.moves then
    fields[#fields + 1] = string.format("\"Moves\": %d", entry.moves)
  end
  fields[#fields + 1] = string.format("\"Stop\": %d", entry.stop)
  fields[#fields + 1] = string.format("\"Shake\": %d", entry.shake)
  fields[#fields + 1] = "\"Stack\":\n  \"" .. table.concat(lines, "\n   ") .. "\""
  if entry.panelBuffer then
    fields[#fields + 1] = string.format("\"PanelBuffer\": %q", entry.panelBuffer)
  end
  if entry.garbagePanelBuffer then
    fields[#fields + 1] = string.format("\"GarbagePanelBuffer\": %q", entry.garbagePanelBuffer)
  end
  fields[#fields + 1] = string.format("\"CursorStartLeft\": {\"Column\": %d, \"Row\": %d}", entry.column, entry.row)
  fields[#fields + 1] = string.format("\"Help Description\": %q", entry.help)

  return "{\n" .. table.concat(fields, ",\n") .. "\n}"
end

-- Writes the entry to path as a puzzle file of one set, "cut", holding only it
local function writePuzzleFile(bot, path, entry, lines)
  local body = formatEntry(entry, lines):gsub("\n", "\n        ")
  local text = "{\n  \"Version\": 3,\n  \"Puzzle Sets\": [\n    {\n      \"Set Name\": \"cut\",\n      \"Puzzles\": [\n        "
    .. body .. "\n      ]\n    }\n  ]\n}\n"
  if not diskFiles.writeFile(path, text) then
    bot:fail("cannot write " .. path)
  end
end

-- Writes the cut to the debugger's queue, made by the debugger's own cut so the blocks on their way come with it
---@return string path
local function writeDraft(bot, game, note)
  local stack, match = game.stack, game.match
  local puzzle, incoming, warnings = PuzzleCut.buildPuzzle(stack, match, game.puzzle)
  local source = {title = game.name, frame = stack.clock, clock = stack.clock, seat = game.index}
  for key, value in pairs(game.source or {}) do
    source[key] = value
  end
  local draft = {Version = PuzzleCut.DRAFT_VERSION, createdAt = os.date("%Y-%m-%dT%H:%M:%S"), note = note, status = "draft",
                 slug = puzzlePaths.toSlug(game.name), source = source, puzzle = puzzle, incoming = incoming,
                 warnings = warnings}
  local path = PuzzleQueue.writeDraft(draft)
  if not path then
    bot:fail("the draft could not be written to " .. PuzzleQueue.queueDirectory())
  end

  return path
end

return function(bot)
  local frame = cpuRun.getNumberArg(bot, "frame", 0)
  local reveals = cpuRun.getNumberArg(bot, "reveals", 2)
  if not bot:getArg("mission") and not bot:getArg("replay") and not bot:getArg("stage") then
    bot:fail("give --mission or --stage (with --cpu) or --replay")
  end

  quietLogging.runQuietly(function()
    local game = (bot:getArg("replay") and startReplayGame(bot)) or (bot:getArg("stage") and startChallengeGame(bot))
                 or startMissionGame(bot)
    local stack, match = game.stack, game.match
    local isMoving = true
    while stack.clock < frame and not match:hasEnded() and isMoving do
      isMoving = runFrame(game)
    end
    if stack.clock < frame then
      bot:log(string.format("WARNING: the %s at clock %d, before frame %d; cut there", isMoving and "game ended"
                            or "replay's inputs ran out", stack.clock, frame))
    end
    if bot:getArg("settled", "") ~= "" then
      local from = stack.clock
      settle(game)
      bot:log(string.format("settled from clock %d to %d%s", from, stack.clock,
                            game.replaying and " (the replay's own inputs kept playing)" or " (the CPU held still)"))
    end

    bot:log(game.name .. ", cut at clock " .. stack.clock)
    bot:log(picture(stack, {rowDigits = 2}))

    local unsettled = PuzzleCut.listUnsettledPanels(stack)
    if #unsettled > 0 then
      bot:log("WARNING: panels not at rest are cut as if they were, clearing ones come back and a clearing block is cut whole: "
        .. table.concat(unsettled, "; ") .. ". --settled cuts where the board comes to rest")
    end
    if (stack.pre_stop_time or 0) > 0 then
      bot:log(string.format("WARNING: pre-stop %d is left out: a puzzle has only stop, and pre-stop runs before it while panels pop."
        .. " Stop + pre-stop is %d", stack.pre_stop_time, stack.stop_time + stack.pre_stop_time))
    end
    if match:hasEnded() then
      bot:log("WARNING: the game had ended when it was cut")
    end

    local source = game.puzzle
    -- the row under the board, which rises in first; left out when it is only filler
    local risingRow = PuzzleCut.getRisingRows(stack, 0)
    local entry = {
      -- a game's clock never waits for a press, so a board cut from one starts running at once
      startTiming = source and Puzzle.START_TIMING_IN_FILE[source.startTiming] or "Immediately",
      stop = stack.stop_time,
      shake = stack.shake_time,
      row = stack.cur_row,
      column = stack.cur_col,
      panelBuffer = risingRow ~= "" and risingRow or nil,
      help = "Cut from " .. game.name .. " at clock " .. stack.clock,
    }
    if source and source.moves > 0 then
      entry.moves = source.moves - stack.swapCount
    end
    if stack.panelSource.garbagePanelBuffer and stack.panelSource.garbagePanelBuffer ~= "" then
      entry.garbagePanelBuffer = stack.panelSource.garbagePanelBuffer
    end

    local lines = PuzzleCut.toStackRows(stack)
    if not table.concat(lines):find("[%[{]") then
      bot:log("WARNING: no block on the board, so a clear puzzle of it is won before the first press")
    end
    bot:log(formatEntry(entry, lines))

    local revealed = {}
    local upcoming = stack.panelSource:clone(stack)
    for index = 1, reveals do
      revealed[index] = upcoming:getGarbagePanelRowString(stack)
    end
    local shown = table.concat(revealed, " ")
    bot:log("next revealed rows: " .. shown .. (shown:find("^[9 ]+$") and "  (9 is a color the puzzle leaves unset)" or ""))
    bot:log(string.format("clock %d  stop %d  pre-stop %d  shake %d  health %d  chain %d  swaps %d", stack.clock, stack.stop_time,
                          stack.pre_stop_time or 0, stack.shake_time, stack.health or 0, stack.chain_counter or 0, stack.swapCount))

    if source and stack.clock <= 1 then
      local cut = table.concat(lines)
      local original = source.stack
      local isSame = cut:gsub("^0+", "") == original:gsub("^0+", "")
      bot:log("round trip: " .. (isSame and "the cut stack is the puzzle's own" or ("DIFFERS from the puzzle's " .. original)))
    end

    local out = bot:getArg("out")
    if out then
      writePuzzleFile(bot, out, entry, lines)
      bot:log("written to " .. out)
    end

    local note = bot:getArg("draft")
    if note then
      bot:log("draft written to " .. writeDraft(bot, game, note))
    end
  end)
end
