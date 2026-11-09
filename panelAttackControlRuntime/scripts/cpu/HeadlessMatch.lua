-- Real engine matches between two computer players with no window, client scene, server or
-- network involved, for measuring a CPU before it is ever queued to fight.
require("client.src.globals")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")

local HeadlessMatch = {}

---The two computer players of the last match played, left first, for a caller to read what they were held to.
---@type table[]
HeadlessMatch.lastPlayers = {}

---Runs one frame of a match with no client around it, and steps the collector by what the frame allocated.
---An older ComputerPlayer stops the collector while a CPU decides and leaves the client's own allocations to pay that
---work back; headless almost nothing else allocates, and a tournament grew 300 MB a game.
---@param match Match
function HeadlessMatch.runFrame(match)
  local before = collectgarbage("count")
  match:run()
  local allocated = collectgarbage("count") - before
  if allocated > 0 then
    collectgarbage("step", math.floor(allocated))
  end
end

---Runs one genuine two-stack versus match between two named computer players.
---
---Registered with the match rather than pumped by this loop, so a headless match is driven the way
---the game drives a computer player: Match:run asks each one for the frame's input and queues it on
---that stack before the stacks are stepped. One path, so a CPU cannot behave differently here than
---it does in a client.
---@param leftName string a folder under common/engine/computerPlayers
---@param rightName string
---@param seed integer
---@param maxFrames integer
---@param levelNumber integer? the modern level both stacks play at; 10, the standard, unless told otherwise
---@param observe fun(match: Match)? called after every frame the match runs, to read how each side played
---@return "left"|"right"|"draw"
function HeadlessMatch.play(leftName, rightName, seed, maxFrames, levelNumber, observe)
  -- Two copies of one CPU read the same panels off the same generator and press the same keys, so
  -- the game mirrors to a draw at best; and a CPU folder's modules are loaded once per process, so
  -- two players of it share whatever state those modules keep. Neither is a measurement.
  if leftName == rightName then
    error(string.format("%s cannot play itself: measure one CPU on its own in a vs self match instead", leftName), 0)
  end
  local mode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local level = LevelPresets.getModern(levelNumber or 10)
  local left = match:createStackWithSettings(level, false, "controller")
  local right = match:createStackWithSettings(level, false, "controller")
  left:setMaxRunsPerFrame(1)
  right:setMaxRunsPerFrame(1)
  match:addTarget(left, right)
  match:addTarget(right, left)
  match:start()

  match.computerPlayers[1] = ComputerPlayer.load(leftName, left, match)
  match.computerPlayers[2] = ComputerPlayer.load(rightName, right, match)
  HeadlessMatch.lastPlayers = {match.computerPlayers[1], match.computerPlayers[2]}
  for _ = 1, maxFrames do
    HeadlessMatch.runFrame(match)
    if observe then
      observe(match)
    end
    if match:hasEnded() then
      local winners = match:getWinners()
      if #winners ~= 1 then
        return "draw"
      end
      return winners[1] == left and "left" or "right"
    end
  end
  return "draw"
end

return HeadlessMatch
