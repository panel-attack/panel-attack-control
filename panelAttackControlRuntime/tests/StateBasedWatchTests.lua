-- Watching a game must not change it: StateBasedCPUWatch holds each plan to the board it claims, and a pass the claim
-- spends moves every later yield of the decision, so a game played watched would read its boards on other frames than the
-- game that ships. The audit is held to the same on a mission, in StateBasedAuditTests: a training match's attack
-- patterns keep the engine's shadow from it.
local CPU = "StateBasedCPU"
local CpuSituations = require("common.tests.engine.CpuSituations")
local Watch = require("tools.panelAttackControlRuntime.scripts.cpu.stateBased.Watch")

-- Training seed 20263048's opening, with two blocks sent at it: plans are claimed on live boards with clears running.
local OPENING = {"020100", "016501", "152623", "215362", "621613", "135452"}
local SITUATION = {name = "opening of seed 20263048", rows = OPENING, seed = 20263048, frames = 1200,
                   blocks = {{width = 6, height = 2, at = 300}, {width = 4, height = 1, at = 700}}}

---The presses the player made over the situation, watched or not.
---@param options StateBasedCPUWatchOptions?
---@return string[] pressed
---@return StateBasedCPUWatch? watch
local function played(options)
  local pressed, watch = {}, nil
  CpuSituations.play(CPU, SITUATION, function(stack, player)
    if options and not watch then
      watch = Watch.on(player.implementation, options)
    end
    if watch and watch.claims then
      watch:verify()
      watch:verifyChain()
    end
    pressed[#pressed + 1] = stack.confirmedInput[stack.clock] or ""
  end, true)

  return pressed, watch
end

local plain = played()
local watchedPresses, watch = played({claims = true})
---@cast watch -nil
assert(watch.commits > 0, "the opening claims plans")
assert(#plain == #watchedPresses, string.format("watched, the game ran %d frames against %d", #watchedPresses, #plain))
for frame, input in ipairs(plain) do
  assert(watchedPresses[frame] == input,
         string.format("watched, frame %d pressed %s where the game that ships pressed %s", frame, watchedPresses[frame], input))
end
