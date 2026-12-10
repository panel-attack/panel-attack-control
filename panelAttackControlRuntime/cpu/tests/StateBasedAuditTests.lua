-- The state-based CPU's claims and its finders held to the game on missions, through cpu/stateBased's Watch: every plan
-- committed against the board the game has, and every plan ranked played on the engine without changing the game.
local CPU = "StateBasedCPU"
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local ThinkBudget = require("common.engine.computerPlayers.ThinkBudget")
local Watch = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.Watch")

-- The frames a mission is played for.
local MAX_FRAMES = 600

---The mission puzzle of this name.
---@param name string
---@return Puzzle
local function missionNamed(name)
  for _, mission in ipairs(HeadlessMission.loadGameMissions()) do
    if mission.name == name then
      return mission.puzzle
    end
  end
  error("no mission named " .. name)
end

---The first claim the CPU makes on this puzzle that the game does not bear out, or nil.
---@param name string
---@return string?
local function firstClaimNotBorneOut(name)
  local puzzle = missionNamed(name)
  local wrong = nil
  HeadlessMission.attempt(puzzle, function(match, stack)
    local player = HeadlessMission.loadPlayer(CPU, match, stack)
    local modem = player.implementation
    local watch = Watch.on(modem, {claims = true, strict = true})
    local getInput = modem.getInput
    modem.getInput = function(self)
      local differences, claimed, actual, plan = watch:verify()
      if differences and #differences > 0 and not wrong then
        wrong = string.format("%s: frame %d, %d cells apart\n  planner %s\n  game    %s\n  from %s", name, stack.clock,
                              #differences, tostring(claimed), tostring(actual), tostring(plan))
      end

      return getInput(self)
    end

    return player
  end, MAX_FRAMES)

  return wrong
end

-- Every plan committed is held to the board it claimed, on the puzzles where a claim was seen to
-- fail. On the second advanced clear puzzle of set 2 the plan was made on the board after a 111
-- clear and pressed sixty frames before the pop, moving the 9 still sitting there. On the others
-- the claim itself was wrong about the game: a row that rose under the plan, a clear or a block
-- conversion already running at the read that was over by the last press.
local function testEveryClaimComesTrueOnThePuzzlesWhereOneDidNot()
  for _, name in ipairs({
    "puzzle_set_name_advanced_clear_puzzles_2#2",
    "puzzle_set_name_novice_clear_puzzles_1#8",
    "puzzle_set_name_advanced_clear_puzzles_1#7",
    "puzzle_set_name_advanced_clear_puzzles_2#7",
    "puzzle_set_name_advanced_clear_puzzles_3#7",
    "puzzle_set_name_advanced_clear_puzzles_4#3",
    "puzzle_set_name_advanced_clear_puzzles_4#8",
    "puzzle_set_name_advanced_clear_puzzles_4#9",
  }) do
    local wrong = firstClaimNotBorneOut(name)
    assert(not wrong, "a committed plan did not play out as claimed: " .. tostring(wrong))
  end
end

-- The audit plays every plan on offer on the engine to hold its finder to what it claimed. On the eighth novice clear
-- puzzle of set 1, at frame 30, three fresh matches made on the board the queued chain leaves were pressed the frame the
-- queue ran out, into the panels that chain still had in the air, and made no match: the audit counted a claim real play
-- never makes, since it holds such a plan until the cells it relies on have come to rest. Every fresh match the audit
-- presses is pressed when real play would press it, and makes its match.
local function testTheAuditPressesAPlanWhenRealPlayWould()
  local name = "puzzle_set_name_novice_clear_puzzles_1#8"
  local audit = nil
  HeadlessMission.attempt(missionNamed(name), function(match, stack)
    local player = HeadlessMission.loadPlayer(CPU, match, stack)
    player.thinkBudget = ThinkBudget.new(math.huge)
    player.strict = false
    audit = Watch.on(player.implementation, {audit = true}).audit.tallies

    return player
  end, MAX_FRAMES)
  local matches = audit and audit.matches
  assert(matches and matches.checked > 0, name .. ": no fresh match was audited")
  assert(matches.noMatch == 0 and matches.refused == 0,
         string.format("%s: of %d fresh matches the audit pressed, %d made no match and %d had a swap refused", name, matches.checked,
                       matches.noMatch, matches.refused))
end

-- Playing every plan ranked on the engine must not change the game: the audit puts back the passes and the pacing seed it
-- spends, and plays on a shadow of its own.
local function testTheAuditLeavesThePlayAsItWas()
  local name = "puzzle_set_name_novice_clear_puzzles_1#8"
  ---@param audited boolean
  ---@return string pressed every frame's input, in order
  ---@return StateBasedCPUWatch? watch
  local function played(audited)
    local stackPlayed, watch = nil, nil
    HeadlessMission.attempt(missionNamed(name), function(match, stack)
      local player = HeadlessMission.loadPlayer(CPU, match, stack)
      player.thinkBudget = ThinkBudget.new(math.huge)
      player.strict = false
      if audited then
        watch = Watch.on(player.implementation, {audit = true, claims = true})
      end
      stackPlayed = stack

      return player
    end, MAX_FRAMES)

    return table.concat(assert(stackPlayed).confirmedInput), watch
  end
  local plain = played(false)
  local audited, watch = played(true)
  assert(watch and next(watch.audit.tallies) ~= nil, name .. ": the audit played no plan")
  assert(audited == plain, name .. ": audited, the CPU pressed\n" .. audited .. "\nwhere it otherwise pressed\n" .. plain)
end

testEveryClaimComesTrueOnThePuzzlesWhereOneDidNot()
testTheAuditPressesAPlanWhenRealPlayWould()
testTheAuditLeavesThePlayAsItWas()
