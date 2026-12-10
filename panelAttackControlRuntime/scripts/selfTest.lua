--- Run the tests of panelAttackControl itself
--- @arg filter  Run only the test files whose name contains this text
local Launcher = require("tools.panelAttackControlRuntime.Launcher")

local TESTS = {
  "tools.panelAttackControlRuntime.tests.RunConfigTests",
  "tools.panelAttackControlRuntime.tests.HooksTests",
  "tools.panelAttackControlRuntime.tests.WindowTests",
  "tools.panelAttackControlRuntime.tests.WindowlessTests",
  "tools.panelAttackControlRuntime.tests.FontFileTests",
  "tools.panelAttackControlRuntime.tests.ScriptRunnerTests",
  "tools.panelAttackControlRuntime.tests.JobQueueTests",
  "tools.panelAttackControlRuntime.tests.CleanSlateTests",
  "tools.panelAttackControlRuntime.tests.SceneNamesTests",
  "tools.panelAttackControlRuntime.tests.JobRunnerTests",
  "tools.panelAttackControlRuntime.tests.LoveVersionTests",
  "tools.panelAttackControlRuntime.tests.LauncherTests",
  "tools.panelAttackControlRuntime.tests.QuietLoggingTests",
  "tools.panelAttackControlRuntime.cpu.tests.CpuRunTests",
  "tools.panelAttackControlRuntime.cpu.tests.HeadlessMatchTests",
  "tools.panelAttackControlRuntime.cpu.tests.HeadlessMissionTests",
  "tools.panelAttackControlRuntime.cpu.tests.ChallengeMeterTests",
  "tools.panelAttackControlRuntime.cpu.tests.BlockCounterTests",
  "tools.panelAttackControlRuntime.cpu.tests.CpuFilmTests",
  "tools.panelAttackControlRuntime.tests.PuzzleSetPathTests",
  "tools.panelAttackControlRuntime.tests.PuzzlePathsTests",
  "tools.panelAttackControlRuntime.cpu.tests.CpuSeatTests",
  "tools.panelAttackControlRuntime.cpu.tests.SeriesFileTests",
  "tools.panelAttackControlRuntime.cpu.tests.ChallengersTests",
  "tools.panelAttackControlRuntime.cpu.tests.SprtTests",
  "tools.panelAttackControlRuntime.cpu.tests.ChainClaimsTests",
  "tools.panelAttackControlRuntime.cpu.tests.StateBasedClaimAuditTests",
  "tools.panelAttackControlRuntime.cpu.tests.StateBasedWatchTests",
  "tools.panelAttackControlRuntime.cpu.tests.StateBasedSituationWatchTests",
  "tools.panelAttackControlRuntime.cpu.tests.StateBasedSituationInternalsTests",
  "tools.panelAttackControlRuntime.cpu.tests.StateBasedWorkTests",
  "tools.panelAttackControlRuntime.cpu.tests.StateBasedAuditTests",
  "tools.panelAttackControlRuntime.cpu.tests.OnlineRoomTests",
  "tools.panelAttackControlRuntime.tests.PadRepairTests",
  "tools.panelAttackControlRuntime.tests.CpuPlannerTests",
  "tools.panelAttackControlRuntime.tests.CpuPlannerMatchTests",
  "tools.panelAttackControlRuntime.tests.InputDriverBudgetTests",
  "tools.panelAttackControlRuntime.tests.DemoDriverTests",
  "tools.panelAttackControlRuntime.tests.GlossaryDataTests",
  "tools.panelAttackControlRuntime.tests.DemoMatchTests",
  "tools.panelAttackControlRuntime.tests.GarbageStillTests",
  "tools.panelAttackControlRuntime.tests.AccountLoginTests",
  "tools.panelAttackControlRuntime.tests.LevelPresetTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerTreeViewTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerTransportTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerSceneTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerCatalogTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerTrackTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerTimelineTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerPlayerRecorderTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerChampionTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerPlanCaptureTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerPuzzleCutTests",
  "tools.panelAttackControlRuntime.cpu.tests.DebuggerPuzzleQueueTests",
  "tools.panelAttackControlRuntime.tests.TranslationUsesTests",
}

return function(bot)
  local filter = bot:arg("filter")
  local ran, failed = 0, 0
  -- fresh copies of the runtime, so ScriptRunnerTests drives its own runner instead of the one running this script
  Launcher.isolateModules("tools.panelAttackControlRuntime.", function()
    for _, name in ipairs(TESTS) do
      if not filter or string.find(name, filter, 1, true) then
        ran = ran + 1
        local ok, message = pcall(require, name)
        if not ok then
          failed = failed + 1
          bot:log("FAILED " .. name .. ": " .. tostring(message))
        end
      end
    end
  end)

  if ran == 0 then
    bot:fail("no test matches " .. tostring(filter))
  end
  bot:log(string.format("%d of %d test files passed", ran - failed, ran))
  if failed > 0 then
    bot:fail(failed .. " test files failed")
  end
end
