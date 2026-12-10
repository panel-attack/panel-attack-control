--- Hold a CPU's claims to what the game did, across the modes the league measures
--- Plays time attack, vs self, a versus game against itself and challenge stages with the CPU's checks on, through the checkout's StateBasedCPUWatch where the player takes an observer and through the player's own switches where it keeps them: the board each plan said it would leave against the board the game has, every refused swap, every swap pressed from a cursor its route did not lead to, and, where the match has a single stack, each finder's claimed chain, combo and garbage against an engine replay, and the chain each queue claims against the game's own chain counter. The thinking limit is lifted, since checking is not the CPU playing. Missions take the same checks through cpu/missions with CPU_VERIFY and STATE_BASED_CPU_AUDIT set.
--- @required cpu  A folder under common/engine/computerPlayers whose player takes an observer, or offers verify and statistics
--- @arg modes  Comma separated from timeattack, vsself, versus, challenge; all four by default
--- @arg seeds  Games per mode, 2 by default
--- @arg frames  The longest a vs self or versus game runs, 7200 by default
--- @arg level  The level played outside challenge, 10 by default
--- @arg examples  How many disagreements to write out per mode, 4 by default
--- @arg replays  For the replays mode: a file listing saved versus replays one path a line; in each one the CPU's stack (the one whose player is named *_CPU) lost, it is handed to the CPU some frames before its game over while the other stack plays its recorded inputs
--- @arg before  For the replays mode: how many frames before the game over the CPU takes over, 600 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local ChainClaims = require("tools.panelAttackControlRuntime.scripts.cpu.chainClaims")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ChallengeMode = require("client.src.ChallengeMode")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local ThinkBudget = require("common.engine.computerPlayers.ThinkBudget")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

local ReplayV3 = require("common.data.ReplayV3")
local json = require("common.lib.dkjson")

local ALL_MODES = {"timeattack", "vsself", "versus", "challenge"}

-- How many frames before a refused swap are written out with it.
local FRAMES_BEFORE_REFUSAL = 30

-- The watch checking each player, by its implementation, where the player takes an observer.
local watches = setmetatable({}, {__mode = "k"})

---What answers for a player's checks: its watch, or the player itself where it keeps its own. Both name the decision,
---the finders' tallies, the tracing switch and verifyChain alike.
---@param implementation table
---@return table
local function getChecker(implementation)
  return watches[implementation] or implementation
end

---Whether a panel the engine refused the last swap on is matched with a colour a block had not shown when the swap's plan
---read its board, where the player or its watch can say so.
---@param implementation table
---@param stack Stack
---@param panel Panel
---@return boolean
local function wasRefusedOnUnshownColor(implementation, stack, panel)
  local watch = watches[implementation]
  if watch then
    return watch.claims:wasRefusedOnUnshownColor(stack, panel)
  end

  return type(implementation.refusedOnUnshownColor) == "function" and implementation:refusedOnUnshownColor(panel) or false
end

