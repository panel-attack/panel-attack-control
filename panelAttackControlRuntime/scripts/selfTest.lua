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
  "tools.panelAttackControlRuntime.tests.CpuRunTests",
  "tools.panelAttackControlRuntime.tests.HeadlessMatchTests",
  "tools.panelAttackControlRuntime.tests.HeadlessMissionTests",
  "tools.panelAttackControlRuntime.tests.ChallengeMeterTests",
  "tools.panelAttackControlRuntime.tests.BlockCounterTests",
  "tools.panelAttackControlRuntime.tests.CpuFilmTests",
  "tools.panelAttackControlRuntime.tests.PuzzleSetPathTests",
  "tools.panelAttackControlRuntime.tests.PuzzlePathsTests",
  "tools.panelAttackControlRuntime.tests.CpuSeatTests",
  "tools.panelAttackControlRuntime.tests.SeriesFileTests",
  "tools.panelAttackControlRuntime.tests.ChallengersTests",
  "tools.panelAttackControlRuntime.tests.SprtTests",
  "tools.panelAttackControlRuntime.tests.ChainClaimsTests",
  "tools.panelAttackControlRuntime.tests.StateBasedClaimAuditTests",
  "tools.panelAttackControlRuntime.tests.StateBasedWatchTests",
  "tools.panelAttackControlRuntime.tests.StateBasedSituationWatchTests",
  "tools.panelAttackControlRuntime.tests.StateBasedSituationInternalsTests",
  "tools.panelAttackControlRuntime.tests.StateBasedWorkTests",
  "tools.panelAttackControlRuntime.tests.StateBasedAuditTests",
  "tools.panelAttackControlRuntime.tests.OnlineRoomTests",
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
  "tools.panelAttackControlRuntime.tests.DebuggerTreeViewTests",
  "tools.panelAttackControlRuntime.tests.DebuggerTransportTests",
  "tools.panelAttackControlRuntime.tests.DebuggerSceneTests",
  "tools.panelAttackControlRuntime.tests.DebuggerCatalogTests",
  "tools.panelAttackControlRuntime.tests.DebuggerTrackTests",
  "tools.panelAttackControlRuntime.tests.DebuggerTimelineTests",
  "tools.panelAttackControlRuntime.tests.DebuggerPlayerRecorderTests",
  "tools.panelAttackControlRuntime.tests.DebuggerChampionTests",
  "tools.panelAttackControlRuntime.tests.DebuggerPlanCaptureTests",
  "tools.panelAttackControlRuntime.tests.DebuggerPuzzleCutTests",
  "tools.panelAttackControlRuntime.tests.DebuggerPuzzleQueueTests",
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
