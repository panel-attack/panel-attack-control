-- What every branch of the catalog builds its items from: the tracks a one-stack item shows, and unstarted engine matches
-- wired the way the measuring commands wire them, so a game opened in the debugger is the game those commands play
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local Champion = require("tools.panelAttackControlRuntime.cpu.debugger.Champion")

local Setups = {}

-- An unstarted engine match for one track of an item, and what it is played with
---@class MatchSetup
---@field match Match its stacks in seat order
---@field puzzle Puzzle? the puzzle being played, for a puzzle item
---@field seed integer? the panel seed, for a generated game
---@field level integer? the level the stacks play at, 10 when not given
---@field maxFrames integer? how long the game may run before it counts as over, the recorder's own cap when not given

-- the level every CPU is measured at
Setups.LEVEL = 10

-- How long each kind of game may run before it counts as over, the same limits the measuring commands use
Setups.MAX_FRAMES = {
  puzzle = 4000,
  challenge = 36000,
  keepTest = 7200,
  series = 36000,
  vsSelf = 7200,
  timeAttack = 8000,
  training = 18000,
}

-- The column header of the champion's track: its league entry, or a plain name when no league is found
---@return string
function Setups.getChampionName()
  local current = Champion.findCurrent()
  return current and current.entry or "Champion"
end

-- The three one-seat tracks a puzzle or one-stack game shows: the player, the champion and the working copy
---@return TrackSpec[]
function Setups.listSoloTracks()
  return {
    {name = "You", seats = {"player"}},
    {name = Setups.getChampionName(), seats = {"champion"}},
    {name = "Working copy", seats = {"working"}},
  }
end

-- The panel source and rules of a puzzle as the game's mission runner plays it, with its attack pattern seated
---@param puzzle Puzzle
---@return MatchSetup
function Setups.buildPuzzleMatch(puzzle)
  local mode = puzzle:toGameMode()
  local match = Match(puzzle:toPanelSource(false), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(Setups.LEVEL), true, "controller")
  stack:setMaxRunsPerFrame(1)
  cpuRun.seatAttacker(match, stack, puzzle)

  return {match = match, puzzle = puzzle, level = Setups.LEVEL, maxFrames = Setups.MAX_FRAMES.puzzle}
end

-- A generated game on a seed: one stack per seat of the track, at the level given, in the mode's rules
---@param modeId GameModeID
---@param seed integer
---@param level integer
---@param spec TrackSpec
---@return Match match
---@return Stack[] stacks in seat order
function Setups.buildGeneratedMatch(modeId, seed, level, spec)
  local mode = GameModes.getPreset(modeId)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stacks = {}
  for seat, participant in ipairs(spec.seats) do
    local stack = match:createStackWithSettings(LevelPresets.getModern(level), participant == "player", "controller")
    stack:setMaxRunsPerFrame(1)
    stacks[seat] = stack
  end

  return match, stacks
end

return Setups
