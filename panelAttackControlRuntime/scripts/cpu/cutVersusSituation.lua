--- Cut a situation out of a game at a frame
--- Plays a saved replay, or a game a CPU plays (time attack, vs self, versus, a challenge stage), headless to the frame and logs a CpuVersusSituation for common/tests/engine: the stack's board with each block at rest as a letter, every cell not at rest (clearing, falling, hovering, swapping, a block converting), the stack's fields that differ from a fresh one, the rows rising and revealed next, the cursor, the garbage on its way, what the sender sends after the frame, and the presses still inside the input window, counted the way the arena counts them. The situation is built again and checked against the game's stack before it is logged.
--- @arg replay  A replay file: an absolute path, or one under the save directory
--- @arg game  Instead of a replay, a game a CPU plays: timeAttack, vsSelf, versus or challenge
--- @arg mission  Instead of a replay, the first mission whose name contains this text, played by --cpu and cut as a time attack stack
--- @arg cpu  The CPU folder under common/engine/computerPlayers that plays --game or --mission; needed with either
--- @arg opponent  In --game=versus, the CPU folder on the other side; needed there
--- @arg seed  The seed --game is dealt from
--- @arg stage  With --game=challenge, the stage, at --difficulty (6 by default)
--- @arg difficulty  With --game=challenge, the challenge difficulty
--- @arg checked  Set to play --game the way cpu/claims plays it: thinking unlimited, claims verified and audited
--- @required frame  The clock the stack is cut at
--- @arg until  Cut again every --every frames up to this clock, one situation each
--- @arg every  The frames between cuts with --until, 1 by default
--- @arg rising  How many rows coming up under the board the situation carries, 4 by default: past them the stack rises rows the game never dealt
--- @arg revealed  How many rows a matched block turns into the situation carries, 6 by default
--- @arg player  Which of the game's stacks is cut, 1 by default
--- @arg sends  How many frames past the cut to record what the sender sends, 0 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local CpuSituations = require("common.tests.engine.CpuSituations")
local ChallengeMode = require("client.src.ChallengeMode")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local ThinkBudget = require("common.engine.computerPlayers.ThinkBudget")
local InputBudget = require("common.engine.computerPlayers.InputBudget")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local LevelPresets = require("common.data.LevelPresets")
local ReplayV3 = require("common.data.ReplayV3")
local Match = require("common.engine.Match")
local json = require("common.lib.dkjson")

local LETTERS = "abcdefghijklmnopqrstuvwxyz"
-- The stack's own fields a situation carries where they differ from a fresh stack's; the clocks, counts and score are the
-- game's history, not the situation.
local FIELDS = {"rise_lock", "top_cur_row", "displacement", "panels_to_speedup", "stop_time", "pre_stop_time", "chain_counter",
                "n_active_panels", "n_prev_active_panels", "swappingPanelCount", "rise_timer", "manual_raise", "manual_raise_yet",
                "prevent_manual_raise", "cur_timer", "cursorDirection", "shake_time", "peak_shake_time", "shake_time_on_frame",
                "has_risen", "metalPanelsQueued", "panels_cleared", "highestGarbageIdMatched", "queuedSwapColumn",
                "queuedSwapRow", "speed", "health"}
-- Panel fields that are the panel's place or identity rather than its state.
local PLACE = {id = true, row = true, column = true, frameTimes = true}

local function readReplay(bot, path)
  local handle = io.open(path, "r")
  if handle then
    local text = handle:read("*a")
    handle:close()
    return text
  end
  local text = love.filesystem.read(path)
  if not text then
    bot:fail("cannot read " .. path)
  end

  return text
end

