--- Check Challenge Mode still works after finishing a challenge
--- Beats every stage of the easiest challenge, leaves the recap, opens Challenge Mode again and fails unless
--- the finished challenge and its scenes were released and the player's own input still moves through the menu, picks the difficulty,
--- starts a new challenge and
--- readies into its first stage. Each stage is won by running the opponent's health out once the countdown
--- ends, so the game ends the match and records the win itself.
--- @arg keyboard  Which default keyboard the player claims the challenge with, 1 or 2 (default 1)
--- @flag pad  Claim and drive the challenge with the connected controller instead of a keyboard
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local challengeRuns = require("tools.panelAttackControlRuntime.scripts.lib.challengeRuns")
local LeakCheck = require("tools.panelAttackControlRuntime.LeakCheck")
local Scene = require("client.src.scenes.Scene")

local CLAIM_FRAMES = 25

-- The player's input as actions, sent from a keyboard's keys or from the controller's saved bindings
---@param bot ScriptBot
---@return table controls
---@return string name
local function makeControls(bot)
  if bot:getArg("pad") then
    if not bot:canPadDriveAction("Swap1") then
      bot:fail("--pad needs a connected controller with a saved Swap1 binding: " .. bot:summarizeState())
    end
    -- a direction bound to a stick or hat cannot be sent as a button event, so it goes through the arrow
    -- keys instead and the check is reported as untested for the controller
    local arrows = {Down = "down", Right = "right", Left = "left"}
    local function makeActionPress(name)
      return function(frames)
        if bot:canPadDriveAction(name) then
          bot:pressPadAction(name)
        else
          bot:log("the controller binds " .. name .. " to a stick or hat, so the " .. arrows[name] .. " arrow stands in")
          bot:press(arrows[name])
        end
        bot:wait(frames or 15)
      end
    end
    return {
      claim = function()
        bot:sendPadDown("Swap1")
        bot:wait(CLAIM_FRAMES)
        bot:sendPadUp("Swap1")
      end,
      swap = makeActionPress("Swap1"), down = makeActionPress("Down"), right = makeActionPress("Right"), left = makeActionPress("Left"),
    }, "the controller"
  end

  local keyboard = tonumber(bot:getArg("keyboard", "1"))
  local keys = menus.PLAYER_KEYS[keyboard]
  if not keys then
    bot:fail("--keyboard must be 1 or 2, not " .. tostring(bot:getArg("keyboard")))
  end
  local function makeKeyPress(name)
    return function(frames)
      bot:tap(keys[name], frames or 15)
    end
  end
  return {
    claim = function()
      bot:hold(keys.swap, 0.4)
    end,
    swap = makeKeyPress("swap"), down = makeKeyPress("down"), right = makeKeyPress("right"), left = makeKeyPress("left"),
    backKey = keys.back,
  }, "keyboard " .. keyboard
end

-- Whether the local player still holds an input configuration and whether a battle room is still open
---@return string
local function describeLeftovers()
  local inputConfiguration = GAME.localPlayer.inputConfiguration
  return "battle room " .. tostring(GAME.battleRoom ~= nil) .. ", player holds "
      .. tostring(inputConfiguration and inputConfiguration.deviceType)
end

-- Claims the challenge's player with the controls if character select asks for a device
---@param bot ScriptBot
---@param controls table
local function claim(bot, controls)
  if bot:waitForState(function(state)
    return state.overlayActive == true
  end, 60) then
    controls.claim()
    if not bot:waitForState(function(state)
      return state.overlayActive ~= true
    end, 120) then
      bot:fail("the input device overlay stayed open: " .. bot:summarizeState())
    end
  end
end

-- Readies from the ready button, where the cursor sits on arriving, and waits for the stage to start
---@param bot ScriptBot
---@param controls table
---@return boolean started
local function startStage(bot, controls)
  controls.swap()
  return bot:waitForState(function(state)
    return state.scene == "Game1pChallengeScene"
  end, 300)
end

