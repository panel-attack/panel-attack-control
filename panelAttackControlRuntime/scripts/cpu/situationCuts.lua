--- Write the boards the state-based CPU's situation tests play as missions a CPU is scored on
--- Each named board in common/tests/engine/StateBasedCPUSituationTests.lua is put on a stack as the tests put it, the
--- opponent sending what it sent, and left idle until no panel is clearing, falling or swapping; the board it comes to
--- rest on is cut as a Clear puzzle. The puzzle asks for every row of block on the board, on its way and sent after the
--- cut, so a CPU that takes on more than it can clear fails it: as many as clearing them all reveals at the fewest. A board that is not a situation is reported and skipped.
--- @required out  The puzzle file to write, an absolute path
--- @required sets  The sets to write, each SET NAME=CONSTANT+CONSTANT, separated by ;
--- @arg concepts  What each set covers, SET NAME=TEXT, separated by ;
--- @arg cpu  A CPU to play each mission with, logging whether it is solved; a goal it cleared everything short of is fitted to it, and a cut it dies in at once is left out
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local PuzzleCut = require("tools.panelAttackControlRuntime.debugger.PuzzleCut")
local CpuSituations = require("common.tests.engine.CpuSituations")
local HeadlessMission = require("client.src.debug.HeadlessMission")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local Puzzle = require("common.engine.Puzzle")
local PuzzleSet = require("client.src.PuzzleSet")
local json = require("common.lib.dkjson")

local TESTS = "common/tests/engine/StateBasedCPUSituationTests.lua"
local SETTLE_LIMIT = 600
local RISING_ROWS = 60

