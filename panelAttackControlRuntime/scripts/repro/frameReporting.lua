--- One-off: compares what the FPS counter and the Dropped Frames counter report in a Vs Self match with the frame times the loop really had
--- @arg seconds  how long to sample the match (default 10)
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local CustomRun = require("client.src.CustomRun")

local SETTLE_FRAMES = 240

local function percentile(sorted, p)
  return sorted[math.max(1, math.ceil(#sorted * p))]
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  if not menus.readyUp(bot, "CharacterSelectVsSelf") then
    bot:fail("could not ready up on CharacterSelectVsSelf: " .. bot:stateSummary())
  end
  bot:waitForScene("VsSelfGame", menus.SCENE_FRAMES)
  bot:wait(SETTLE_FRAMES)

  local scene = GAME.navigationStack.scenes[#GAME.navigationStack.scenes]
  local seconds = tonumber(bot:arg("seconds", "10"))
  local dts, fpsShown, simPerLoop = {}, {}, {}
  local droppedAtStart = scene.droppedFrameCount
  local clockAtStart = scene.match.engine.clock
  local wallAtStart = love.timer.getTime()
  local originalUpdate = scene.update
  scene.update = function(self, dt)
    local before = self.match.engine.clock
    originalUpdate(self, dt)
    dts[#dts + 1] = CustomRun.runMetrics.dt * 1000
    fpsShown[love.timer.getFPS()] = true
    simPerLoop[#simPerLoop + 1] = self.match.engine.clock - before
  end
  bot:wait(seconds * 60)
  scene.update = nil
  local wall = love.timer.getTime() - wallAtStart

  local sorted = {}
  local over20, over34 = 0, 0
  for i, v in ipairs(dts) do
    sorted[i] = v
    if v > 20 then
      over20 = over20 + 1
    end
    if v > 34 then
      over34 = over34 + 1
    end
  end
  table.sort(sorted)
  local multi = 0
  for _, n in ipairs(simPerLoop) do
    if n > 1 then
      multi = multi + 1
    end
  end
  local shown = {}
  for fps in pairs(fpsShown) do
    shown[#shown + 1] = fps
  end
  table.sort(shown)

  bot:log(string.format("wall %.2fs | loop frames %d (%.1f a second) | getFPS showed %s", wall, #dts, #dts / wall, table.concat(shown, ",")))
  bot:log(string.format("loop frame ms: p50 %.2f p95 %.2f p99 %.2f max %.2f | over 20ms %d | over 34ms %d", percentile(sorted, 0.5),
    percentile(sorted, 0.95), percentile(sorted, 0.99), sorted[#sorted], over20, over34))
  bot:log(string.format("sim frames %d vs wall*60 %.0f | loop frames that ran more than one sim frame %d | Dropped Frames counter +%d",
    scene.match.engine.clock - clockAtStart, wall * 60, multi, scene.droppedFrameCount - droppedAtStart))
  bot:quit()
end
