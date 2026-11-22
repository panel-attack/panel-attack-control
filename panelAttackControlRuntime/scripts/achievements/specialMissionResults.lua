--- Play a mode a special mission is played in, through its menus at level 10, and check the match end hands the
--- achievements what the mission rules read
--- Holds raise from the countdown until the stack tops out, then checks the evaluated match had the mode, level and
--- training preset the mission needs, that every special mission measurement was reported, and that raise counted as
--- held on every frame of play. The log names the measurements.
--- @arg mode timeattack (the default), endless, vsSelf, factory (training's Factory pattern), training6x3 (a custom 6 by 3
--- pattern) or largeGarbage (training's Large Garbage pattern, played at level 8)
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local DEFAULT_LEVEL = 10

-- the one UI system plays training in a scene of its own, the earlier menus in the plain game scene
local TRAINING_GAME = love.filesystem.getInfo("client/src/scenes/TrainingGame.lua") and "TrainingGame" or "GameBase"

local MEASUREMENTS = {
  "combosOfFourOrMore", "combosOfEightOrMore", "sevenOrElevenPlusCombos", "chainSteps", "exactThreeChainsInTenMinutes",
  "linesSentWhileHoldingRaise", "marathonCheckpointsMet", "sentLines", "aliveFrames", "apm", "sixCombosBeforeTallGarbageCleared",
}

local MODES = {
  timeattack = {entry = "mm_1_time", setup = "TimeAttackMenu", game = "TimeAttackGame", mode = "timeattack"},
  endless = {entry = "mm_1_endless", setup = "EndlessMenu", game = "EndlessGame", mode = "endless"},
  vsSelf = {entry = "mm_1_vs", setup = "CharacterSelectVsSelf", game = "VsSelfGame", mode = "vsSelf"},
  factory = {entry = "mm_1_training", setup = "CharacterSelectVsSelf", game = TRAINING_GAME, mode = "training",
             preset = "factory"},
  training6x3 = {entry = "mm_1_training", setup = "CharacterSelectVsSelf", game = TRAINING_GAME, mode = "training",
                 preset = "6x3", width = 6, height = 3},
  largeGarbage = {entry = "mm_1_training", setup = "CharacterSelectVsSelf", game = TRAINING_GAME, mode = "training",
                  preset = "large_garbage", level = 8},
}

-- Moves the selected training menu slider until it shows the value
---@param bot ScriptBot
---@param entry string
---@param value integer
local function setSlider(bot, entry, value)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no " .. entry .. " entry: " .. tostring(bot:selectedText()))
  end
  for _ = 1, 20 do
    local current = bot:entryValue()
    if current == value then
      return
    end
    bot:tap(current < value and "right" or "left", 8)
  end
  bot:fail(entry .. " never reached " .. value)
end

-- The preset id of the pattern the training menu's Garbage Pattern entry shows: the earlier menus' entry holds the pattern
-- itself, the one UI system's choice row the index of the picked choice, whose text names the pattern
---@param bot ScriptBot
---@return string?
local function shownPatternPresetId(bot)
  local value = bot:entryValue()
  if type(value) == "table" then
    return value.presetId
  end
  local patternRow = GAME.navigationStack:getActiveScene().menuScreen:getCurrentLevel().rows[1]
  local choice = patternRow.setting.choices[value]
  return choice and choice.text
end

-- Picks the training pattern and opens character select
---@param bot ScriptBot
---@param setup table
local function chooseTraining(bot, setup)
  if setup.width then
    setSlider(bot, "width", setup.width)
    setSlider(bot, "height", setup.height)
  else
    if not bot:selectEntry("Garbage Pattern", {exact = true}) then
      bot:fail("no Garbage Pattern entry")
    end
    for _ = 1, 10 do
      if shownPatternPresetId(bot) == setup.preset then
        break
      end
      bot:tap("right", 15)
    end
  end
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelf", 60)
end

-- Switches a classic setup to modern through the style selector, whose right is modern, so the level selection shows
---@param bot ScriptBot
local function chooseModernStyle(bot)
  if bot:state().style ~= 1 then
    return
  end
  menus.moveCursorTo(bot, "styleSelection", "left")
  menus.adjustSelection(bot, "right", 1)
  if bot:state().style ~= 2 then
    bot:fail("the style selector did not switch to modern: " .. bot:stateSummary())
  end
end

---@param bot ScriptBot
---@param wanted integer
local function chooseLevel(bot, wanted)
  local level = bot:state().level
  if level == wanted then
    return
  end
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, level < wanted and "right" or "left", math.abs(wanted - level))
  if bot:state().level ~= wanted then
    bot:fail("the level is " .. tostring(bot:state().level) .. ", not " .. wanted)
  end
end

return function(bot)
  local modeName = bot:arg("mode") or "timeattack"
  local setup = MODES[modeName]
  if not setup then
    bot:fail("no mode " .. modeName)
  end

  local evaluated
  local evaluate = GAME.achievements.evaluate
  GAME.achievements.evaluate = function(achievements, measurements, context, mode)
    if context.event == nil then
      evaluated = {measurements = measurements, context = context}
    end
    return evaluate(achievements, measurements, context, mode)
  end

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, setup.entry, setup.mode == "training" and "TrainingMenu" or setup.setup)
  if setup.mode == "training" then
    chooseTraining(bot, setup)
  end
  menus.claimDevices(bot, {"z"})
  local level = setup.level or DEFAULT_LEVEL
  chooseModernStyle(bot)
  chooseLevel(bot, level)
  menus.startMatch(bot, setup.setup, setup.game)
  -- held from the countdown, so every frame of play has raise down
  bot:keyDown("c")
  menus.checkClockRuns(bot)
  bot:shot(modeName .. "-match")
  menus.topOut(bot, {"c"})
  menus.dismissResult(bot, nil, setup.setup)
  GAME.achievements.evaluate = evaluate

  if not evaluated then
    bot:fail("the match end was not evaluated")
    return
  end
  local context, measurements = evaluated.context, evaluated.measurements
  local parts = {}
  for _, name in ipairs(MEASUREMENTS) do
    parts[#parts + 1] = name .. "=" .. tostring(measurements[name])
  end
  bot:log("mode " .. tostring(context.mode) .. ", level " .. tostring(context.level) .. ", preset " .. tostring(context.preset)
          .. ", raise let go " .. tostring(measurements.raiseLetGo) .. "; " .. table.concat(parts, " "))
  if context.mode ~= setup.mode or context.level ~= level or context.preset ~= setup.preset then
    bot:fail("the match was evaluated as the wrong mode, level or preset")
  end
  for _, name in ipairs(MEASUREMENTS) do
    if measurements[name] == nil then
      bot:fail(name .. " was not reported")
    end
  end
  if measurements.raiseLetGo ~= 0 then
    bot:fail("raise counted as let go though it was held throughout")
  end
  menus.leaveSetup(bot, setup.setup, setup.mode == "training" and "TrainingMenu" or nil)
  bot:quit()
end