---@param bot ScriptBot
---@param controls table
local function beatChallenge(bot, controls)
  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  challengeRuns.startNewRun(bot)
  bot:waitForScene("CharacterSelectChallengeScene", 60)
  claim(bot, controls)

  while bot:getSceneName() == "CharacterSelectChallengeScene" do
    local stage = bot:getState().challengeStage
    if not startStage(bot, controls) then
      bot:fail("could not ready into stage " .. tostring(stage) .. ": " .. bot:summarizeState())
    end
    challengeRuns.defeatOpponent(bot)
    if not bot:waitForState(function(state)
      return state.resultText ~= nil
    end, 600) then
      bot:fail("stage " .. tostring(stage) .. " did not end after the opponent's health ran out: " .. bot:summarizeState())
    end
    bot:wait(70)
    controls.swap(10)
    bot:waitForSceneToEnd("Game1pChallengeScene", menus.SCENE_FRAMES)
  end
  bot:log("won every stage")

  bot:waitForScene("ChallengeModeRecapScene", 60)
  bot:takeShot("recap")
  bot:wait(140)
  controls.swap(10)
  bot:waitForScene("MainMenuScene", 120)
  -- the shutdown runs once the transition to the main menu has finished, which the scene name runs ahead of
  bot:wait(30)
  bot:log("after the recap: " .. describeLeftovers())

  local ignore = {}
  for _, scene in ipairs(GAME.navigationStack.scenes) do
    ignore[scene] = true
  end
  local leaks = LeakCheck.find({BattleRoom = BattleRoom, Scene = Scene}, ignore)
  for _, leak in ipairs(leaks) do
    bot:log("the finished challenge leaks a " .. leak.class .. " through " .. leak.path)
  end
  bot:log("the finished challenge was released: " .. tostring(#leaks == 0))
  return #leaks == 0
end

-- Picks the beaten difficulty again with the player's input, which has no unfinished run to ask about: opens its row on a menu of
-- difficulty rows with the swap, or steps an older menu's difficulty stepper away and back. Returns whether the input picked it.
---@param bot ScriptBot
---@param controls table
---@param name string the player's input, for the log
---@return boolean
local function pickDifficulty(bot, controls, name)
  if challengeRuns.hasDifficultyRows() then
    challengeRuns.pickDifficulty(bot, assert(GAME.challengeModeSave:getLastDifficulty(), "beating the run saved no difficulty"))
    controls.swap()
    local opened = challengeRuns.isDifficultyOpen()
    bot:log(name .. " opens the difficulty: " .. tostring(opened))
    bot:takeShot("difficulty-after-recap")
    return opened
  end
  if not bot:selectEntry("difficulty", {exact = true}) then
    bot:fail("no difficulty entry: " .. tostring(bot:getSelectedEntryLabel()))
  end
  local difficulty = bot:getSelectedEntryValue()
  controls.right()
  local steps = bot:getSelectedEntryValue() ~= difficulty
  bot:log(name .. " steps the difficulty: " .. tostring(steps))
  bot:takeShot("difficulty-after-recap")
  if steps then
    controls.left()
  end
  return steps
end

return function(bot)
  local controls, name = makeControls(bot)
  menus.waitForMainMenu(bot)
  bot:log("before the challenge: " .. describeLeftovers())
  local released = beatChallenge(bot, controls)

  menus.openMainMenuEntry(bot, "mm_1_challenge_mode", "ChallengeModeMenuScene")
  local before = bot:getSelectedEntryLabel()
  controls.down()
  local moves = bot:getSelectedEntryLabel() ~= before
  bot:log(name .. " moves the selection: " .. tostring(moves))

  local picks = pickDifficulty(bot, controls, name)

  -- a game with saved runs starts a run from its new game entry, one without from its one start entry
  local startEntry = GAME.challengeModeSave and "challenge_new_game" or "go_"
  if not bot:selectEntry(startEntry, {exact = true}) then
    bot:fail("no " .. startEntry .. " entry: " .. tostring(bot:getSelectedEntryLabel()))
  end
  controls.swap(60)
  local opened = bot:getSceneName() == "CharacterSelectChallengeScene"
  bot:log(name .. " on " .. startEntry .. " opens a new challenge: " .. tostring(opened) .. ", now in " .. tostring(bot:getSceneName()))

  local readied = false
  if opened then
    claim(bot, controls)
    readied = startStage(bot, controls)
    bot:log(name .. " readies into the new challenge's first stage: " .. tostring(readied) .. ", " .. bot:summarizeState())
    if not readied then
      bot:takeShot("stuck-in-character-select")
    end
  end

  if not (released and moves and picks and opened and readied) then
    bot:fail("after finishing a challenge " .. name .. ": released " .. tostring(released) .. ", moves "
             .. tostring(moves) .. ", picks the difficulty " .. tostring(picks) .. ", opens a challenge "
             .. tostring(opened) .. ", readies " .. tostring(readied) .. "; " .. describeLeftovers())
  end
  -- escape on the frame the stage scene is pushed does not reach its pause check yet
  menus.checkClockRuns(bot)
  menus.abortMatch(bot, "CharacterSelectChallengeScene")
  menus.leaveSetup(bot, "CharacterSelectChallengeScene", nil, controls.backKey)
  bot:quit()
end
