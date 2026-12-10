--- Film one part of saving and continuing a Challenge Mode run
--- Writes the game canvas as a PNG every frame into --out, with frames.tsv beside them: one line per frame
--- holding what the script is doing, a readout of the easiest difficulty's run (stage, continues and each
--- stage's time and continues) for a caption track, and the time the frame was shot, since writing a shot
--- slows the game's frames while its clock keeps real time. --clip picks the part: menu (Continue and New Game with an
--- unfinished run and the records beside them, and New Game alone without one), leave (the warning when leaving
--- mid-stage), quitBefore (a stage in progress, left running for a force quit), quitAfter (the menu after relaunching),
--- nextStage (continuing the run past its stage), finish (beating a whole new run, then its best time in the menu),
--- lastPlayedBefore (playing another difficulty before the game is closed), lastPlayedAfter (the menu after relaunching).
--- @required out the absolute directory the frames go into
--- @required clip menu, leave, quitBefore, quitAfter, nextStage, finish, lastPlayedBefore or lastPlayedAfter
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local DIFFICULTY = 1
local LAST_PLAYED_DIFFICULTY = 3
local COUNTDOWN_FRAMES = 190
local GARBAGE_FRAMES = 10
local LOOK_FRAMES = 150

-- frames as minutes, seconds and hundredths
---@param frames integer
---@return string
local function formatClock(frames)
  local seconds = frames / 60
  return string.format("%d:%05.2f", math.floor(seconds / 60), seconds % 60)
end

-- The run being played, or else the saved unfinished run of the difficulty
---@return table?
local function getCurrentRun()
  local room = GAME.battleRoom
  if room and room.run then
    return room.run
  end
  return challengeRuns.getSavedRun(DIFFICULTY)
end