---The text of a table constructor starting at an opening brace, strings and comments skipped over.
---@param source string
---@param open integer where the brace is
---@return string
local function constructorAt(source, open)
  local depth, index = 0, open
  while index <= #source do
    local char = string.sub(source, index, index)
    if char == '"' or char == "'" then
      index = index + 1
      while string.sub(source, index, index) ~= char do
        index = index + (string.sub(source, index, index) == "\\" and 2 or 1)
      end
    elseif string.sub(source, index, index + 1) == "--" then
      index = (string.find(source, "\n", index, true) or #source) - 1
    elseif char == "{" then
      depth = depth + 1
    elseif char == "}" then
      depth = depth - 1
      if depth == 0 then
        return string.sub(source, open, index)
      end
    end
    index = index + 1
  end
  error("no end to the table at " .. open)
end

---The value of a constant the tests declare as a table, nil with why when it is not one.
---@param source string
---@param name string
---@return table?
---@return string? why
local function constant(source, name)
  local _, finish = string.find(source, "\n%s*local " .. name .. " = {")
  if not finish then
    return nil, "not a table constant of the tests"
  end
  local chunk, problem = load("return " .. constructorAt(source, finish), name, "t", {})
  if not chunk then
    return nil, problem
  end
  local ok, value = pcall(chunk)
  if not ok then
    return nil, value
  end

  return value
end

---The situations a constant holds: itself, or each of a list of them, named.
---@param name string
---@param value table
---@return {name: string, situation: table}[]
local function situationsIn(name, value)
  if value.rows and value.cursor then
    return {{name = name, situation = value}}
  end
  local found = {}
  for index, each in ipairs(value) do
    local situation = each.situation or each
    if type(situation) == "table" and situation.rows and situation.cursor then
      found[#found + 1] = {name = name .. " " .. (each.name or index), situation = situation}
    end
  end

  return found
end

---Every panel on the board that is not at rest.
---@param stack table
---@return integer
local function unsettled(stack)
  local count = 0
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color ~= 0 and panel.state ~= "normal" then
        count = count + 1
      end
    end
  end

  return count
end

-- The engine turns the bottom rows of every block converting together into one row of revealed colours, so blocks
-- side by side on a board row reveal one row between them when they are cleared together.

---The board rows a block stands in, the fewest rows of colours clearing them all reveals.
---@param stack table
---@return integer
local function boardRowsUnderBlock(stack)
  local rows = 0
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      if stack.panels[row][col].isGarbage then
        rows = rows + 1
        break
      end
    end
  end

  return rows
end

---The fewest rows of colours clearing blocks still to land reveals: two narrow enough to land side by side may be
---cleared together.
---@param blocks {width: integer, height: integer}[]
---@return integer
local function fewestRowsOf(blocks)
  local narrow, rows = {}, 0
  for _, block in ipairs(blocks) do
    if block.width >= 6 then
      rows = rows + block.height
    else
      narrow[#narrow + 1] = block
    end
  end
  table.sort(narrow, function(a, b) return a.width > b.width end)
  local paired = {}
  for index, block in ipairs(narrow) do
    if not paired[index] then
      paired[index] = true
      local height = block.height
      for other = #narrow, index + 1, -1 do
        if not paired[other] and block.width + narrow[other].width <= 6 then
          paired[other] = true
          height = math.max(height, narrow[other].height)
          break
        end
      end
      rows = rows + height
    end
  end

  return rows
end

---What the opponent sends after the board came to rest, as an attack pattern counted from the puzzle's first frame, and
---the rows of block it adds.
---@param sends table[] the situation's sends, frames counted from its cut
---@param settled integer the frames the board took to come to rest
---@param chainGrowing boolean whether a chain is growing on the opponent's telegraph at rest
---@param blocks {width: integer, height: integer}[] what is on its way, which the blocks sent are added to
---@return table? attackPattern
local function sendsAfter(sends, settled, chainGrowing, blocks)
  local patterns, chain = {}, nil
  for _, send in ipairs(sends) do
    local at = send.at - settled - 1
    if at >= 0 then
      if send.link then
        if not chain then
          chain = {chain = {}}
          patterns[#patterns + 1] = chain
        end
        -- each link is a row: the first starts a chain's block a row tall, or grows the one on the telegraph
        chain.chain[#chain.chain + 1] = at
        blocks[#blocks + 1] = {width = 6, height = 1}
        chainGrowing = true
      elseif send.chainEnds then
        if not chain then
          chain = {chain = {}}
          patterns[#patterns + 1] = chain
        end
        chain.chainEndTime = at
        chain, chainGrowing = nil, false
      else
        patterns[#patterns + 1] = {width = send.width, height = send.height or 1, startTime = at, metal = false, chain = false,
                                   endsChain = false}
        blocks[#blocks + 1] = {width = send.width, height = send.height or 1}
      end
    end
  end
  if chain and not chain.chainEndTime then
    chain.chainEndTime = chain.chain[#chain.chain] + 1
  end
  if chainGrowing and #patterns == 0 then
    patterns[1] = {chain = {}, chainEndTime = 0}
  end
  if #patterns == 0 then
    return nil
  end

  return {delayBeforeStart = 0, delayBeforeRepeat = 100000, attackPatterns = patterns}
end

---The board of a situation, put on a stack and left to come to rest, cut as a puzzle entry asking for every block.
---@param named {name: string, situation: table}
---@return table? entry
---@return string what happened
local function cut(named)
  local situation = named.situation
  local match, stack, opponent = CpuSituations.encodedMatch(situation)
  CpuSituations.playTheOpponent(match, stack, opponent, situation)
  local start = stack.clock
  while unsettled(stack) > 0 and stack.clock < start + SETTLE_LIMIT and not match:hasEnded() do
    stack:receiveConfirmedInput(KeyDataEncoding.idle)
    match:run()
  end
  if match:hasEnded() or stack.game_over_clock > 0 then
    return nil, "the stack died before it came to rest"
  end
  if unsettled(stack) > 0 then
    return nil, "did not come to rest in " .. SETTLE_LIMIT .. " frames"
  end
  local settled = stack.clock - start
  local puzzle, pieces = PuzzleCut.puzzleFrom(stack, match, nil)
  local chainGrowing, blocks = false, {}
  for _, piece in ipairs(pieces) do
    chainGrowing = chainGrowing or piece.growing == true
    blocks[#blocks + 1] = {width = piece.width, height = piece.height}
  end
  local onTheWay = #blocks
  puzzle.AttackPattern = sendsAfter(situation.sends or {}, settled, chainGrowing, blocks)
  local onTheBoard = boardRowsUnderBlock(stack)
  local coming = fewestRowsOf(blocks)
  local asked = onTheBoard + coming
  if asked == 0 then
    return nil, "no block on the board, on its way or sent"
  end
  puzzle.GarbagePanelBuffer = PuzzleCut.revealedRows(stack, asked)
  puzzle.PanelBuffer = PuzzleCut.risingRows(stack, RISING_ROWS)
  puzzle["Puzzle Type"] = "clear"
  -- at rest, the board can wait for the CPU's first press, which the think allowance holds it to
  puzzle.StartTiming = Puzzle.START_TIMING_IN_FILE.firstInput
  puzzle["Help Description"] = string.format("From %s, %s: the board as it came to rest %d frames after the cut. Clear the "
                                             .. "blocks on the board (%d rows) and the %d on their way or sent after (at least %d "
                                             .. "rows): the puzzle asks for the fewest rows clearing all of them reveals.", TESTS,
                                             named.name, settled, onTheBoard, #blocks, coming)

  return puzzle, string.format("settled in %d, asks %d rows (%d board, %d blocks coming of which %d sent: %d rows)", settled,
                               asked, onTheBoard, #blocks, #blocks - onTheWay, coming)
end

-- A cut the CPU dies in this soon after its clock could have started has had its stop time or its health spent before it
-- was cut, coming to rest or in the game, and is left out: nothing pressed in it can save it.
local DIES_AT_ONCE = 30

---The entry played by the CPU as cpu/missions plays it.
---@param cpu string
---@param entry table
---@return MissionAttempt
local function played(cpu, entry)
  local file = love.filesystem.getSaveDirectory() .. "/situationCut.json"
  local handle = assert(io.open(file, "w"))
  handle:write(json.encode({Version = 3, ["Puzzle Sets"] = {{["Set Name"] = "cut", Puzzles = {entry}}}}))
  handle:close()
  local set = assert(PuzzleSet.loadFromFile("situationCut.json")[1], "the cut does not load")
  local checks = cpuRun.noChecks()
  local attempt = HeadlessMission.attempt(assert(set.puzzles[1], "the cut does not load"),
                                          function(match, stack)
    return cpuRun.checked(HeadlessMission.playerFor(cpu, match, stack), match, stack, checks)
  end)
  attempt.reason = attempt.reason .. " refused=" .. checks.refusedSwaps

  return attempt
end

---Plays the entry with the CPU and fits its goal to what clearing everything revealed: where the CPU cleared every block
---in fewer rows than the count asked, blocks it cleared together that the count kept apart, the puzzle asks for those.
---@param cpu string
---@param entry table
---@return table? entry nil when the CPU dies at once
---@return string
local function fitted(cpu, entry)
  local attempt = played(cpu, entry)
  local asked = math.floor(#entry.GarbagePanelBuffer / 6)
  if attempt.reason:find("^timeout") and attempt.garbageLeft == 0 and attempt.rowsRevealed < asked then
    entry.GarbagePanelBuffer = string.sub(entry.GarbagePanelBuffer, 1, attempt.rowsRevealed * 6)
    entry["Help Description"] = entry["Help Description"] .. string.format(" Clearing them all revealed %d rows, not %d: "
                                                                            .. "blocks were cleared together.",
                                                                            attempt.rowsRevealed, asked)
    attempt = played(cpu, entry)
  elseif attempt.reason:find("^failed") and attempt.frames <= cpuRun.THINK_ALLOWANCE_FRAMES + 2 + DIES_AT_ONCE then
    return nil, string.format("dies %d frames in, its stop time or health spent", attempt.frames)
  end

  return entry, string.format("%s frames=%d rows=%d of %d", attempt.reason, attempt.frames, attempt.rowsRevealed,
                              math.floor(#entry.GarbagePanelBuffer / 6))
end

---Parses NAME=VALUE pairs separated by ;
---@param text string?
---@return table<string, string>, string[] order
local function pairsOf(text)
  local found, order = {}, {}
  for item in string.gmatch(text or "", "[^;]+") do
    local key, value = string.match(item, "^%s*(.-)%s*=%s*(.-)%s*$")
    if key then
      found[key] = value
      order[#order + 1] = key
    end
  end

  return found, order
end

return function(bot)
  local source = assert(love.filesystem.read(TESTS))
  local sets, setOrder = pairsOf(bot:arg("sets"))
  local concepts = pairsOf(bot:arg("concepts"))
  local cpu = bot:arg("cpu")
  local written = {}
  quietLogging.quietly(function()
    for _, setName in ipairs(setOrder) do
      local entries = {}
      for name in string.gmatch(sets[setName], "[^+]+") do
        local value, why = constant(source, name)
        local situations = value and situationsIn(name, value) or {}
        if #situations == 0 then
          bot:log(string.format("skip %-60s %s", name, why or "holds no situation"))
        end
        for _, named in ipairs(situations) do
          local ok, entry, what = pcall(cut, named)
          if not ok then
            bot:log(string.format("skip %-60s threw %s", named.name, tostring(entry)))
          elseif not entry then
            bot:log(string.format("skip %-60s %s", named.name, what))
          else
            local result = ""
            if cpu then
              entry, result = fitted(cpu, entry)
            end
            if entry then
              entries[#entries + 1] = entry
              bot:log(string.format("cut  %-60s %s  %s", named.name, what, result))
            else
              bot:log(string.format("skip %-60s %s", named.name, result))
            end
          end
        end
      end
      if #entries > 0 then
        written[#written + 1] = {["Set Name"] = setName, Description = "Concept: " .. (concepts[setName] or setName)
                                 .. ". Boards from " .. TESTS .. ", cut where they came to rest.", Puzzles = entries}
      end
    end
  end)
  local file = assert(io.open(bot:arg("out"), "w"))
  file:write(json.encode({Version = 3, ["Puzzle Sets"] = written}, {indent = true, keyorder = {"Set Name", "Description", "Puzzles",
    "Puzzle Type", "StartTiming", "Moves", "Stop", "Shake", "CursorStartLeft", "Stack", "PanelBuffer", "GarbagePanelBuffer",
    "GarbageDropColumns", "AttackPattern", "StartClockReference", "OutgoingGarbage", "IncomingGarbage", "Help Description",
    "delayBeforeStart", "delayBeforeRepeat", "attackPatterns", "width", "height", "startTime", "metal", "chain", "endsChain",
    "chainEndTime"}}))
  file:write("\n")
  file:close()
  bot:log("wrote " .. bot:arg("out"))
end
