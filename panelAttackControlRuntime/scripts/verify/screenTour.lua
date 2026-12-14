--- Photograph the main menu, every offline screen it opens and a running Vs Self match, for comparing two checkouts
--- Each screen is photographed the same number of frames after it opened, with a fixed character, stage and panel seed,
--- so two runs' shots folders can be compared. Next to each shot, a .layout.txt file lists every element on screen with
--- where the layout put it, for comparing two checkouts' layouts without animations in the way.
--- @arg settle  frames to wait after a screen opens before photographing it, 45 if left out
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- the main menu entries photographed, with the scene each opens. On the nested main menu the input configuration and the options
-- are pages of Settings: Controls, and General as the first page of the options.
local SCREENS = {
  {"mm_1_endless", "EndlessMenuScene"},
  {"mm_1_puzzle", "PuzzleMenuScene"},
  {"mm_1_time", "TimeAttackMenuScene"},
  {"mm_1_vs", "CharacterSelectVsSelfScene"},
  {"mm_1_training", "TrainingMenuScene"},
  {"mm_1_challenge_mode", "ChallengeModeMenuScene"},
  {"mm_2_vs_local", nil},
  {"mm_replay_browser", "ReplayBrowserScene"},
  {"mm_configure", "InputConfigMenuScene", "menu_controls"},
  {"mm_set_name", "SetNameMenuScene"},
  {"mm_options", "OptionsMenuScene", "op_general"},
}
-- long enough for the countdown to finish and panels to be on screen
local MATCH_SETTLE_FRAMES = 240
local MATCH_SEED = 1

-- Leaves the screen with player 1's back key, or escape where that does nothing, until the main menu is back on Home
local function goBackToMainMenu(bot)
  for attempt = 1, 6 do
    if bot:getSceneName() == "MainMenuScene" then
      if menus.isMainMenuNested() then
        menus.goBackToHome(bot)
      end
      return
    end
    bot:tap(attempt % 2 == 1 and menus.PLAYER_KEYS[1].back or "escape", 30)
  end
  bot:waitForScene("MainMenuScene", 120)
end

-- Gives the local player the alphabetically first visible character and stage, so no shot depends on a random roll
local function fixSelections(bot)
  local characterIds = shallowcpy(visibleCharacters)
  local stageIds = shallowcpy(visibleStages)
  table.sort(characterIds)
  table.sort(stageIds)
  GAME.localPlayer:setCharacter(characterIds[1])
  GAME.localPlayer:setStage(stageIds[1])
  bot:log("character " .. characterIds[1] .. ", stage " .. stageIds[1])
end

-- Photographs the options' debug menu, whose entries are switches, with one switch off and then on, and turns it back off
local function photographDebugSwitches(bot, settle)
  menus.openOptionsPage(bot, "op_debug")
  bot:wait(settle)
  bot:takeShot("11a-DebugSwitchesOff")
  menus.chooseEntry(bot, "Show Debug Servers")
  bot:wait(settle)
  bot:takeShot("11b-DebugSwitchesOn")
  bot:tapSelect(20)
  goBackToMainMenu(bot)
end

return function(bot)
  local settle = tonumber(bot:getArg("settle", "45"))
  menus.waitForMainMenu(bot)
  fixSelections(bot)
  bot:wait(settle)
  bot:takeShot("00-MainMenuScene")

  for index, screen in ipairs(SCREENS) do
    local entry, scene, settingsPage = screen[1], screen[2], screen[3]
    -- the nested main menu has no local mode menu, its Multiplayer level starts the modes itself
    local nestedLocalVs = entry == "mm_2_vs_local" and menus.isMainMenuNested()
    local isSettingsPage = settingsPage and menus.isMainMenuNested()
    if nestedLocalVs then
      menus.openLocalMode(bot, "vs")
    elseif isSettingsPage then
      menus.openSettingsPage(bot, settingsPage)
    else
      menus.openMainMenuEntry(bot, entry, scene)
    end
    if bot:getState().overlayActive and nestedLocalVs then
      menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap, menus.PLAYER_KEYS[2].swap})
    elseif bot:getState().overlayActive then
      menus.claimDevices(bot, {menus.PLAYER_KEYS[1].swap})
    end
    bot:wait(settle)
    bot:takeShot(string.format("%02d-%s", index, isSettingsPage and settingsPage or bot:getSceneName()))
    if nestedLocalVs then
      menus.leaveSetup(bot, "CharacterSelect2pScene")
    end
    goBackToMainMenu(bot)
  end

  photographDebugSwitches(bot, settle)

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  -- the match's panel seed comes from math.random
  math.randomseed(MATCH_SEED)
  love.math.setRandomSeed(MATCH_SEED)
  if not menus.readyUp(bot, "CharacterSelectVsSelfScene") then
    bot:fail("could not ready up on CharacterSelectVsSelfScene: " .. bot:summarizeState())
  end
  bot:waitForScene("VsSelfGameScene", menus.SCENE_FRAMES)
  bot:wait(MATCH_SETTLE_FRAMES)
  bot:takeShot(string.format("%02d-VsSelfGameScene", #SCREENS + 1))
  bot:quit()
end
