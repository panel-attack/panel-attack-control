-- Watches the state-based CPU through the one observer it takes, with cpu/stateBased's Watch: its decisions
-- written out, its claims held to the game and its finders to the engine. A player that keeps all that itself, as the
-- state-based CPU did before its observer, or one with no observer at all, gets no watch; enableClaimChecks switches on
-- the checks of one that keeps its own.
local ThinkBudget = require("common.engine.computerPlayers.ThinkBudget")
local hasWatch, Watch = pcall(require, "tools.panelAttackControlRuntime.scripts.cpu.stateBased.Watch")

local cpuWatch = {}

-- The watches that write every decision out, by player.
local traced = setmetatable({}, {__mode = "k"})

---A watch on a player, nil where the player takes no observer or the checkout has no watch to give it.
---@param implementation table the player's implementation
---@param options table? StateBasedCPUWatchOptions
---@return table? watch StateBasedCPUWatch
function cpuWatch.on(implementation, options)
  if not hasWatch or type(implementation.setObserver) ~= "function" then
    return nil
  end

  local watch = Watch(implementation, options)
  if options and options.tracing then
    traced[implementation] = watch
  end

  return watch
end

---Plays a player the way cpu/claims plays it: thinking unlimited, since checking is not the CPU playing, and its claims
---checked and its finders audited, through a watch where it takes an observer and through its own switches where it
---keeps its checks itself. There a refused swap is handled the way play handles it rather than raised, once onRefusal
---has seen it: raised, it would idle every frame after it.
---@param player table the computer player
---@param onRefusal fun(implementation: table, refusal: table)? called with each refused swap, for a player that keeps its
---own checks
---@return table? checker the watch, or the implementation where it keeps its own checks; nil where it has neither
function cpuWatch.enableClaimChecks(player, onRefusal)
  player.thinkBudget = ThinkBudget.new(math.huge)
  player.strict = false
  local implementation = player.implementation
  local watch = cpuWatch.on(implementation, {claims = true, audit = true})
  if watch then
    return watch
  end
  if implementation.verifying == nil or type(implementation.verify) ~= "function" then
    return nil
  end
  implementation.verifying = true
  implementation.auditing = true
  local swapRefused = implementation.swapRefused
  if swapRefused then
    implementation.swapRefused = function(self, refusal)
      if onRefusal then
        onRefusal(self, refusal)
      end
      self.verifying = false
      swapRefused(self, refusal)
      self.verifying = true
    end
  end

  return implementation
end

---The last decision a player made, written out, where STATE_BASED_CPU_TRACE asks for every ranking: off the player's
---tracing watch, attached the first time it is asked where cpuWatch.on attached none, or off the player where it keeps
---its own.
---@param implementation table the player's implementation
---@return string?
function cpuWatch.getLastDecision(implementation)
  if implementation.lastDecision ~= nil or not os.getenv("STATE_BASED_CPU_TRACE") then
    return implementation.lastDecision
  end
  if traced[implementation] == nil then
    traced[implementation] = cpuWatch.on(implementation, {tracing = true}) or false
  end
  local watch = traced[implementation]

  return watch and watch.lastDecision or nil
end

return cpuWatch