-- One line of the run's records: its stage and continues, then the time and continues of each stage played
---@return string
local function describeRunRecords()
  local run = getCurrentRun()
  if not run then
    return "Breezy: no unfinished run"
  end
  local parts = {string.format("Breezy run: stage %d, %d continues", run.stageIndex, run.continues)}
  for index, stage in ipairs(run.stages) do
    if #stage.attempts > 0 then
      parts[#parts + 1] = string.format("stage %d: %s, %d continues, %d attempts", index, formatClock(stage.expendedTime), stage.continues,
                                        #stage.attempts)
    end
  end
  return table.concat(parts, "   |   ")
end

-- Opens the Challenge Mode menu from the main menu
---@param bot ScriptBot
local function openChallengeMenu(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
end

-- Continues the easiest difficulty's unfinished run into character select
---@param bot ScriptBot
local function continueRun(bot)
  if not challengeRuns.selectContinue(bot) then
    bot:fail("no challenge_continue entry, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tap("z", 20)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  menus.claimDevices(bot, {"z"})
end

-- Waits out the countdown of the stage that just started
---@param bot ScriptBot
local function waitForCountdown(bot)
  if not bot:waitForState(function(state)
    return (state.matchClock or 0) > COUNTDOWN_FRAMES
  end, 600) then
    bot:fail("the challenge stage never got past its countdown: " .. bot:summarizeState())
  end
end

-- Pauses the match and presses the pause menu's back
---@param bot ScriptBot
local function pauseAndPressLeave(bot)
  bot:tap(menus.PLAYER_KEYS[1].start, 20)
  menus.chooseEntry(bot, "leave", true)
end

-- Ends the running stage in the player's favour by emptying the simulated opponent's health
local function emptyOpponentsHealth()
  local scene = gameState.getTopScene()
  for _, stack in ipairs(scene.match.stacks) do
    local health = stack.engine.healthEngine
    if health then
      health.framesToppedOutToLose = 0
      health.currentLines = health.height
    end
  end
end

-- Starts a new run of the selected difficulty and its first stage
---@param bot ScriptBot
local function startNewRunsFirstStage(bot)
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  menus.claimDevices(bot, {"z"})
  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  waitForCountdown(bot)
end

local function filmMenu(bot, film)
  openChallengeMenu(bot)
  if not challengeRuns.getSavedRun(DIFFICULTY) then
    bot:fail("the menu clip needs an unfinished Breezy run: " .. challengeRuns.describe(DIFFICULTY))
  end
  film.caption = "Breezy has an unfinished run: Continue and New Game, with the run's records"
  challengeRuns.pickDifficulty(bot, DIFFICULTY)
  challengeRuns.selectContinue(bot)
  bot:wait(LOOK_FRAMES * 2)
  film.caption = "A difficulty without an unfinished run offers New Game, and says no run is in progress"
  challengeRuns.pickDifficulty(bot, DIFFICULTY + 1)
  challengeRuns.openPickedDifficulty(bot)
  bot:wait(LOOK_FRAMES * 2)
  film.caption = "Back on Breezy"
  challengeRuns.pickDifficulty(bot, DIFFICULTY)
  challengeRuns.openPickedDifficulty(bot)
  bot:wait(LOOK_FRAMES)
  film.caption = "New Game asks before throwing the unfinished run away"
  menus.chooseEntry(bot, "challenge_new_game", true)
  bot:wait(LOOK_FRAMES * 2)
  film.caption = "Back keeps the run"
  menus.leaveMenu(bot)
  bot:wait(LOOK_FRAMES)
end

local function filmLeave(bot, film)
  openChallengeMenu(bot)
  film.caption = "Continuing the saved Breezy run"
  bot:wait(LOOK_FRAMES)
  continueRun(bot)
  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  film.caption = "Mid-stage: the continues and stage times in the middle come from the saved run"
  waitForCountdown(bot)
  bot:wait(LOOK_FRAMES)
  film.caption = "Pause offers Leave; picking it warns that leaving counts as a loss"
  pauseAndPressLeave(bot)
  bot:wait(LOOK_FRAMES * 2)
  film.caption = "Back from the warning returns to the pause menu"
  menus.chooseEntry(bot, "back", true)
  bot:wait(LOOK_FRAMES)
  film.caption = "Leave again, then Leave on the warning"
  menus.chooseEntry(bot, "leave", true)
  bot:wait(LOOK_FRAMES)
  menus.chooseEntry(bot, "leave", true)
  bot:waitForScene("CharacterSelectChallengeScene", menus.SCENE_FRAMES)
  film.caption = "Leaving cost a continue"
  bot:wait(LOOK_FRAMES * 2)
end

local function filmQuitBefore(bot, film)
  openChallengeMenu(bot)
  film.caption = "Continuing the saved Breezy run"
  bot:wait(LOOK_FRAMES)
  continueRun(bot)
  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  film.caption = "Stage in progress: it costs no continue while it is played. The game is force quit next"
  waitForCountdown(bot)
  bot:wait(LOOK_FRAMES * 2)
end

local function filmQuitAfter(bot, film)
  film.caption = "Relaunched after kill -9 mid-stage: the abandoned stage cost a continue"
  openChallengeMenu(bot)
  challengeRuns.selectContinue(bot)
  bot:wait(LOOK_FRAMES * 2)
end

local function filmNextStage(bot, film)
  openChallengeMenu(bot)
  film.caption = "Continuing the saved Breezy run"
  bot:wait(LOOK_FRAMES)
  continueRun(bot)
  local stage = getCurrentRun().stageIndex
  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  waitForCountdown(bot)
  film.caption = "Playing the saved stage " .. stage
  bot:wait(LOOK_FRAMES)
  film.caption = "Test shortcut: the script empties the opponent's health so the stage is won quickly"
  emptyOpponentsHealth()
  menus.expectResult(bot, nil, "result")
  bot:wait(LOOK_FRAMES)
  film.caption = "Won: the run moves to stage " .. (stage + 1) .. " and records stage " .. stage .. "'s time"
  menus.dismissResult(bot, nil, "CharacterSelectChallengeScene")
  bot:wait(LOOK_FRAMES)
  menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
  film.caption = "Stage " .. (stage + 1) .. ": the times in the middle show the earlier stages' recorded times"
  waitForCountdown(bot)
  bot:wait(LOOK_FRAMES * 2)
  film.caption = "Leaving stage " .. (stage + 1) .. " through the warning"
  pauseAndPressLeave(bot)
  bot:wait(LOOK_FRAMES)
  menus.chooseEntry(bot, "leave", true)
  bot:waitForScene("CharacterSelectChallengeScene", menus.SCENE_FRAMES)
  bot:wait(LOOK_FRAMES)
  film.caption = "The menu now continues from stage " .. (stage + 1)
  menus.leaveSetup(bot, "CharacterSelectChallengeScene", "MainMenuScene")
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  challengeRuns.selectContinue(bot)
  bot:wait(LOOK_FRAMES * 2)
end

local function filmFinish(bot, film)
  openChallengeMenu(bot)
  challengeRuns.pickDifficulty(bot, DIFFICULTY)
  film.caption = "Breezy before it is beaten: no best time"
  bot:wait(LOOK_FRAMES * 2)
  film.caption = "Test shortcut: the script wins every stage of a new run by emptying the opponent's health"
  startNewRunsFirstStage(bot)
  local stageCount = #GAME.battleRoom.stages
  for stage = 1, stageCount do
    if stage > 1 then
      menus.startMatch(bot, "CharacterSelectChallengeScene", "Game1pChallengeScene")
      waitForCountdown(bot)
    end
    film.caption = "Test shortcut: winning stage " .. stage .. " of " .. stageCount .. " by emptying the opponent's health"
    film.recording = stage == 1
    emptyOpponentsHealth()
    if stage < stageCount then
      menus.dismissResult(bot, nil, "CharacterSelectChallengeScene")
    end
  end
  film.recording = true
  film.caption = "Breezy beaten"
  menus.dismissResult(bot, nil, "ChallengeModeRecapScene")
  bot:wait(LOOK_FRAMES)
  bot:tap("z", 20)
  bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  film.caption = "The Challenge Mode menu shows Breezy's best time and best continues"
  bot:wait(LOOK_FRAMES * 3)
end

local function filmLastPlayedBefore(bot, film)
  openChallengeMenu(bot)
  film.caption = "Playing difficulty " .. LAST_PLAYED_DIFFICULTY
  challengeRuns.pickDifficulty(bot, LAST_PLAYED_DIFFICULTY)
  bot:wait(LOOK_FRAMES)
  startNewRunsFirstStage(bot)
  bot:wait(LOOK_FRAMES)
  film.caption = "Leaving the stage; the game is closed next"
  pauseAndPressLeave(bot)
  menus.chooseEntry(bot, "leave", true)
  bot:waitForScene("CharacterSelectChallengeScene", menus.SCENE_FRAMES)
  bot:wait(LOOK_FRAMES)
end

local function filmLastPlayedAfter(bot, film)
  film.caption = "Relaunched: Challenge Mode opens on difficulty " .. LAST_PLAYED_DIFFICULTY .. ", the one played last"
  openChallengeMenu(bot)
  if challengeRuns.getPickedDifficulty() ~= LAST_PLAYED_DIFFICULTY then
    bot:fail("the menu opened on difficulty " .. tostring(challengeRuns.getPickedDifficulty()) .. ", not " .. LAST_PLAYED_DIFFICULTY)
  end
  bot:wait(LOOK_FRAMES * 3)
end

local clips = {
  menu = filmMenu,
  leave = filmLeave,
  quitBefore = filmQuitBefore,
  quitAfter = filmQuitAfter,
  nextStage = filmNextStage,
  finish = filmFinish,
  lastPlayedBefore = filmLastPlayedBefore,
  lastPlayedAfter = filmLastPlayedAfter,
}

return function(bot)
  local out = bot:getArg("out")
  if not out or out:sub(1, 1) ~= "/" then
    bot:fail("--out must be an absolute directory")
  end
  local clip = clips[bot:getArg("clip", "")]
  if not clip then
    bot:fail("--clip must be menu, leave, quitBefore, quitAfter, nextStage, finish, lastPlayedBefore or lastPlayedAfter")
  end
  os.execute("mkdir -p '" .. out .. "'")
  local tsv = io.open(out .. "/frames.tsv", "w")

  local film = {recording = true, frame = 0, caption = ""}
  bot:watch(function()
    if not film.recording then
      return
    end
    film.frame = film.frame + 1
    bot:takeShot(string.format("%s/%05d.png", out, film.frame))
    tsv:write(film.frame, "\t", film.caption, "\t", describeRunRecords(), "\t", string.format("%.4f", love.timer.getTime()), "\n")
    -- each shot leaves a large image the collector cannot see the size of
    if film.frame % GARBAGE_FRAMES == 0 then
      collectgarbage("collect")
    end
  end)

  clip(bot, film)
  bot:log(challengeRuns.describe(DIFFICULTY))
  film.recording = false
  tsv:close()
  bot:quit()
end
