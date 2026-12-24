-- A glossary demo's board as a match the game can play and draw.
local ClientMatch = require("client.src.ClientMatch")
local GameModes = require("common.data.GameModes")
local filming = require("tools.panelAttackControlRuntime.scripts.lib.filming")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")

local demoMatch = {}

-- the level the puzzles are played at, as the game plays a puzzle's solution back
demoMatch.LEVEL = 10
-- how long a demo is filmed after its last swap unless its clip says, long enough for an x3 to finish
demoMatch.DEFAULT_TAIL = 180

---A started, dressed match holding the puzzle, its stack ready to take inputs a frame at a time.
---@param puzzle Puzzle
---@param clip {vsSelf: boolean?, attacks: table?, frame: boolean?, level: integer?}? the term's clip; vsSelf sends the
--- stack's garbage back to it, as the game's vs self does, for a term about the garbage a board sends, and attacks
--- is an attack file, as training mode reads, whose garbage another stack sends it, for one about the
--- garbage a board receives; frame keeps the stack's frame and the wall under it in the picture; level plays it at another level than
--- demoMatch.LEVEL, for a demo about health, which lasts a single frame there
---@return ClientMatch
function demoMatch.start(puzzle, clip)
  -- the gentlest shake the game's settings allow, so a board that shakes can still be read
  config.shakeIntensity = 0.5
  local mode = puzzle:toGameMode()
  local player = filming.createReplayPlayer(clip and clip.level or demoMatch.LEVEL)
  if clip and clip.vsSelf then
    mode.stackInteraction = GameModes.StackInteractions.SELF
  elseif clip and clip.attacks then
    mode.stackInteraction = GameModes.StackInteractions.ATTACK_ENGINE
    -- a puzzle has no countdown, so the attacks' times are frames of the demo as they are written
    local attacks = {countdownAdjusted = true}
    for key, value in pairs(clip.attacks) do
      attacks[key] = value
    end
    player.settings.attackEngineSettings = attacks
  end
  -- A demo board is mostly gray panels that never match, and the game calls a board with nothing
  -- left to match won - which would end the match, and the film, while the chain it is showing is
  -- still popping. A demo ends when its inputs do, or when its board loses the way a game's does.
  mode.matchRules.stackWinConditions = {}
  local clientMatch = ClientMatch.createFromGameMode({player}, mode, puzzle:toPanelSource(false), false)
  clientMatch:start()
  -- the attack engine's stack counts as local too and can sort ahead of the player's, so the
  -- player's board is put on the left as player 1 the way every other clip draws it
  for index, stack in ipairs(clientMatch.stacks) do
    stack:moveForRenderIndex(index == 1 and 1 or 2)
  end
  filming.prepareForFilming(clientMatch)
  local playerStack = matchStacks.getPlayerStack(clientMatch)
  -- garbage is drawn in its sender's art, and the attack engine's stack is a random character
  for _, stack in ipairs(clientMatch.stacks) do
    stack.character = playerStack.character
  end
  -- The glossary shows the board as the game draws it, shake and all, so the stack's own shake
  -- comes back out from under the one the dressing puts on the instance.
  playerStack.currentShakeOffset = nil
  if not (clip and clip.frame) then
    playerStack.drawFrame = function() end
    playerStack.drawWall = function() end
  end
  playerStack.engine:setMaxRunsPerFrame(1)
  return clientMatch
end

---Starts noting what happens on a stack, frame by frame: every swap, every match, every chain link
---as the chain reaches it - x2, then x3 - every combo by its size, +4, and each time stop or shake
---time that held the stack ends.
---
---Taken off the engine's own signals, the moment a swap is made or a match pops, so a caption timed
---to one lands on the frame the player sees it.
---@param engine Stack
---@return {events: {frame: integer, event: string}[], getGoalsMade: (fun(): string[]), countMatches: (fun(): integer)}
function demoMatch.watch(engine)
  local watcher = {events = {}}
  local function note(event)
    watcher.events[#watcher.events + 1] = {frame = engine.clock, event = event}
  end
  engine:connectSignal("panelsSwapped", watcher, function()
    note("swap")
  end)
  -- the stack rises again once no stop or shake time holds it; rise_lock is left out, as every
  -- swap and fall sets it too
  local held = false
  engine:connectSignal("finishedRun", watcher, function()
    local holding = engine.stop_time > 0 or engine.pre_stop_time > 0 or engine.shake_time > 0
    if held and not holding then
      note("rise")
    end
    held = holding
  end)
  engine:connectSignal("matched", watcher, function(_, _, _, isChainLink, comboSize)
    note("match")
    if isChainLink then
      note("x" .. engine.chain_counter)
    end
    if comboSize > 3 then
      note("+" .. comboSize)
    end
  end)

  ---Every chain by the size it reached and every combo by its size, as goals are written: chains
  ---first, each kind in size order.
  function watcher.getGoalsMade()
    local tally = {chains = {}, combos = {}}
    local function count(counts, size)
      counts[size] = (counts[size] or 0) + 1
    end
    local chain = 0
    for _, noted in ipairs(watcher.events) do
      local kind, size = noted.event:sub(1, 1), tonumber(noted.event:sub(2))
      if kind == "x" and size then
        -- a link no longer than the last one is the start of another chain
        if size <= chain then
          count(tally.chains, chain)
        end
        chain = size
      elseif kind == "+" and size then
        count(tally.combos, size)
      end
    end
    if chain > 0 then
      count(tally.chains, chain)
    end
    return solutionReplay.toGoals(tally)
  end

  ---How many matches were made, of any kind.
  function watcher.countMatches()
    local count = 0
    for _, noted in ipairs(watcher.events) do
      if noted.event == "match" then
        count = count + 1
      end
    end
    return count
  end

  return watcher
end

return demoMatch