-- A seated CPU played the way cpu/claims plays it.
local function checked(player)
  player.thinkBudget = ThinkBudget.new(math.huge)
  player.strict = false
  local brain = player.implementation
  -- Played as cpu/claims plays it, its checks changing nothing a cut takes off the stack.
  if cpuWatch.on(brain, {claims = true, audit = true}) then
    return
  end
  brain.verifying, brain.auditing = true, true
  local swapRefused = brain.swapRefused
  if swapRefused then
    brain.swapRefused = function(self, refusal)
      self.verifying = false
      swapRefused(self, refusal)
      self.verifying = true
    end
  end
end

local function seat(bot, match, stack, cpu, index)
  local player = ComputerPlayer.load(cpu, stack, match)
  player.strict = false
  if bot:arg("checked") then
    checked(player)
  end
  match.computerPlayers[index] = player
end

-- A mission played by the CPU to the frame, as cpu/trace/mission plays it. A puzzle has no sender, so its stack is cut
-- as a time attack one: the rise lock and the stop time it stands on are carried as fields.
local function missionGame(bot, cpu, fragment)
  local mission
  for _, each in ipairs(cpuRun.allMissions(bot)) do
    if string.find(each.name, fragment, 1, true) then
      mission = each
      break
    end
  end
  if not mission then
    bot:fail("no mission matches " .. fragment)
  end
  local mode = mission.puzzle:toGameMode()
  local match = Match(mission.puzzle:toPanelSource(false), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(CpuSituations.LEVEL), true, "controller")
  cpuRun.seatAttacker(match, stack, mission.puzzle)
  stack:setMaxRunsPerFrame(1)
  match:start()
  local player = HeadlessMission.playerFor(cpu, match, stack)
  player.strict = false
  match.computerPlayers[1] = player

  return {match = match, stack = stack, game = "timeAttack", seed = 1, name = mission.name .. " played by " .. cpu}
end

-- The game to cut, with the sender of the cut stack's garbage and the level it plays at.
local function gameOf(bot, index)
  local game, cpu, seed = bot:arg("game"), bot:arg("cpu"), cpuRun.number(bot, "seed", 1)
  local fragment = bot:arg("mission")
  if (game or fragment) and not cpu then
    bot:fail((game and "--game" or "--mission") .. " needs --cpu=<a folder under common/engine/computerPlayers> to play it")
  end
  if fragment then
    return missionGame(bot, cpu, fragment)
  end
  if not game then
    local path = bot:arg("replay") or bot:fail("give --replay or --game")
    local data = json.decode(readReplay(bot, path))
    local replay = data and ReplayV3.createFromTable(data, true)
    if not replay then
      bot:fail(path .. " is not a replay")
    end
    local match = Match.createFromReplay(replay)
    for _, each in ipairs(match.stacks) do
      if each.setMaxRunsPerFrame then
        each:setMaxRunsPerFrame(1)
      end
    end
    match:start()
    local stack = match.stacks[index]
    local sender = match.stacks[index == 1 and 2 or 1]

    return {match = match, stack = stack, sender = sender, game = sender and "versus" or "timeAttack",
            seed = replay.panelSource.seed, name = path:match("[^/]+$") .. " player " .. index}
  elseif game == "challenge" then
    local stage = ChallengeMode.createStages(ChallengeMode, cpuRun.number(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY))
      [cpuRun.number(bot, "stage", 1)]
    local match = Match(GeneratorSource(seed, true), GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE).matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
    stack:setMaxRunsPerFrame(1)
    local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
    match:addTarget(challenger, stack)
    match:addTarget(stack, challenger)
    match:start()
    seat(bot, match, stack, cpu, 1)

    return {match = match, stack = stack, sender = challenger, game = "versus", level = stage.playerLevel, seed = seed,
            name = string.format("challenge stage %s seed %d", bot:arg("stage"), seed)}
  elseif game == "versus" then
    local level = LevelPresets.getModern(CpuSituations.LEVEL)
    local match = Match(GeneratorSource(seed, true), GameModes.getPreset(GameModes.IDs.ONE_PLAYER_VS_SELF).matchRules)
    local left = match:createStackWithSettings(level, false, "controller")
    local right = match:createStackWithSettings(level, false, "controller")
    left:setMaxRunsPerFrame(1)
    right:setMaxRunsPerFrame(1)
    match:addTarget(left, right)
    match:addTarget(right, left)
    match:start()
    seat(bot, match, left, cpu, 1)
    local opponent = bot:arg("opponent") or bot:fail("--game=versus needs --opponent=<a folder under common/engine/computerPlayers>")
    seat(bot, match, right, opponent, 2)
    local stack = index == 1 and left or right

    return {match = match, stack = stack, sender = index == 1 and right or left, game = "versus", seed = seed,
            name = string.format("versus seed %d player %d", seed, index)}
  elseif game == "vsSelf" or game == "timeAttack" then
    local make = game == "vsSelf" and CpuSituations.vsSelfMatch or CpuSituations.timeAttackMatch
    local match, stack, player = make(cpu, seed)
    player.strict = false
    if bot:arg("checked") then
      checked(player)
    end

    return {match = match, stack = stack, sender = game == "vsSelf" and stack or nil, game = game, seed = seed,
            name = string.format("%s seed %d", game, seed)}
  end
  bot:fail("--game must be timeAttack, vsSelf, versus or challenge")
