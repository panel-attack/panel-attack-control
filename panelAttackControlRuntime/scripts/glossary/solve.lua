--- Work out each glossary demo's Solution from its steps, and write it into the glossary's puzzle file
--- Plays the steps each term's clip lists in guide/glossary.js on its board in guide/glossary-puzzles.json and writes the inputs as the
--- puzzle's Solution. A step's frame may be a range, [first, last], and each frame in it is tried in that order - backwards when first is
--- the later one - until the clip's expect is met. A clip with an expect has the chains and combos made checked against it, and with
--- matches the number of matches of any kind; one that makes something else is reported and its Solution left alone.
--- @required site  The website checkout, the folder guide.html is in
--- @arg term  Only the term with this id
--- @arg page  glossary, the default, howToPlay for the How to Play steps in guide/howToPlay.js and their boards in
---   guide/howToPlay-puzzles.json, or lessons for the examples of the guide's lessons in guide/lessons.js
local InputCompression = require("common.data.InputCompression")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local DemoDriver = require("tools.panelAttackControlRuntime.scripts.glossary.DemoDriver")
local demoMatch = require("tools.panelAttackControlRuntime.scripts.glossary.demoMatch")
local glossaryData = require("tools.panelAttackControlRuntime.scripts.glossary.glossaryData")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

-- how long to keep watching after the last swap, so a chain it set off has finished before what it
-- made is counted
local SETTLE_FRAMES = 600
-- a demo that has not made its last swap by now has a cursor that cannot get where it is sent
local MAX_FRAMES = 3600

---Plays a demo's steps on its board.
---@param puzzle Puzzle
---@param clip table
---@param steps DemoStep[]
---@return string inputs every frame up to and including the last swap
---@return string[] made
---@return string[] problems
---@return integer matches
local function play(puzzle, clip, steps)
  local match = demoMatch.start(puzzle, clip)
  local engine = matchStacks.getPlayerStack(match).engine
  local driver = DemoDriver(steps, clip.pace)
  local watcher = demoMatch.watch(engine)
  local inputs = {}
  local settled = 0
  while not match.engine:hasEnded() and #inputs < MAX_FRAMES and settled < SETTLE_FRAMES do
    local input = driver:getInput(engine)
    if driver:isDone() and input == KeyDataEncoding.idle then
      settled = settled + 1
    else
      inputs[#inputs + 1] = input
    end
    local clock = engine.clock
    engine:receiveConfirmedInput(input)
    match:run()
    if engine.clock == clock then
      break
    end
  end

  local problems = driver.problems
  if not driver:isDone() then
    problems[#problems + 1] = string.format("only %d of %d steps were made", driver.next - 1, #steps)
  end
  return table.concat(inputs), watcher.getGoalsMade(), problems, watcher.countMatches()
end

---@param a string[]
---@param b string[]
---@return boolean
local function areSameGoals(a, b)
  return table.concat(a, ",") == table.concat(b, ",")
end

---Plays a demo and says what went wrong with it, if anything.
---@param puzzle Puzzle
---@param clip table
---@param steps DemoStep[]
---@return string inputs
---@return string[] made
---@return string[] problems
local function attempt(puzzle, clip, steps)
  local inputs, made, problems, matches = play(puzzle, clip, steps)
  if clip.expect and not areSameGoals(made, clip.expect) then
    problems[#problems + 1] = "made " .. table.concat(made, " ") .. " where the clip expects " .. table.concat(clip.expect, " ")
  end
  -- a plain match is neither a chain nor a combo, so a demo of one says how many it makes instead
  if clip.matches and matches ~= clip.matches then
    problems[#problems + 1] = string.format("made %d matches where the clip expects %d", matches, clip.matches)
  end
  return inputs, made, problems
end

---Plays a demo, and when a step gives its frame as a range - [first, last] - tries each frame in it
---until the demo makes what the clip expects, from last to first when first is the later frame, for
---the latest swap that still works. A frame trick works on one frame and nobody should have
---to find which by hand.
---@param puzzle Puzzle
---@param clip table
---@return string inputs
---@return string[] made
---@return string[] problems
---@return string? found which frame a range settled on
local function solveDemo(puzzle, clip)
  for index, step in ipairs(clip.steps) do
    if type(step.frame) == "table" then
      local first, last = step.frame[1], step.frame[2]
      local inputs, made, problems
      for frame = first, last, first <= last and 1 or -1 do
        local steps = {}
        for i, other in ipairs(clip.steps) do
          steps[i] = other
        end
        steps[index] = setmetatable({frame = frame}, {__index = step})
        inputs, made, problems = attempt(puzzle, clip, steps)
        if #problems == 0 then
          return inputs, made, problems, string.format("step %d on frame %d", index, frame)
        end
      end
      problems[#problems + 1] = string.format("no frame of step %d from %d to %d worked", index, first, last)
      return inputs, made, problems
    end
  end
  return attempt(puzzle, clip, clip.steps)
end

return function(bot)
  local site = bot:getArg("site")
  local only = bot:getArg("term")
  local page = glossaryData.getPage(bot:getArg("page"))
  local data = glossaryData.readPuzzleFile(site, page.name)
  local solved, failed = 0, 0

  for _, term in ipairs(glossaryData.readEntries(site, page.name)) do
    local clip = term.clip
    if clip and clip.steps and (not only or term.id == only) then
      local puzzle = glossaryData.loadPuzzle(data, term.id)
      if not puzzle then
        bot:log(term.id .. ": no puzzle set named " .. term.id .. " in " .. page.puzzles)
        failed = failed + 1
      else
        local inputs, made, problems, found
        quietLogging.runQuietly(function()
          inputs, made, problems, found = solveDemo(puzzle, clip)
        end)
        if #problems == 0 then
          local setData = assert(glossaryData.findSetData(data, term.id), "the puzzle was loaded from this set")
          setData["Puzzles"][1]["Solution"] = InputCompression.compressInputString(inputs)
          bot:log(string.format("%s: %d frames, made %s%s", term.id, #inputs, table.concat(made, " "),
                                found and (", " .. found) or ""))
          solved = solved + 1
        else
          bot:log(term.id .. ": " .. table.concat(problems, "; "))
          failed = failed + 1
        end
      end
    end
  end

  if solved > 0 then
    glossaryData.writePuzzleFile(site, data, page.name)
  end
  bot:log(string.format("%d solved, %d failed", solved, failed))
  if failed > 0 then
    bot:fail(failed .. " demos did not do what their clip says")
  elseif solved == 0 then
    bot:fail("no term " .. (only and ("named " .. only .. " ") or "") .. "has a clip with steps")
  end
end
