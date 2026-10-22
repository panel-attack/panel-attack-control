--- Write the state-based CPU's situations as missions a CPU is scored on
--- Each situation becomes a Clear puzzle: its board, the panels that rise under it and the colours its blocks turn into in
--- the training game of its seed, and its blocks as the attack pattern, sent when the situation sends them. Surviving
--- is clearing: the puzzle asks for as many rows of block as the CPU revealed in the situation's frames, at least one.
--- @required cpu  The CPU whose rows set each puzzle's goal, a folder under common/engine/computerPlayers
--- @required out  The puzzle file to write, an absolute path
--- @arg filter  A fragment of a situation's name
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local consts = require("common.engine.consts")
local json = require("common.lib.dkjson")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local HeadlessMission = require("client.src.debug.HeadlessMission")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local PanelGenerator = require("common.engine.PanelGenerator")
local Puzzle = require("common.engine.Puzzle")
local situations = require("common.tests.engine.StateBasedCPUSituations")

-- A training game counts the attack pattern's times from its first frame, countdown included; a puzzle has none.
local COUNTDOWN = consts.COUNTDOWN_START + consts.COUNTDOWN_LENGTH
local RISING_ROWS = 80
local MEASURED_ROWS = 40

-- The sets the situations fall into, by the start of their names, each with the concept it covers.
local SETS = {
  {prefix = "first block", name = "first block lands", concept = "the first block lands on an opening board"},
  {prefix = "three blocks", name = "three blocks land", concept = "three blocks land one behind the other"},
  {prefix = "challenge six", name = "a chain block grows on the telegraph",
   concept = "a block, then a chain block growing a row a link on the telegraph"},
  {prefix = "two blocks", name = "a block waits on a pop", concept = "the second block waits above the first while it pops"},
  {prefix = "a second block", name = "second block lands", concept = "a second block lands as the first is cleared"},
  {prefix = "a third block", name = "third block lands", concept = "a third block lands on two as they are cleared"},
  {prefix = "a tower", name = "a tower under its own chain", concept = "the blocks a chain earned land on the tower it left"},
}

