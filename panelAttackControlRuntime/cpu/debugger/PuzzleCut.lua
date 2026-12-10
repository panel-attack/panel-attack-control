-- Turns a paused board into a puzzle draft: the stack, rising and revealed rows, the garbage on its
-- way with its drop columns, stop and shake, and the cursor, with where it was cut from
local PanelGenerator = require("common.engine.PanelGenerator")
local PuzzleSource = require("common.engine.PuzzleSource")
local Puzzle = require("common.engine.Puzzle")

local PuzzleCut = {}

PuzzleCut.DRAFT_VERSION = 1
-- rows the draft carries under the board after row 0; past them a puzzle rises filler rows the game never dealt
PuzzleCut.RISING_ROWS = 4
-- an attack pattern repeats, so it waits this long before sending its blocks again
PuzzleCut.ATTACK_REPEAT = 3600
-- how far past the cut the attacks a sender's attack engine goes on to send are written out
PuzzleCut.ATTACK_HORIZON = 3600

-- Every panel that is not at rest, as "row,col state", for the draft's warnings
---@param stack table
---@return string[]
local function listUnsettledPanels(stack)
  local found = {}
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color ~= 0 and panel.state ~= "normal" then
        found[#found + 1] = string.format("%d,%d %s%s", row, col, panel.state, panel.isGarbage and " (block)" or "")
      end
    end
  end

  return found
end

-- The board as the puzzle file writes it, top row first, the empty rows above the top left out
---@param stack table
---@return string[] rows
function PuzzleCut.toStackRows(stack)
  local rows = {}
  for row = 1, #stack.panels do
    rows[row] = stack.panels[row]
  end
  local text = Puzzle.toPuzzleString(rows)
  local lines = {}
  for start = 1, #text, stack.width do
    local line = text:sub(start, start + stack.width - 1)
    if #lines > 0 or line ~= string.rep("0", stack.width) then
      lines[#lines + 1] = line
    end
  end

  return lines
end

-- A generator row as colours, its shock markers read as the colour they stand for
---@param row string
---@return string
local function toPlainColors(row)
  return (row:gsub("%a", function(letter)
    return tostring(PanelGenerator.PANEL_COLOR_TO_NUMBER[letter] or 9)
  end))
end

-- The rows still to rise under the board: row 0 first, then the next ones the panel source deals
---@param stack table
---@param count integer rows after row 0
---@return string
function PuzzleCut.getRisingRows(stack, count)
  local rows = {}
  local colours = {}
  for col = 1, stack.width do
    colours[col] = tostring(stack.panels[0][col].color)
  end
  rows[1] = table.concat(colours)

  local source = stack.panelSource
  if source.TYPE == PuzzleSource.TYPE then
    -- a puzzle turns its whole buffer into panels at the start; those not risen yet wait in source.panels, top first
    for start = 1, #source.panels - stack.width + 1, stack.width do
      if #rows > count then
        break
      end
      local row = {}
      for col = 0, stack.width - 1 do
        row[#row + 1] = tostring(source.panels[start + col].color)
      end
      rows[#rows + 1] = table.concat(row)
    end
  elseif source.growPanelBuffer then
    local upcoming = source:clone(stack)
    while upcoming.panelBuffer:len() < count * stack.width do
      upcoming:growPanelBuffer(stack)
    end
    for index = 1, count do
      rows[#rows + 1] = toPlainColors(upcoming.panelBuffer:sub((index - 1) * stack.width + 1, index * stack.width))
    end
  end
  local text = table.concat(rows)

  return text:find("^9*$") and "" or text
end

-- Rows of the board's blocks still to be revealed, each block counted once; a clearing block has already
-- had its bottom row dealt and counts only the rows above it
---@param stack table
---@return integer
local function blockRows(stack)
  local seen, rows = {}, 0
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage and not seen[panel.garbageId] then
        seen[panel.garbageId] = true
        rows = rows + panel.height
      end
    end
  end

  return rows
end

-- The rows clearing blocks are turning into, bottom row first, as the source dealt them when the clear began.
-- A puzzle cut here clears the same blocks again and deals its revealed rows bottom up, so these come first.
---@param stack table
---@return string[]
local function listDealtRows(stack)
  local rows = {}
  for row = 1, #stack.panels do
    local line, dealt = {}, false
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage and panel.state == "matched" and panel.y_offset == -1 and panel.color ~= 9 then
        line[col] = tostring(panel.color)
        dealt = true
      else
        line[col] = "9"
      end
    end
    if dealt then
      rows[#rows + 1] = table.concat(line)
    end
  end

  return rows
end

-- The rows matched blocks turn into: those clearing blocks were already dealt, then the next count the source deals
---@param stack table
---@param count integer rows after the dealt ones
---@return string
function PuzzleCut.getRevealedRows(stack, count)
  local rows = listDealtRows(stack)
  local upcoming = stack.panelSource:clone(stack)
  for _ = 1, count do
    rows[#rows + 1] = upcoming:getGarbagePanelRowString(stack)
  end

  return table.concat(rows)
end

-- The clock a sender earns its garbage on, so the times of what it sent read relative to the cut
---@param sender table
---@return integer
local function getSenderClock(sender)
  return sender.attackEngine and sender.attackEngine.stopWatch or sender.clock
end

-- One block on its way, its times relative to the cut
---@param garbage table
---@param clock integer the clock its frameEarned counts on
---@param where string "staged" (on the sender's telegraph), "transit" (handed over at arrives) or "waiting" (on the stack's own queue)
---@param arrives integer? frames until it is handed over, for "transit"
---@return table
local function toIncomingPiece(garbage, clock, where, arrives)
  local piece = {width = garbage.width, height = garbage.height, isChain = garbage.isChain or false, isMetal = garbage.isMetal or false,
                 where = where, earned = garbage.frameEarned - clock, arrives = arrives}
  if garbage.isChain and garbage.linkTimes then
    piece.links = {}
    for index, at in ipairs(garbage.linkTimes) do
      piece.links[index] = at - clock
    end
    piece.growing = garbage.finalized == false
    piece.endsAt = garbage.finalizedClock and garbage.finalizedClock - clock or nil
  end

  return piece
end

-- The stacks whose garbage goes to stack
---@param stack table
---@param match table?
---@return table[]
local function listSenders(stack, match)
  local senders = {}
  if match and match.garbageTargets then
    for senderIndex, targets in pairs(match.garbageTargets) do
      for _, target in ipairs(targets) do
        if target == stack then
          senders[#senders + 1] = match.stacks[senderIndex]
        end
      end
    end
  end

  return senders
end

-- Everything on its way to the stack: on a sender's telegraph, in transit, and handed over but not dropped
---@param stack table
---@param match table?
---@return table[] incoming
function PuzzleCut.listIncoming(stack, match)
  local pieces = {}
  for _, sender in ipairs(listSenders(stack, match)) do
    local queue = sender.outgoingGarbage
    local clock = getSenderClock(sender)
    if queue then
      for index = #queue.stagedGarbage, 1, -1 do
        pieces[#pieces + 1] = toIncomingPiece(queue.stagedGarbage[index], clock, "staged")
      end
      local timers = queue.transitTimers
      for index = timers.first, timers.last do
        local at = timers[index]
        for _, garbage in ipairs(queue.garbageInTransit[at] or {}) do
          pieces[#pieces + 1] = toIncomingPiece(garbage, clock, "transit", at - stack.clock)
        end
      end
    end
  end
  for index = #stack.incomingGarbage.stagedGarbage, 1, -1 do
    pieces[#pieces + 1] = toIncomingPiece(stack.incomingGarbage.stagedGarbage[index], stack.clock, "waiting")
  end
  for _, piece in ipairs(pieces) do
    local columns = stack.garbageSizeDropColumnMaps[piece.width]
    piece.col = columns and columns[stack.currentGarbageDropColumnIndexes[piece.width]]
  end

  return pieces
end

-- One piece of garbage as the game holds it, a plain copy the puzzle file can keep. Where it was earned on the board only
-- places the telegraph's attack animation, so it is left out.
---@param garbage table
---@return table
local function copyGarbage(garbage)
  local copy = {width = garbage.width, height = garbage.height, isChain = garbage.isChain or false, isMetal = garbage.isMetal or false,
                frameEarned = garbage.frameEarned, finalized = garbage.finalized, finalizedClock = garbage.finalizedClock}
  if garbage.linkTimes then
    copy.linkTimes = {}
    for index, linkTime in ipairs(garbage.linkTimes) do
      copy.linkTimes[index] = linkTime
    end
  end

  return copy
end

-- The garbage queues on the cut frame as the game holds them, with the game's own clocks: the sender's (its telegraph and the
-- garbage in transit, keyed by the clock it is handed over on) and the stack's own. Clocks count on the stack's next frame,
-- which is StartClockReference.
---@param stack table
---@param match table?
---@return integer startClockReference
---@return table? outgoingGarbage nil when nothing is on its way from a sender
---@return table? incomingGarbage nil when the stack's own queue is empty
---@return string[] warnings
function PuzzleCut.copyGarbageQueues(stack, match)
  local now = stack.stopWatch
  local warnings = {}
  local outgoingGarbage
  local senders = listSenders(stack, match)
  if #senders > 1 then
    warnings[#warnings + 1] = "only the first of " .. #senders .. " senders' garbage queues is kept"
  end
  local sender = senders[1]
  if sender then
    local queue = sender.outgoingGarbage
    local staged, inTransit = {}, {}
    for index, garbage in ipairs(queue.stagedGarbage) do
      staged[index] = copyGarbage(garbage)
    end
    local timers = queue.transitTimers
    local anyInTransit = false
    for index = timers.first, timers.last do
      local at = timers[index]
      if at < now then
        warnings[#warnings + 1] = "garbage the stack was due at clock " .. at .. " was not handed over by the cut and is left out"
      else
        local delivery = {}
        for deliveryIndex, garbage in ipairs(queue.garbageInTransit[at] or {}) do
          delivery[deliveryIndex] = copyGarbage(garbage)
        end
        inTransit[tostring(at)] = delivery
        anyInTransit = true
      end
    end
    if #staged > 0 or anyInTransit then
      outgoingGarbage = {stagedGarbage = #staged > 0 and staged or nil, garbageInTransit = anyInTransit and inTransit or nil}
    end
  end

  local incomingGarbage
  if #stack.incomingGarbage.stagedGarbage > 0 then
    incomingGarbage = {stagedGarbage = {}}
    for index, garbage in ipairs(stack.incomingGarbage.stagedGarbage) do
      incomingGarbage.stagedGarbage[index] = copyGarbage(garbage)
    end
  end

  return now, outgoingGarbage, incomingGarbage, warnings
end

-- Every attack an attack engine sends from its next frame on, as AttackEngine.run sends them, at the frame relative to now.
-- Its chain links and chain ends stay in the order it sends them, so a link grows the chain still growing at the cut.
---@param engine table AttackEngine
---@param chainGrowing boolean whether its garbage queue has a chain still growing
---@param now integer the stack's next frame
---@return table[] sends {kind = "block"|"link"|"end", pattern, at}
local function listSendsAfter(engine, chainGrowing, now)
  local patterns = engine.attackPatterns
  local sends = {}
  if #patterns == 0 then
    return sends
  end
  local highest = patterns[#patterns].startTime
  for _, pattern in ipairs(patterns) do
    highest = math.max(highest, pattern.startTime)
  end
  local period = engine.delayBeforeRepeat + highest - engine.delayBeforeStart
  local frame = engine.stopWatch
  -- a chain still growing at the horizon is followed to its end
  while frame < engine.stopWatch + PuzzleCut.ATTACK_HORIZON or (chainGrowing and frame < engine.stopWatch + 2 * PuzzleCut.ATTACK_HORIZON) do
    for _, pattern in ipairs(patterns) do
      if frame >= pattern.startTime and (frame - pattern.startTime) % period == 0 then
        if pattern.endsChain then
          if not chainGrowing then
            break
          end
          chainGrowing = false
          sends[#sends + 1] = {kind = "end", at = frame - now}
        elseif pattern.garbage.isChain then
          chainGrowing = true
          sends[#sends + 1] = {kind = "link", at = frame - now}
        else
          sends[#sends + 1] = {kind = "block", pattern = pattern, at = frame - now}
        end
      end
    end
    frame = frame + 1
  end

  return sends
end

-- The attacks the stacks sending at this one go on to send after the cut, as an attack pattern counted from the puzzle's first frame.
-- An attack engine's attacks are written out to the horizon. Any other sender's depend on how it plays on, so they are left out,
-- and a chain it has growing on the telegraph is ended on the first frame at the size it had.
---@param stack table
---@param match table?
---@return table? attackPattern nil when nothing is sent
---@return string[] warnings
function PuzzleCut.buildAttackAfter(stack, match)
  local now = stack.stopWatch
  local patterns, warnings = {}, {}
  for _, sender in ipairs(listSenders(stack, match)) do
    local chainGrowing = sender.outgoingGarbage.currentChain ~= nil
    if sender.attackEngine then
      local chain
      for _, send in ipairs(listSendsAfter(sender.attackEngine, chainGrowing, now)) do
        if send.kind == "block" then
          local garbage = send.pattern.garbage
          patterns[#patterns + 1] = {width = garbage.width, height = garbage.height, startTime = send.at, metal = garbage.isMetal or nil}
        elseif send.kind == "link" then
          if not chain then
            chain = {chain = {}}
            patterns[#patterns + 1] = chain
          end
          chain.chain[#chain.chain + 1] = send.at
        else
          chain = chain or {chain = {}}
          if #chain.chain == 0 then
            patterns[#patterns + 1] = chain
          end
          chain.chainEndTime = send.at
          chain = nil
        end
      end
      if chain then
        warnings[#warnings + 1] = "a chain the attack engine was sending had not ended by the horizon, so it never leaves the telegraph"
      end
    else
      if chainGrowing then
        patterns[#patterns + 1] = {chain = {}, chainEndTime = 0}
        warnings[#warnings + 1] = "a chain was still growing at the cut; the puzzle ends it on its first frame at "
          .. sender.outgoingGarbage.currentChain.height .. " rows"
      end
      warnings[#warnings + 1] = "what the other stack sends after the cut depends on how it plays on, so the puzzle sends nothing more"
    end
  end
  for _, pattern in ipairs(patterns) do
    if (pattern.startTime or pattern.chain[1] or pattern.chainEndTime) < 0 then
      warnings[#warnings + 1] = "the sender was behind the stack at the cut, so an attack falls before the puzzle's first frame"
      break
    end
  end

  if #patterns == 0 then
    return nil, warnings
  end
  return {delayBeforeStart = 0, delayBeforeRepeat = PuzzleCut.ATTACK_REPEAT, attackPatterns = patterns}, warnings
end

-- The column the next block of each width drops at, nil while every width is still on its first column
---@param stack table
---@return integer[]?
function PuzzleCut.dropColumns(stack)
  local columns, moved = {}, false
  for width, map in ipairs(stack.garbageSizeDropColumnMaps) do
    local index = stack.currentGarbageDropColumnIndexes[width]
    columns[width] = map[index]
    moved = moved or index ~= 1
  end

  return moved and columns or nil
end

-- The stack as Version 3 puzzle keys, plus the garbage on its way that the puzzle format has no keys for.
-- The revealed rows are as many as the board's blocks cover, so a GarbagePanelBuffer puzzle is won by
-- clearing every block on the board; with no block on the board and one on its way, a single row: one clear wins.
-- Rows a clearing block has already been dealt come first, so a puzzle cut mid-clear reveals what the game did.
---@param stack table engine stack at the cut frame
---@param match table? its match, to read what the other stacks are sending; nil reads only the stack's own queue
---@param sourcePuzzle table? the puzzle the stack was playing, for its type, timing and swaps left
---@return table puzzle
---@return table[] incoming
---@return string[] warnings what the puzzle leaves out of the board as it was
function PuzzleCut.buildPuzzle(stack, match, sourcePuzzle)
  local warnings = {}
  local pieces = PuzzleCut.listIncoming(stack, match)
  local lines = PuzzleCut.toStackRows(stack)
  local revealCount = blockRows(stack)
  if revealCount == 0 and #listDealtRows(stack) == 0 and #pieces > 0 then
    revealCount = 1
  end

  local puzzleType = "clear"
  if sourcePuzzle and sourcePuzzle.puzzleType ~= "goals" then
    puzzleType = sourcePuzzle.puzzleType
  end
  -- a board that has started running cannot wait for a press, so only an untouched one keeps its puzzle's timing
  local startTiming = "Immediately"
  if sourcePuzzle and stack.clock <= 1 then
    startTiming = Puzzle.START_TIMING_IN_FILE[sourcePuzzle.startTiming]
  end

  -- 0 moves means no limit in a puzzle file, so a moves puzzle with every swap spent keeps its own count
  local moves = 0
  if sourcePuzzle and sourcePuzzle.moves > 0 then
    moves = sourcePuzzle.moves - stack.swapCount
    if moves <= 0 then
      warnings[#warnings + 1] = string.format("all %d moves were used by the cut; Moves keeps %d, since 0 would mean no limit",
                                              sourcePuzzle.moves, sourcePuzzle.moves)
      moves = sourcePuzzle.moves
    end
  end

  local puzzle = {
    ["Puzzle Type"] = puzzleType,
    StartTiming = startTiming,
    Moves = moves,
    Stop = stack.stop_time,
    Shake = stack.shake_time,
    Stack = table.concat(lines, "\n"),
    CursorStartLeft = {Column = stack.cur_col, Row = stack.cur_row},
  }
  local rising = PuzzleCut.getRisingRows(stack, PuzzleCut.RISING_ROWS)
  if rising ~= "" then
    puzzle.PanelBuffer = rising
  end
  local revealed = PuzzleCut.getRevealedRows(stack, revealCount)
  if revealed ~= "" then
    puzzle.GarbagePanelBuffer = revealed
  end
  local attackWarnings
  puzzle.AttackPattern, attackWarnings = PuzzleCut.buildAttackAfter(stack, match)
  local queueWarnings
  puzzle.StartClockReference, puzzle.OutgoingGarbage, puzzle.IncomingGarbage, queueWarnings = PuzzleCut.copyGarbageQueues(stack, match)
  if not puzzle.OutgoingGarbage and not puzzle.IncomingGarbage then
    puzzle.StartClockReference = nil
  end
  puzzle.GarbageDropColumns = PuzzleCut.dropColumns(stack)

  local unsettled = listUnsettledPanels(stack)
  if #unsettled > 0 then
    warnings[#warnings + 1] = "panels not at rest are cut as if they were: " .. table.concat(unsettled, "; ")
  end
  if (stack.pre_stop_time or 0) > 0 then
    warnings[#warnings + 1] = string.format("pre-stop %d is left out; stop + pre-stop is %d", stack.pre_stop_time,
                                            stack.stop_time + stack.pre_stop_time)
  end
  if (stack.displacement or 0) > 0 then
    warnings[#warnings + 1] = "the stack had risen " .. stack.displacement .. " pixels into the next row; the puzzle starts level"
  end
  for _, warning in ipairs(attackWarnings) do
    warnings[#warnings + 1] = warning
  end
  for _, warning in ipairs(queueWarnings) do
    warnings[#warnings + 1] = warning
  end
  if puzzleType == "clear" and not table.concat(lines):find("[%[{]") and #pieces == 0 then
    warnings[#warnings + 1] = "no block on the board or on its way, so a clear puzzle of it is won before the first press"
  end

  return puzzle, pieces, warnings
end

-- Where the cut came from, without the empty fields
---@param item DebuggerItem
---@param track Track
---@param frame integer
---@param seat integer
---@param stack table
---@return table
local function buildProvenance(item, track, frame, seat, stack)
  local source = {}
  for key, value in pairs(item.source or {}) do
    source[key] = value
  end
  source.kind = source.kind or item.kind
  source.itemId = item.id
  source.title = item.title
  source.frame = frame
  source.clock = stack.clock
  source.seat = seat
  source.track = track.spec and track.spec.seats[seat] or track.participant
  source.trackName = track.spec and track.spec.name

  return source
end


-- A slug of the item's id for the draft's file name
---@param item DebuggerItem
---@return string
function PuzzleCut.toSlug(item)
  local slug = tostring(item.id or item.kind or "cut"):lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", "")

  return slug ~= "" and slug or "cut"
end

-- A draft of the puzzle at frame on one seat of a track, ready for PuzzleQueue.writeDraft.
-- The track is moved to frame; its engine match, when it offers one, gives the garbage the other seats are sending.
---@param item DebuggerItem
---@param track Track
---@param frame integer
---@param seat integer
---@param note string?
---@return table draft PuzzleDraft, the draft file DESIGN.md describes
function PuzzleCut.cut(item, track, frame, seat, note)
  track:seek(frame)
  local stack = assert(track:getStacks()[seat], "the track has no stack in seat " .. tostring(seat))
  local match = track.getEngineMatch and track:getEngineMatch() or nil
  local puzzle, incoming, warnings = PuzzleCut.buildPuzzle(stack, match, item.kind == "puzzle" and item.puzzle or nil)

  return {
    Version = PuzzleCut.DRAFT_VERSION,
    createdAt = os.date("%Y-%m-%dT%H:%M:%S"),
    slug = PuzzleCut.toSlug(item),
    note = note or "",
    status = "draft",
    source = buildProvenance(item, track, frame, seat, stack),
    puzzle = puzzle,
    incoming = incoming,
    warnings = warnings,
  }
end

return PuzzleCut
