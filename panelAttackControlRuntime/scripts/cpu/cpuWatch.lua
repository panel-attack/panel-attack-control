-- Watches the state-based CPU through the one observer it takes, with cpu/stateBased's Watch: its decisions
-- written out, its claims held to the game and its finders to the engine. A player that keeps all that itself, as the
-- state-based CPU did before its observer, or one with no observer at all, is left as it is.
local cpuWatch = {}

local hasWatch, Watch = pcall(require, "tools.panelAttackControlRuntime.scripts.cpu.stateBased.Watch")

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

  local watch = Watch.on(implementation, options)
  if options and options.tracing then
    traced[implementation] = watch
  end

  return watch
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