---One line per row, top first: each cell's colour and, beside it, the first letter of its state.
---@param stack Stack
---@return string
local function describeFrame(stack)
  local rows = {}
  for row = stack.height, 1, -1 do
    local colours, states = {}, {}
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      colours[col] = panel.isGarbage and "#" or tostring(panel.color)
      states[col] = panel.state == "normal" and "." or string.sub(panel.state, 1, 1)
    end
    if table.concat(colours) ~= "000000" or row <= 1 then
      rows[#rows + 1] = string.format("r%-2d %s %s", row, table.concat(colours), table.concat(states))
    end
  end

  return string.format("frame %d cursor r%d c%d swaps %d chain %d\n%s", stack.clock, stack.cur_row, stack.cur_col, stack.swapCount, stack.chain_counter,
                       table.concat(rows, "\n"))
end

---@class ClaimFindings
---@field games integer
---@field frames integer
---@field checked integer board claims the game was asked about
---@field wrong integer of those, the ones the game disagreed with
---@field kinds table<string, integer> disagreeing cells by what kind of disagreement
---@field later integer cells of a block not yet sent when the board a claim was planned on was read, left out of the claim
---@field laterClaims integer claims those cells were left out of
---@field examples string[]
---@field shadowChecked integer
---@field shadowWrong integer claims the engine replay also disagreed with the game on
---@field refusals string[] swaps the engine refused, as the player described them, each headed by its game
---@field refusedWhy string[] what the engine refused each swap for, each headed by its game
---@field misplaced string[] swaps pressed from a cursor their route did not lead to, as the player described them, each headed by its game
---@field refusedUnshown integer of the refusals the engine named, those on a match made with a colour a block had not shown when the swap's plan read the board
---@field audit table<string, table> finder tallies summed over the mode's games
---@field chainChecked integer chain claims the game answered, the queue's presses all out
---@field chainShort integer of those, the ones the game's chain counter stopped under
---@field chainOver integer and the ones it went past
---@field chainDropped integer chain claims whose queue was let go of before its presses were out
---@field chainUnseen integer chain claims the game went past out of colours a block had not shown when the plan was made
---@field chainLaterPlan integer chain claims the game did not make but the queue pressed alone did, a later plan on the same chain having changed it
---@field chainExamples string[]

---@return ClaimFindings
local function newFindings()
  return {games = 0, frames = 0, checked = 0, wrong = 0, kinds = {}, later = 0, laterClaims = 0, examples = {}, shadowChecked = 0,
          shadowWrong = 0, refusals = {}, refusedWhy = {}, refusedUnshown = 0, misplaced = {}, audit = {}, chainChecked = 0,
          chainShort = 0, chainOver = 0, chainDropped = 0, chainLaterPlan = 0, chainUnseen = 0, chainExamples = {}}
end

---Which kind of mistake a disagreeing cell is, named the way cpu/missions names them.
---@param difference table
---@return string
local function getMistakeKind(difference)
  if difference.why ~= "color" then
    return difference.why
  end
  if difference.theirs == "#" then
    return difference.mine == "0" and "garbage arrived" or "garbage where a panel was"
  end
  if difference.mine == "#" then
    return "garbage left"
  end

  return difference.mine == "0" and "cleared too early" or (difference.theirs == "0" and "missed a clear" or "wrong colour")
end

---Why the engine refuses a swap of these two panels, in the terms of Stack:canSwap. A panel matched with a colour a block
---had not shown when the plan read the board is named apart, where the player can say so: no plan could see that match.
---@param stack Stack
---@param panel1 Panel
---@param panel2 Panel
---@param implementation table the player, asked through refusedOnUnshownColor
---@return string reason
---@return boolean unshown whether the refusal is on such a match
local function explainRefusal(stack, panel1, panel2, implementation)
  local function describePanel(panel)
    if panel.dont_swap then
      return "held by dont_swap"
    end
    if panel.isGarbage then
      return "garbage"
    end
    return panel.state
  end
  for _, panel in ipairs({panel1, panel2}) do
    if not panel:allowsSwap() then
      local unshown = wasRefusedOnUnshownColor(implementation, stack, panel)
      return string.format("r%dc%d is %s%s", panel.row, panel.column, describePanel(panel),
                           unshown and ", with a colour a block had not shown when the plan read the board" or ""), unshown
    end
  end
  local above = stack.panels[panel1.row + 1]
  if above then
    for _, col in ipairs({panel1.column, panel2.column}) do
      if above[col].state == "hovering" then
        return string.format("r%dc%d above is hovering", panel1.row + 1, col), false
      end
    end
  end
  if panel1.color == 0 and panel2.color == 0 then
    return "both empty", false
  end

  return "air beside a swapping pair", false
end

---Has a player's watch keep every refused swap and every swap pressed off its route as it comes, headed by its game and
---with the frames before it.
---@param watch table StateBasedCPUWatch
---@param implementation table
---@param findings ClaimFindings
local function keepWhatTheWatchFinds(watch, implementation, findings)
  local refused, pressed = watch.refused, watch.pressed
  watch.refused = function(self, cpu, refusal)
    refused(self, cpu, refusal)
    local reports = self.claims.refusals
    findings.refusals[#findings.refusals + 1] = string.format("%s frame %d: %s\n-- the frames before it:\n%s", tostring(implementation.traceLabel),
                                                              cpu.stack.clock, reports[#reports], table.concat(implementation.recentFrames or {}, "\n"))
  end
  watch.pressed = function(self, cpu, input, plan)
    local misplaced = #self.claims.misplaced
    pressed(self, cpu, input, plan)
    if #self.claims.misplaced > misplaced then
      findings.misplaced[#findings.misplaced + 1] = string.format("%s %s\n-- the frames before it:\n%s", tostring(implementation.traceLabel),
                                                                  self.claims.misplaced[#self.claims.misplaced],
                                                                  table.concat(implementation.recentFrames or {}, "\n"))
    end
  end
end

---Turns on the checks a player keeps itself, as the state-based CPU did before it took an observer.
---@param name string
---@param implementation table
---@param findings ClaimFindings
local function checkItsOwn(name, implementation, findings)
  if implementation.verifying == nil or type(implementation.verify) ~= "function" then
    error(name .. " offers no claim checking: its player takes no observer and has no verifying switch or verify method", 0)
  end
  implementation.verifying = true
  implementation.auditing = true
  local swapRefused = implementation.swapRefused
  if swapRefused then
    implementation.swapRefused = function(self, refusal)
      -- Under verification the player raises the refusal with the board, the cursor and the plan beside it; that report
      -- is what is kept, and the refusal is then handled the way play handles it.
      local _, described = pcall(swapRefused, self, refusal)
      local recent = self.recentFrames or {}
      findings.refusals[#findings.refusals + 1] = string.format("%s frame %d: %s\n-- the frames before it:\n%s", tostring(self.traceLabel),
                                                                self.stack.clock, tostring(described), table.concat(recent, "\n"))
      self.verifying = false
      swapRefused(self, refusal)
      self.verifying = true
    end
  end
  local swapMisplaced = implementation.swapMisplaced
  if swapMisplaced then
    implementation.swapMisplaced = function(self, misplaced)
      findings.misplaced[#findings.misplaced + 1] = string.format("%s %s\n-- the frames before it:\n%s", tostring(self.traceLabel), misplaced,
                                                                  table.concat(self.recentFrames or {}, "\n"))
      swapMisplaced(self, misplaced)
    end
  end
end

---Loads the CPU with its checks on and nothing charged for them. A refused swap is recorded and then
---handled the way play handles it, rather than raised: raised, it would idle every frame after it.
---@param name string
---@param stack Stack
---@param match Match
---@param findings ClaimFindings
---@return table player
local function loadCheckedPlayer(name, stack, match, findings)
  local player = ComputerPlayer.load(name, stack, match)
  player.thinkBudget = ThinkBudget.new(math.huge)
  player.strict = false
  local implementation = player.implementation
  local watch = cpuWatch.on(implementation, {claims = true, audit = true})
  if watch then
    watches[implementation] = watch
    keepWhatTheWatchFinds(watch, implementation, findings)
    player.verify = function()
      return watch:verify()
    end
    player.statistics = function()
      return watch:getStatistics()
    end
  else
    checkItsOwn(name, implementation, findings)
  end
  local canSwap = stack.canSwap
  stack.canSwap = function(self, panel1, panel2)
    local allowed, cost = canSwap(self, panel1, panel2)
    if not allowed and math.abs(panel1.column - panel2.column) == 1 and not self.do_countdown and self.clock > 1 then
      local plan = tostring(getChecker(implementation).lastSwapPlan or "no plan"):match("^[^\n]*")
      local reason, unshown = explainRefusal(self, panel1, panel2, implementation)
      if unshown then
        findings.refusedUnshown = findings.refusedUnshown + 1
      end
      findings.refusedWhy[#findings.refusedWhy + 1] = string.format("%s frame %d %s; %s", tostring(implementation.traceLabel), self.clock,
                                                                    reason, plan)
    end
    return allowed, cost
  end

  return player
end

---Asks the player whether the board it planned for is the board the game has, and records the answer.
---@param player table
---@param stack Stack
---@param findings ClaimFindings
---@param label string which game this is, for an example
---@param exampleLimit integer
local function checkClaim(player, stack, findings, label, exampleLimit)
  local differences, claimed, actual, plan, shadow, later = player:verify()
  if not differences then
    return
  end
  findings.checked = findings.checked + 1
  if later and #later > 0 then
    findings.later = findings.later + #later
    findings.laterClaims = findings.laterClaims + 1
  end
  if shadow and shadow.differences then
    findings.shadowChecked = findings.shadowChecked + 1
    if #shadow.differences > 0 then
      findings.shadowWrong = findings.shadowWrong + 1
    end
  end
  if #differences == 0 then
    return
  end
  findings.wrong = findings.wrong + 1
  local kinds = {}
  for _, difference in ipairs(differences) do
    local kind = getMistakeKind(difference)
    findings.kinds[kind] = (findings.kinds[kind] or 0) + 1
    kinds[kind] = true
  end
  if #findings.examples < exampleLimit then
    local describePanel = {}
    for kind in pairs(kinds) do
      describePanel[#describePanel + 1] = kind
    end
    table.sort(describePanel)
    local engine = "no engine replay"
    if shadow and shadow.differences then
      engine = #shadow.differences == 0 and "the engine replay matched the game" or
                   string.format("the engine replay was %d cells from the game too", #shadow.differences)
    end
    findings.examples[#findings.examples + 1] = string.format(
      "%s frame %d, %d cells apart (%s); %s\n    planner %s\n    game    %s\n    from %s", label, stack.clock, #differences,
      table.concat(describePanel, ", "), engine, tostring(claimed), tostring(actual), (tostring(plan):gsub("\n", "\n    ")))
  end
end

---The engine's chain counter as a chain: 0 is no chain, 2 is x2.
---@param counter integer
---@return string
local function formatChain(counter)
  return counter == 0 and "no chain" or ("x" .. counter)
end

---Asks the player whether the chain its queue claimed is the chain the game made, and records the answer.
---@param implementation table
---@param stack Stack
---@param findings ClaimFindings
---@param label string
---@param exampleLimit integer
local function checkChain(implementation, stack, findings, label, exampleLimit)
  local checker = getChecker(implementation)
  if type(checker.verifyChain) ~= "function" then
    return
  end
  local claimed, peak, plan, dropped, replayed, unseen = checker:verifyChain()
  if not claimed then
    return
  end
  if dropped then
    findings.chainDropped = findings.chainDropped + 1
    return
  end
  findings.chainChecked = findings.chainChecked + 1
  local verdict = ChainClaims.getVerdict(claimed, peak, replayed, unseen)
  if verdict == "right" then
    return
  end
  -- More than claimed, out of colours a block had not shown yet when the plan was made, is nothing the plan could see.
  if verdict == "unseen" then
    findings.chainUnseen = findings.chainUnseen + 1
    return
  end
  -- The queue alone made the claim: the game answered after a later plan pressed on the same chain, so the plan was right.
  if verdict == "laterPlan" then
    findings.chainLaterPlan = findings.chainLaterPlan + 1
    return
  end
  if verdict == "short" then
    findings.chainShort = findings.chainShort + 1
  else
    findings.chainOver = findings.chainOver + 1
  end
  if #findings.chainExamples < exampleLimit then
    local alone = replayed and ("; its queue alone made " .. formatChain(replayed)) or ""
    findings.chainExamples[#findings.chainExamples + 1] = string.format("%s frame %d, claimed %s, the game made %s%s\n    from %s", label,
      stack.clock, formatChain(claimed), formatChain(peak), alone, (tostring(plan):gsub("\n", "\n    ")))
  end
end

---Adds the player's own finder tallies to the mode's.
---@param player table
---@param findings ClaimFindings
local function addAudit(player, findings)
  local counted = player:statistics()
  for finder, tally in pairs(counted and counted.audit or {}) do
    findings.audit[finder] = findings.audit[finder] or {}
    for key, value in pairs(tally) do
      findings.audit[finder][key] = (findings.audit[finder][key] or 0) + value
    end
  end
end

-- A window of frames to print every decision and the queued presses in, as "from-to", for following one refusal.
local TRACE_FROM, TRACE_TO = string.match(os.getenv("CLAIMS_TRACE") or "", "^(%d+)-(%d+)$")
TRACE_FROM, TRACE_TO = tonumber(TRACE_FROM), tonumber(TRACE_TO)
local traced = {}

---Logs the player's latest decision and its queue while the stack is inside the traced window.
---@param implementation table
---@param stack Stack
local function traceDecisions(implementation, stack)
  if not TRACE_FROM or stack.clock < TRACE_FROM or stack.clock > TRACE_TO then
    return
  end
  local checker = getChecker(implementation)
  checker.tracing = true
  if checker.lastDecision ~= implementation.tracedDecision then
    implementation.tracedDecision = checker.lastDecision
    traced[#traced + 1] = "TRACE " .. tostring(implementation.traceLabel) .. " " .. tostring(checker.lastDecision)
  end
  if os.getenv("CLAIMS_TRACE_BOARDS") then
    traced[#traced + 1] = describeFrame(stack)
  end
  local counted = {}
  implementation.tracedFound = implementation.tracedFound or {}
  for key, value in pairs(checker.found or {}) do
    if type(value) == "number" and value ~= (implementation.tracedFound[key] or 0) then
      counted[#counted + 1] = key
    end
    implementation.tracedFound[key] = value
  end
  table.sort(counted)
  traced[#traced + 1] = (string.format("TRACE %s frame %d cursor r%d c%d queue %s %s", tostring(implementation.traceLabel), stack.clock, stack.cur_row, stack.cur_col,
                            table.concat(implementation.plannedInputs or {}), table.concat(counted, ",")))
end

---Runs a built match to its end or the frame cap, checking every CPU in it each frame.
---@param match Match
---@param seats {player: table, stack: Stack, label: string}[]
---@param maxFrames integer
---@param findings ClaimFindings
---@param exampleLimit integer
local function runChecked(match, seats, maxFrames, findings, exampleLimit)
  -- A refused or misplaced swap is reported headed by its game, and the first can come on the first frame.
  for _, seat in ipairs(seats) do
    seat.player.implementation.traceLabel = seat.label
  end
  for _ = 1, maxFrames do
    match:run()
    findings.frames = findings.frames + 1
    for _, seat in ipairs(seats) do
      local implementation = seat.player.implementation
      implementation.recentFrames = implementation.recentFrames or {}
      local recent = implementation.recentFrames
      recent[#recent + 1] = describeFrame(seat.stack)
      if #recent > FRAMES_BEFORE_REFUSAL then
        table.remove(recent, 1)
      end
      checkClaim(seat.player, seat.stack, findings, seat.label, exampleLimit)
      checkChain(implementation, seat.stack, findings, seat.label, exampleLimit)
      implementation.traceLabel = seat.label
      traceDecisions(implementation, seat.stack)
    end
    if match:hasEnded() then
      break
    end
  end
  for _, seat in ipairs(seats) do
    addAudit(seat.player, findings)
  end
  findings.games = findings.games + 1
end

---Builds a single-stack match, the CPU seated on it.
---@param modeId string
---@param seed integer
---@param level integer
---@param name string
---@param findings ClaimFindings
---@param selfTarget boolean whether the stack's garbage comes back to it
---@return Match match
---@return table seat
local function startSoloMatch(modeId, seed, level, name, findings, selfTarget)
  local mode = GameModes.getPreset(modeId)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
  stack:setMaxRunsPerFrame(1)
  if selfTarget then
    match:addTarget(stack, stack)
  end
  match:start()
  local player = loadCheckedPlayer(name, stack, match, findings)
  match.computerPlayers[1] = player

  return match, {player = player, stack = stack}
end

local function checkTimeAttack(context, findings)
  for index = 1, context.seeds do
    local seed = cpuRun.getSeed(index)
    local match, seat = startSoloMatch(GameModes.IDs.ONE_PLAYER_TIME_ATTACK, seed, context.level, context.name, findings, false)
    seat.label = "seed " .. seed
    runChecked(match, {seat}, 8000, findings, context.examples)
  end
end

local function checkVsSelf(context, findings)
  for index = 1, context.seeds do
    local seed = cpuRun.getSeed(index)
    local match, seat = startSoloMatch(GameModes.IDs.ONE_PLAYER_VS_SELF, seed, context.level, context.name, findings, true)
    seat.label = "seed " .. seed
    runChecked(match, {seat}, context.frames, findings, context.examples)
  end
end

local function checkVersus(context, findings)
  local level = LevelPresets.getModern(context.level)
  for index = 1, context.seeds do
    local seed = cpuRun.getSeed(index)
    local match = Match(GeneratorSource(seed, true), GameModes.getPreset(GameModes.IDs.ONE_PLAYER_VS_SELF).matchRules)
    local left = match:createStackWithSettings(level, false, "controller")
    local right = match:createStackWithSettings(level, false, "controller")
    left:setMaxRunsPerFrame(1)
    right:setMaxRunsPerFrame(1)
    match:addTarget(left, right)
    match:addTarget(right, left)
    match:start()
    local seats = {{stack = left, label = "seed " .. seed .. " left"}, {stack = right, label = "seed " .. seed .. " right"}}
    for seatIndex, seat in ipairs(seats) do
      seat.player = loadCheckedPlayer(context.name, seat.stack, match, findings)
      match.computerPlayers[seatIndex] = seat.player
    end
    runChecked(match, seats, context.frames, findings, context.examples)
  end
end

local function checkChallenge(context, findings)
  local stages = ChallengeMode.createStages(ChallengeMode, cpuRun.CHALLENGE_DIFFICULTY)
  local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE)
  for index = 1, context.seeds do
    for _, stage in ipairs(stages) do
      local seed = cpuRun.getSeed(index)
      local match = Match(GeneratorSource(seed, true), mode.matchRules)
      local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
      stack:setMaxRunsPerFrame(1)
      local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
      match:addTarget(challenger, stack)
      match:addTarget(stack, challenger)
      match:start()
      local player = loadCheckedPlayer(context.name, stack, match, findings)
      match.computerPlayers[1] = player
      runChecked(match, {{player = player, stack = stack, label = string.format("stage %d seed %d", stage.index, seed)}}, 36000,
                 findings, context.examples)
    end
  end
end

---A saved replay's match, built and started, every stack running one frame a run.
---@param path string
---@return Match? match nil where the file is not a replay
---@return table? data the decoded file
local function loadReplayMatch(path)
  local handle = io.open(path, "r")
  if not handle then
    return nil
  end
  local data = json.decode(handle:read("*a"))
  handle:close()
  local replay = data and ReplayV3.createFromTable(data, true)
  if not replay then
    return nil
  end
  local match = Match.createFromReplay(replay)
  for _, each in ipairs(match.stacks) do
    if each.setMaxRunsPerFrame then
      each:setMaxRunsPerFrame(1)
    end
  end
  match:start()

  return match, data
end

---Which of a replay's stacks a CPU played, by its player's name.
---@param data table
---@return integer?
local function findCpuSeat(data)
  for index, stack in ipairs(data.metadata and data.metadata.stacks or {}) do
    if string.find(stack.name or "", "_CPU$") then
      return index
    end
  end

  return nil
end

local function checkReplays(context, findings)
  local list = context.replays and io.open(context.replays, "r")
  if not list then
    error("--replays takes a file listing replay paths one a line", 0)
  end
  for path in list:lines() do
    local match, data = loadReplayMatch(path)
    local seat = data and findCpuSeat(data)
    if match and seat then
      local stack = match.stacks[seat]
      while not match:hasEnded() do
        match:run()
      end
      if stack.game_over_clock and stack.game_over_clock > 0 then
        local takeOver = math.max(1, stack.game_over_clock - context.before)
        match = loadReplayMatch(path)
        ---@cast match Match
        stack = match.stacks[seat]
        while stack.clock < takeOver and not match:hasEnded() do
          match:run()
        end
        for at = #stack.confirmedInput, stack.clock + 1, -1 do
          stack.confirmedInput[at] = nil
        end
        local player = loadCheckedPlayer(context.name, stack, match, findings)
        match.computerPlayers[seat] = player
        local label = string.format("%s at %d", path:match("[^/]*$"), takeOver)
        runChecked(match, {{player = player, stack = stack, label = label}}, context.before * 3, findings, context.examples)
      end
    end
  end
  list:close()
end

local modes = {
  timeattack = checkTimeAttack,
  vsself = checkVsSelf,
  versus = checkVersus,
  challenge = checkChallenge,
  replays = checkReplays,
}

---Writes out what one mode found.
---@param bot ScriptBot
---@param mode string
---@param findings ClaimFindings
local function report(bot, mode, findings)
  bot:log(string.format("== %s: %d games, %d frames; board claims %d, the game disagreed with %d (%.1f%%); engine replay checked %d, disagreed %d; refused swaps %d, %d of them on a match made with a colour a block had not shown; swaps pressed off their route %d",
                        mode, findings.games, findings.frames, findings.checked, findings.wrong,
                        100 * findings.wrong / math.max(1, findings.checked), findings.shadowChecked, findings.shadowWrong,
                        #findings.refusals, findings.refusedUnshown, #findings.misplaced))
  local kinds = {}
  for kind, count in pairs(findings.kinds) do
    kinds[#kinds + 1] = {kind = kind, count = count}
  end
  table.sort(kinds, function(left, right) return left.count > right.count end)
  for _, entry in ipairs(kinds) do
    bot:log(string.format("   %-26s %d cells", entry.kind, entry.count))
  end
  if findings.later > 0 then
    bot:log(string.format("   not counted: %d cells over %d claims were a block not yet sent when the claim's board was read",
                          findings.later, findings.laterClaims))
  end
  for _, line in ipairs(traced) do
    bot:log(line)
  end
  traced = {}
  for _, why in ipairs(findings.refusedWhy) do
    bot:log("   denied " .. why)
  end
  local withFrames = os.getenv("CLAIMS_REFUSAL_FRAMES")
  for _, misplaced in ipairs(findings.misplaced) do
    bot:log("   off route " .. (withFrames and misplaced:gsub("\n", "\n      ") or misplaced:match("^[^\n]*")))
  end
  if withFrames then
    for index = 1, #findings.refusals do
      bot:log("   refused " .. (findings.refusals[index]:gsub("\n", "\n      ")))
    end
  end
  local names = {}
  for finder in pairs(findings.audit) do
    names[#names + 1] = finder
  end
  table.sort(names)
  if #names > 0 then
    bot:log("   finder       checked  held  no match  mid-cascade  refused live/proj/unseen   chain right/over/under   combo right/over/under   block right/over/under")
  end
  for _, finder in ipairs(names) do
    local t = findings.audit[finder]
    bot:log(string.format("   %-12s %7d %5d %9d %12d %8d %4d/%d/%-4d   %9d %5d %6d   %9d %5d %6d   %9d %5d %6d", finder, t.checked or 0, t.held or 0,
                          t.noMatch or 0,
                          t.midCascade or 0, t.refused or 0, t.refusedLive or 0, t.refusedProjected or 0, t.refusedUnseen or 0, t.chainRight or 0, t.chainOver or 0, t.chainUnder or 0,
                          t.comboRight or 0, t.comboOver or 0, t.comboUnder or 0, t.garbageRight or 0, t.garbageOver or 0,
                          t.garbageUnder or 0))
  end
  for _, example in ipairs(findings.examples) do
    bot:log("   " .. example)
  end
  bot:log(string.format("   chain claims %d, the game disagreed with %d (%d short, %d over); %d the queue alone made, a later plan on the same chain changed; %d went past the claim on colours a block had not shown yet; %d not checked, their queue dropped",
                        findings.chainChecked, findings.chainShort + findings.chainOver, findings.chainShort, findings.chainOver,
                        findings.chainLaterPlan, findings.chainUnseen, findings.chainDropped))
  for _, example in ipairs(findings.chainExamples) do
    bot:log("   " .. example)
  end
end

return function(bot)
  local context = {
    name = bot:getArg("cpu"),
    seeds = cpuRun.getNumberArg(bot, "seeds", 2),
    frames = cpuRun.getNumberArg(bot, "frames", 7200),
    level = cpuRun.getNumberArg(bot, "level", 10),
    examples = cpuRun.getNumberArg(bot, "examples", 4),
    replays = bot:getArg("replays"),
    before = cpuRun.getNumberArg(bot, "before", 600),
  }
  local chosen = {}
  for mode in string.gmatch(bot:getArg("modes") or table.concat(ALL_MODES, ","), "[^,]+") do
    if not modes[mode] then
      bot:fail("--modes takes " .. table.concat(ALL_MODES, ", ") .. " or replays; got " .. mode)
    end
    chosen[#chosen + 1] = mode
  end

  quietLogging.runQuietly(function()
    for _, mode in ipairs(chosen) do
      local started = love.timer.getTime()
      local findings = newFindings()
      modes[mode](context, findings)
      report(bot, mode, findings)
      bot:log(string.format("   (%.0fs)", love.timer.getTime() - started))
    end
  end)
end