end

-- The blocks on the board, letter by letter in the order of their ids, as the situation's board writes them.
local function lettersOf(stack)
  local ids, seen = {}, {}
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage and not seen[panel.garbageId] then
        seen[panel.garbageId] = true
        ids[#ids + 1] = panel.garbageId
      end
    end
  end
  table.sort(ids)
  local letterOf = {}
  for rank, id in ipairs(ids) do
    letterOf[id] = LETTERS:sub(rank, rank)
  end

  return letterOf, ids
end

-- The board top row first, the rows over the top included, a letter for every cell of a block.
local function rowsOf(stack, letterOf)
  local rows = {}
  for row = #stack.panels, 1, -1 do
    local line = {}
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      line[col] = panel.isGarbage and letterOf[panel.garbageId] or tostring(panel.color)
    end
    rows[#rows + 1] = table.concat(line)
  end

  return rows
end

-- The panels of a buffer as rows, as many as asked for.
local function bufferRows(buffer, width, count)
  local rows = {}
  for index = 1, count do
    local row = buffer:sub((index - 1) * width + 1, index * width)
    if row:len() < width then
      break
    end
    rows[#rows + 1] = row
  end

  return rows
end

-- The garbage on its way to the stack: staged pieces by the frame they were earned, relative to the cut, pieces in transit
-- by the frames until they are handed over, and pieces handed over that wait on the stack's own queue.
local function piecesFor(stack, sender)
  local pieces = {}
  if sender then
    local queue = sender.outgoingGarbage
    for _, garbage in ipairs(queue.stagedGarbage) do
      pieces[#pieces + 1] = {width = garbage.width, height = garbage.height, isChain = garbage.isChain or nil,
                             growing = garbage.isChain and garbage.finalized == false or nil,
                             earned = garbage.frameEarned - sender.stopWatch}
    end
    local timers = queue.transitTimers
    for index = timers.first, timers.last do
      local at = timers[index]
      for _, garbage in ipairs(queue.garbageInTransit[at] or {}) do
        pieces[#pieces + 1] = {width = garbage.width, height = garbage.height, isChain = garbage.isChain or nil,
                               arrives = at - stack.stopWatch}
      end
    end
  end
  for _, garbage in ipairs(stack.incomingGarbage.stagedGarbage) do
    pieces[#pieces + 1] = {width = garbage.width, height = garbage.height, isChain = garbage.isChain or nil, waiting = true}
  end

  return pieces
end

local function literal(value)
  if type(value) == "string" then
    return string.format("%q", value)
  end

  return tostring(value)
end

-- A table of named values as a Lua literal, its keys in a fixed order so two cuts read alike.
local function record(entries, order)
  local parts = {}
  for _, key in ipairs(order) do
    if entries[key] ~= nil then
      parts[#parts + 1] = key .. " = " .. literal(entries[key])
    end
  end
  local ordered = {}
  for _, key in ipairs(order) do
    ordered[key] = true
  end
  local rest = {}
  for key in pairs(entries) do
    if type(key) == "string" and not ordered[key] then
      rest[#rest + 1] = key
    end
  end
  table.sort(rest)
  for _, key in ipairs(rest) do
    parts[#parts + 1] = key .. " = " .. literal(entries[key])
  end

  return "{" .. table.concat(parts, ", ") .. "}"
end

local function list(items, order)
  local parts = {}
  for _, item in ipairs(items) do
    parts[#parts + 1] = type(item) == "table" and record(item, order) or literal(item)
  end

  return "{" .. table.concat(parts, ", ") .. "}"
end

-- Every field of every panel where the built stack differs from the game's, as cells; a block's id counts by its letter.
local function cellsBetween(stack, built, letterOf, builtLetterOf, problems)
  local cells = {}
  for row = 0, #stack.panels do
    for col = 1, stack.width do
      local panel, other = stack.panels[row][col], built.panels[row] and built.panels[row][col]
      if not other then
        problems[#problems + 1] = string.format("r%d c%d is not on the built stack", row, col)
      else
        local cell = {}
        local keys = {}
        for key in pairs(panel) do keys[key] = true end
        for key in pairs(other) do keys[key] = true end
        for key in pairs(keys) do
          local mine, theirs = panel[key], other[key]
          if key == "garbageId" then
            mine, theirs = mine and letterOf[mine], theirs and builtLetterOf[theirs]
          end
          if not PLACE[key] and type(mine) ~= "function" and type(theirs) ~= "function" and mine ~= theirs then
            if mine == nil then
              problems[#problems + 1] = string.format("r%d c%d %s is %s on the built stack and unset in the game", row, col, key,
                                                      tostring(theirs))
            elseif key ~= "garbageId" then
              cell[key] = mine
            end
          end
        end
        if next(cell) then
          cell.row, cell.col = row, col
          cells[#cells + 1] = cell
        end
      end
    end
  end

  return cells
end

-- Where two level data differ, by path, for a game whose level is not the one the situation builds.
local function levelDifferences(mine, theirs, path, problems)
  for key, value in pairs(mine) do
    local other = theirs[key]
    if type(value) == "table" and type(other) == "table" then
      levelDifferences(value, other, path .. "." .. tostring(key), problems)
    elseif value ~= other then
      problems[#problems + 1] = string.format("level data %s.%s is %s, built %s", path, tostring(key), tostring(value), tostring(other))
    end
  end
end

local function fieldsBetween(stack, built, ids)
  local fields = {}
  for _, field in ipairs(FIELDS) do
    local value = stack[field]
    if field == "highestGarbageIdMatched" then
      -- the built stack numbers its blocks 1 up in the order of the game's ids
      local rank = 0
      for index, id in ipairs(ids) do
        if id <= value then
          rank = index
        end
      end
      value = rank
    end
    if value ~= built[field] then
      fields[field] = value
    end
  end

  return fields
end

local CELL_ORDER = {"row", "col", "state", "timer", "color", "chaining"}
local PIECE_ORDER = {"width", "height", "isChain", "growing", "earned", "arrives", "waiting"}
local SEND_ORDER = {"at", "width", "height", "isChain", "link", "chainEnds"}

local function situationText(situation)
  local lines = {"{"}
  local head = {}
  if situation.game ~= "versus" then
    head[#head + 1] = string.format("game = %q", situation.game)
  end
  if situation.level and situation.level ~= CpuSituations.LEVEL then
    head[#head + 1] = "level = " .. situation.level
  end
  head[#head + 1] = "seed = " .. situation.seed
  head[#head + 1] = string.format("cursor = {%d, %d}", situation.cursor[1], situation.cursor[2])
  lines[#lines + 1] = "  " .. table.concat(head, ", ") .. ","
  lines[#lines + 1] = "  rows = " .. list(situation.rows) .. ","
  lines[#lines + 1] = "  rising = " .. list(situation.rising) .. ", revealed = " .. list(situation.revealed) .. ","
  lines[#lines + 1] = "  fields = " .. record(situation.fields, {"displacement", "rise_timer", "speed", "stop_time",
                                                                  "pre_stop_time", "shake_time", "health"}) .. ","
  if situation.speedUpIn then
    lines[#lines + 1] = "  speedUpIn = " .. situation.speedUpIn .. ","
  end
  lines[#lines + 1] = "  dropColumns = " .. list(situation.dropColumns) .. ","
  if #situation.cells > 0 then
    lines[#lines + 1] = "  cells = {"
    for _, cell in ipairs(situation.cells) do
      lines[#lines + 1] = "    " .. record(cell, CELL_ORDER) .. ","
    end
    lines[#lines + 1] = "  },"
  end
  lines[#lines + 1] = "  pieces = " .. list(situation.pieces, PIECE_ORDER) .. ","
  if situation.sends then
    lines[#lines + 1] = "  sends = " .. list(situation.sends, SEND_ORDER) .. ","
  end
  lines[#lines + 1] = "  spent = " .. list(situation.spent) .. ","
  lines[#lines + 1] = "}"

  return table.concat(lines, "\n")
end

-- Plays on past the cut and records what the sender sends, by frames from the cut.
local function sendsAfter(cut, frames)
  local sends = {}
  local queue = cut.sender.outgoingGarbage
  local push, addChainLink, finalize = queue.push, queue.addChainLink, queue.finalizeCurrentChain
  local linking = false
  local from = cut.stack.clock
  queue.push = function(self, garbage)
    if not linking then
      sends[#sends + 1] = {at = cut.stack.clock - from + 1, width = garbage.width, height = garbage.height,
                           isChain = garbage.height > 1 or nil}
    end
    return push(self, garbage)
  end
  queue.addChainLink = function(self, ...)
    sends[#sends + 1] = {at = cut.stack.clock - from + 1, link = true}
    linking = true
    local result = addChainLink(self, ...)
    linking = false
    return result
  end
  queue.finalizeCurrentChain = function(self, ...)
    sends[#sends + 1] = {at = cut.stack.clock - from + 1, chainEnds = true}
    return finalize(self, ...)
  end
  while cut.stack.clock < from + frames and not cut.match:hasEnded() do
    cut.match:run()
  end
  queue.push, queue.addChainLink, queue.finalizeCurrentChain = push, addChainLink, finalize

  return sends
end

-- The rows the game deals next under the board and out of matched blocks, as many as asked for, dealt the way the game
-- deals them from a copy of its panel source, so the game deals the same rows after.
local function rowsDealt(stack, risingRows, revealedRows)
  local source = stack.panelSource:clone(stack)
  local generator = stack.panelSource.panelGenerator
  if generator then
    source.panelGenerator.adjacentAccepted = generator.adjacentAccepted
    source.panelGenerator.adjacentDenied = generator.adjacentDenied
  end
  local rising = {}
  for index = 1, risingRows - 1 do
    if generator and source.panelBuffer:len() <= 2 * stack.width then
      source:growPanelBuffer(stack)
    elseif not generator and source.panelBuffer:len() <= 10 * stack.width then
      source.panelBuffer = source:generatePanels(stack)
    end
    rising[index] = source.panelBuffer:sub(1, stack.width)
    source.panelBuffer = source.panelBuffer:sub(stack.width + 1)
  end
  local revealed = {}
  for index = 1, revealedRows do
    revealed[index] = source:getGarbagePanelRowString(stack)
  end

  return rising, revealed
end

-- Logs the situation the cut stack is in now, checked by building it again, and what the sender sends after it.
local function logCut(bot, cut, sendFrames, risingRows, revealedRows)
  local stack = cut.stack
  local budget = InputBudget.standard()
  for clock = 1, stack.clock do
    budget:press(stack.confirmedInput[clock], clock)
  end
  local spent = budget:ages(stack.clock)

  local letterOf, ids = lettersOf(stack)
  local situation = {game = cut.game, level = cut.level, seed = cut.seed, cursor = {stack.cur_row, stack.cur_col},
                     rows = rowsOf(stack, letterOf), fields = {}, cells = {}, pieces = piecesFor(stack, cut.sender), spent = spent}
  local rising = {}
  for col = 1, stack.width do
    rising[col] = tostring(stack.panels[0][col].color)
  end
  situation.rising = {table.concat(rising)}
  local nextRows
  nextRows, situation.revealed = rowsDealt(stack, risingRows, revealedRows)
  for _, row in ipairs(nextRows) do
    situation.rising[#situation.rising + 1] = row
  end
  situation.dropColumns = {}
  for width, at in ipairs(stack.currentGarbageDropColumnIndexes) do
    situation.dropColumns[width] = at
  end
  if stack.nextSpeedIncreaseClock then
    situation.speedUpIn = stack.nextSpeedIncreaseClock - stack.clock
  end

  local problems = {}
  if not cut.sender and #situation.pieces > 0 then
    problems[#problems + 1] = string.format("%d blocks on their way, which a situation with no sender cannot carry",
                                            #situation.pieces)
    situation.pieces = {}
  end
  local _, built = CpuSituations.encodedMatch(situation)
  situation.fields = fieldsBetween(stack, built, ids)
  _, built = CpuSituations.encodedMatch(situation)
  situation.cells = cellsBetween(stack, built, letterOf, lettersOf(built), problems)
  _, built = CpuSituations.encodedMatch(situation)
  local left = cellsBetween(stack, built, letterOf, lettersOf(built), problems)
  for _, cell in ipairs(left) do
    problems[#problems + 1] = string.format("r%d c%d still differs once built", cell.row, cell.col)
  end
  for field, value in pairs(fieldsBetween(stack, built, ids)) do
    problems[#problems + 1] = string.format("%s is %s in the game once built", field, tostring(value))
  end
  levelDifferences(stack.levelData, built.levelData, "levelData", problems)

  bot:log(string.format("%s, cut at clock %d", cut.name, stack.clock))
  bot:log(picture(stack, {rowDigits = 2}))
  bot:log(string.format("%d presses inside the window, %d left", #spent, budget:remaining(stack.clock)))
  if sendFrames > 0 and cut.sender and cut.sender ~= stack then
    situation.sends = sendsAfter(cut, sendFrames)
  end
  local text = situationText(situation)
  for _, problem in ipairs(problems) do
    bot:log("NOT CARRIED: " .. problem)
  end
  bot:log(text)
end

return function(bot)
  local frame = cpuRun.number(bot, "frame", 0)
  local last = cpuRun.number(bot, "until", frame)
  local every = cpuRun.number(bot, "every", 1)
  local index = cpuRun.number(bot, "player", 1)
  local sendFrames = cpuRun.number(bot, "sends", 0)
  local risingRows = cpuRun.number(bot, "rising", 4)
  local revealedRows = cpuRun.number(bot, "revealed", 6)
  if last > frame and sendFrames > every then
    bot:fail("--sends plays the game on past the next cut; keep it within --every")
  end

  quietLogging.quietly(function()
    local cut = gameOf(bot, index)
    for at = frame, last, every do
      while cut.stack.clock < at and not cut.match:hasEnded() do
        cut.match:run()
      end
      logCut(bot, cut, sendFrames, risingRows, revealedRows)
    end
  end)
end