---The rows that rise under a training game of this seed, the one under the board first, and the colours its blocks turn
---into, in order.
---@param seed integer
---@param garbageRows integer
---@return string rising
---@return string revealed
local function generatedRows(seed, garbageRows)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(10), false, "controller")
  match:start()
  local rising = {}
  local function readUnder()
    for col = 1, stack.width do
      rising[#rising + 1] = tostring(stack.panels[0][col].color)
    end
  end
  readUnder()
  for _ = 2, RISING_ROWS do
    stack.panelSource:createNewRow(stack, 0)
    readUnder()
  end
  local revealed = {}
  for _ = 1, garbageRows do
    local row = stack.panelSource:getGarbagePanelRowString(stack)
    for index = 1, #row do
      revealed[#revealed + 1] = tostring(PanelGenerator.PANEL_COLOR_TO_NUMBER[string.sub(row, index, index)])
    end
  end

  return table.concat(rising), table.concat(revealed)
end

---The situation's blocks as a puzzle's attack pattern, sent on the frames the situation sends them.
---@param situation table
---@return table
local function attackPattern(situation)
  local patterns = {}
  for _, block in ipairs(situation.blocks) do
    if block.chain then
      local links = {block.at - COUNTDOWN}
      for _, at in ipairs(block.chain) do
        links[#links + 1] = at - COUNTDOWN
      end
      patterns[#patterns + 1] = {chain = links, chainEndTime = block.chainEnds - COUNTDOWN}
    else
      patterns[#patterns + 1] = {width = block.width, height = block.height, startTime = block.at - COUNTDOWN, metal = false,
                                 chain = false, endsChain = false}
    end
  end

  return {delayBeforeStart = 0, delayBeforeRepeat = 100000, attackPatterns = patterns}
end

---The puzzle a situation becomes, asking for this many rows of block.
---@param situation table
---@param rows integer
---@param why string what the Help Description says about it
---@return table entry a puzzle file's entry
local function entryFor(situation, rows, why)
  local rising, revealed = generatedRows(situation.seed or 1, rows)
  return {
    ["Puzzle Type"] = {"Clear"},
    ["StartTiming"] = "Immediately",
    ["Moves"] = 0,
    ["Stop"] = 0,
    ["Shake"] = 0,
    ["Stack"] = table.concat(situation.rows, "\n"),
    ["PanelBuffer"] = rising,
    ["GarbagePanelBuffer"] = revealed,
    ["AttackPattern"] = attackPattern(situation),
    ["Help Description"] = why,
  }
end

---The entry as a Puzzle the game would load from it.
---@param entry table
---@return Puzzle
local function puzzleOf(entry)
  return Puzzle({goals = {{kind = Puzzle.GOAL_KINDS.clear}}, stack = entry["Stack"], moves = 0, stopTime = 0, shakeTime = 0,
                 startTiming = Puzzle.START_TIMINGS.immediately, panelBuffer = entry["PanelBuffer"],
                 garbagePanelBuffer = entry["GarbagePanelBuffer"], attackPattern = entry["AttackPattern"]})
end

---How many rows of block the CPU revealed by the end of the situation's frames, played as cpu/missions plays a mission,
---and how many it went on to reveal before it died or the mission's time ran out.
---@param cpu string
---@param situation table
---@return integer inWindow
---@return integer inAll
---@return string reason how the longer play ended
local function rowsRevealed(cpu, situation)
  local entry = entryFor(situation, MEASURED_ROWS, "")
  local puzzle = cpuRun.heldForThinking(puzzleOf(entry))
  local checks = {refusedSwaps = 0, overBudget = 0, thought = 0, forced = false}
  local window = situation.frames - COUNTDOWN
  local inWindow = 0
  local attempt = HeadlessMission.attempt(puzzle, function(match, stack)
    local player = cpuRun.withThinkAllowance(HeadlessMission.playerFor(cpu, match, stack), match, stack, checks)
    local run = player.run
    player.run = function(self, playing)
      if playing.stopWatch <= window then
        inWindow = math.floor((#entry["GarbagePanelBuffer"] - #playing.panelSource.garbagePanelBuffer) / playing.width)
      end
      return run(self, playing)
    end
    return player
  end)

  return inWindow, attempt.rowsRevealed, attempt.reason
end

---The set a situation's mission goes in.
---@param situation table
---@return table
local function setOf(situation)
  for _, set in ipairs(SETS) do
    if string.sub(situation.name, 1, #set.prefix) == set.prefix then
      return set
    end
  end
  error("no set for the situation " .. situation.name)
end

---Spells a puzzle entry the way the game's files do, the stack a row to a line.
---@param entry table
---@return string
local function spelled(entry)
  local order = {"Puzzle Type", "StartTiming", "Moves", "Stop", "Shake", "Stack", "PanelBuffer", "GarbagePanelBuffer",
                 "AttackPattern", "Help Description"}
  local lines = {}
  for _, key in ipairs(order) do
    local value = entry[key]
    local text
    if key == "Stack" then
      text = '"' .. string.gsub(value, "\n", "\n             ") .. '"'
    else
      text = json.encode(value, {keyorder = {"delayBeforeStart", "delayBeforeRepeat", "attackPatterns", "width", "height",
                                             "startTime", "metal", "chain", "endsChain", "chainEndTime"}})
    end
    lines[#lines + 1] = '          "' .. key .. '": ' .. text
  end

  return "        {\n" .. table.concat(lines, ",\n") .. "\n        }"
end

return function(bot)
  local cpu = bot:arg("cpu")
  local out = bot:arg("out")
  local filter = bot:arg("filter") or ""
  local bySet, setOrder = {}, {}
  quietLogging.quietly(function()
    for _, situation in ipairs(situations) do
      if string.find(situation.name, filter, 1, true) then
        local inWindow, inAll, reason = rowsRevealed(cpu, situation)
        -- one more than the window's, where the CPU got there, so the puzzle is not won before the window's danger is past
        local rows = math.max(1, inAll > inWindow and inWindow + 1 or inWindow)
        local why = string.format("From StateBasedCPUSituations, \"%s\" (%s). Surviving is clearing: %s revealed %d rows of block "
                                  .. "in the situation's %d frames and %d before it %s, so the puzzle asks for %d.%s", situation.name,
                                  setOf(situation).concept, cpu, inWindow, situation.frames - COUNTDOWN, inAll,
                                  reason == "failed" and "died" or "ran out of time", rows,
                                  situation.open and (" Open in the situations: " .. situation.open .. ".") or "")
        bot:log(string.format("%-80s window=%-2d all=%-2d %-8s asks=%d", situation.name, inWindow, inAll, reason, rows))
        local set = setOf(situation)
        if not bySet[set.name] then
          bySet[set.name] = {}
          setOrder[#setOrder + 1] = set
        end
        table.insert(bySet[set.name], spelled(entryFor(situation, math.max(1, rows), why)))
      end
    end
  end)
  local sets = {}
  for _, set in ipairs(setOrder) do
    sets[#sets + 1] = string.format('    {\n      "Set Name": %s,\n      "Description": %s,\n      "Puzzles": [\n%s\n      ]\n    }',
                                    json.encode(set.name), json.encode("Concept: " .. set.concept .. ". From the situations "
                                                                       .. "in common/tests/engine/StateBasedCPUSituations.lua."),
                                    table.concat(bySet[set.name], ",\n"))
  end
  local file = assert(io.open(out, "w"))
  file:write('{\n  "Version": 4,\n  "Puzzle Sets": [\n' .. table.concat(sets, ",\n") .. "\n  ]\n}\n")
  file:close()
  bot:log("wrote " .. out)
end
