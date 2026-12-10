-- Films a computer player attempting a mission puzzle, drawn the way the game draws it.
--
-- Run it with:
--   panelAttackControl cpu/film --cpu=<version> --mission=<mission name fragment>
--
-- Why it exists: a mission that fails reports a number of panels left, which says that the version
-- lost without saying what it did. Reading the board out of a log as digits works and is slow to
-- read and easy to misread - the state flags do not line up with the colors, and a transcription
-- slip becomes a wrong conclusion. These are the client's own frames: real panels, real cursor,
-- the cascade actually resolving, so a decision point can be looked at rather than reconstructed.
--
-- It films the version's line and the recorded solution's line for the same puzzle, into two
-- directories, because what matters is nearly always the frame where the two stop agreeing.
local InputCompression = require("common.data.InputCompression")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local puzzleCapture = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleCapture")
local puzzlePaths = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzlePaths")

local cpuFilm = {}

-- Long enough for the slowest mission line, and short enough that a version which stands still
-- does not fill a disk with identical frames.
local MAX_FRAMES = 3600

---A mission's name as its film's directory name: the puzzle set prefix dropped, the case kept.
---@param name string
---@return string
function cpuFilm.toSlug(name)
  return puzzlePaths.toHyphenated((name:gsub("puzzle_set_name_", "")))
end

---The frames on which the swap button was down, which are the only frames a decision shows up on.
---@param inputs string
---@return integer[] frames
function cpuFilm.listSwapFrames(inputs)
  local frames = {}
  for frame = 1, #inputs do
    local bits = KeyDataEncoding.base64decode[inputs:sub(frame, frame)]
    -- unpack order is raise, swap, up, down, left, right
    if bits and bits[2] then
      frames[#frames + 1] = frame
    end
  end

  return frames
end

---The board as characters, one line per row, floor last so it reads the way the picture looks.
---
---Written beside the frames rather than instead of them. The picture is what a position looks like
---and the text is what its coordinates are, and reading coordinates off a picture is exactly the
---step that produces a confident wrong answer.
---@param stack table
---@return string
local function describeBoard(stack)
  local lines = {}
  for row = stack.height, 1, -1 do
    local cells, occupied = "", false
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      local state = panel.state
      local spent = state == "matched" or state == "popping" or state == "popped"
      local mark = "."
      if panel.isGarbage then
        -- Garbage carries no color of its own, so it has to be counted as something standing here
        -- in its own right. Counted by color it reads as empty, and a row that is nothing but a
        -- block is left out of the picture altogether.
        mark = "#"
        occupied = true
      elseif panel.color ~= 0 then
        mark = spent and "*" or tostring(panel.color)
        occupied = true
      end
      cells = cells .. mark
    end
    if occupied or #lines > 0 then
      lines[#lines + 1] = string.format("  %2d %s", row, cells)
    end
  end

  return table.concat(lines, "\n")
end

---Plays the mission, keeping every button that was pressed and the board at each swap.
---@param mission MissionPuzzle
---@param makeDriver fun(match: table, stack: table): table builds the computer player to film
---@return string inputs one character per frame
---@return PuzzleAttempt attempt
---@return string[] decisions the board and cursor at every frame a swap went in
local function recordAttempt(mission, makeDriver)
  local pressed, decisions = {}, {}
  local attempt = HeadlessMission.attempt(mission.puzzle, function(match, stack)
    -- The version is a computer player now, driven by the match rather than pumped by a loop here,
    -- so what it presses is read by wrapping the one call it answers with.
    local player = makeDriver(match, stack)
    local answer = player.implementation.getInput

    player.implementation.getInput = function(...)
      local input = answer(...)
      pressed[#pressed + 1] = input
      local bits = KeyDataEncoding.base64decode[input]
      if bits and bits[2] then
        decisions[#decisions + 1] = string.format("frame %d  swap row %d col %d-%d\n%s",
                                                  #pressed, stack.cur_row, stack.cur_col,
                                                  stack.cur_col + 1, describeBoard(stack))
      end

      return input
    end

    return player
  end, MAX_FRAMES)

  return table.concat(pressed), attempt, decisions
end

---Films one computer player on one puzzle, and the recorded line beside it where there is one.
---@param id string a folder under common/engine/computerPlayers
---@param mission {name: string, puzzle: table}
---@param withMultibar boolean? whether the stop time and health bars are in the picture
---@return table filmed {mission, directory, frames, swaps, attempt}
local function filmMission(id, mission, withMultibar)
  local inputs, attempt, decisions = recordAttempt(mission, function(match, stack)
    return HeadlessMission.loadPlayer(id, match, stack)
  end)
  local directory = "cpuFilm/" .. cpuFilm.toSlug(mission.name) .. "/" .. id
  local frames = puzzleCapture.film(mission.puzzle, inputs, directory, withMultibar)
  love.filesystem.write(directory .. "/decisions.txt",
                        mission.name .. " played by " .. id .. "\n\n"
                        .. table.concat(decisions, "\n\n") .. "\n")

  -- The recorded line for the same board, so the frame where they part company can be seen
  -- rather than worked out. It is written once and left alone on later runs: it cannot change,
  -- and refilming it is most of the time this takes.
  -- With the multibar it is a different picture, kept beside the one without.
  local solutionInto = "cpuFilm/" .. cpuFilm.toSlug(mission.name) .. (withMultibar and "/solutionWithMultibar" or "/solution")
  local solved = mission.puzzle.solution
  if solved and not love.filesystem.getInfo(solutionInto) then
    local line = InputCompression.decompressInputString2(solved)
    puzzleCapture.film(mission.puzzle, line, solutionInto, withMultibar)
    -- The recorded line put through the same reporting, so the two can be read against each
    -- other in one format instead of two.
    local _, _, played = recordAttempt(mission, function(_, stack)
      return HeadlessMission.newSolutionPlayer(mission.puzzle, stack)
    end)
    love.filesystem.write(solutionInto .. "/decisions.txt",
                          mission.name .. " played by the recording\n\n"
                          .. table.concat(played, "\n\n") .. "\n")
  end

  return {mission = mission.name, directory = directory, frames = frames,
          swaps = cpuFilm.listSwapFrames(inputs), attempt = attempt}
end

---Films one computer player against every mission whose name contains the fragment.
---@param id string a folder under common/engine/computerPlayers
---@param fragment string a mission name fragment
---@param withMultibar boolean? whether the stop time and health bars are in the picture
---@return table[] filmed each {mission, directory, frames, swaps, attempt}
function cpuFilm.run(id, fragment, withMultibar)
  local filmed = {}
  for _, mission in ipairs(cpuRun.loadEveryMission()) do
    if mission.name == fragment or mission.name:find(fragment, 1, true) then
      filmed[#filmed + 1] = filmMission(id, mission, withMultibar)
    end
  end

  return filmed
end

---Films one computer player on a board that is no mission: a position cut out of a game, to see
---what is done with it on its own.
---@param id string a folder under common/engine/computerPlayers
---@param name string what the film's directory is called
---@param puzzle table
---@param withMultibar boolean? whether the stop time and health bars are in the picture
---@return table[] filmed the one {mission, directory, frames, swaps, attempt}
function cpuFilm.runPuzzle(id, name, puzzle, withMultibar)
  return {filmMission(id, {name = name, puzzle = puzzle}, withMultibar)}
end

return cpuFilm
