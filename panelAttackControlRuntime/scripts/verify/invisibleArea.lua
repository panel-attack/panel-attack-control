--- Check that Training's Special Missions start Invisible Area: Training Bronze with the leftmost column covered
--- Opens Training, then Special Missions, picks Invisible Area, sets level 8 in character select and plays until the stack
--- tops out. Checks the stack covers one column, shoots the match, and checks the match end was evaluated as training on
--- the Bronze preset at level 8 with one hidden column, the context the Invisible Area rule needs. Then opens a plain
--- Factory training and checks it covers nothing.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local LEVEL = 8

---@param bot ScriptBot
---@param wanted integer
local function chooseLevel(bot, wanted)
  local level = bot:state().level
  if level ~= wanted then
    menus.moveCursorTo(bot, "levelSelection", "left")
    menus.adjustSelection(bot, level < wanted and "right" or "left", math.abs(wanted - level))
  end
  if bot:state().level ~= wanted then
    bot:fail("the level is " .. tostring(bot:state().level) .. ", not " .. wanted)
  end
end

---@param bot ScriptBot
---@return PlayerStack
local function localStack(bot)
  local match = GAME.battleRoom and GAME.battleRoom.match
  if not match then
    bot:fail("no match is running: " .. bot:stateSummary())
  end
  return match.players[1].stack
end

return function(bot)
  local evaluated
  local evaluate = GAME.achievements.evaluate
  GAME.achievements.evaluate = function(achievements, measurements, context, mode)
    if context.event == nil then
      evaluated = {measurements = measurements, context = context}
    end
    return evaluate(achievements, measurements, context, mode)
  end

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_training", "TrainingMenu")
  menus.chooseEntry(bot, "Special Missions", true)
  bot:waitForScene("SpecialMissionsMenu", 60)
  bot:shot("special-missions")
  menus.chooseEntry(bot, "Invisible Area", true)
  bot:waitForScene("CharacterSelectVsSelf", 60)
  menus.claimDevices(bot, {"z"})
  chooseLevel(bot, LEVEL)
  menus.startMatch(bot, "CharacterSelectVsSelf", "GameBase")
  menus.checkClockRuns(bot)
  local stack = localStack(bot)
  bot:log("hidden columns " .. tostring(stack.hiddenColumns))
  if stack.hiddenColumns ~= 1 then
    bot:fail("Invisible Area's stack should cover one column")
  end
  bot:wait(240)
  bot:shot("invisible-area-match")
  menus.topOut(bot, {"c"})
  menus.dismissResult(bot, nil, "CharacterSelectVsSelf")
  GAME.achievements.evaluate = evaluate

  if not evaluated then
    bot:fail("the match end was not evaluated")
    return
  end
  local context = evaluated.context
  bot:log(string.format("mode %s, preset %s, level %s, hidden columns %s, alive frames %s", tostring(context.mode),
                        tostring(context.preset), tostring(context.level), tostring(context.hiddenColumns),
                        tostring(evaluated.measurements.aliveFrames)))
  if context.mode ~= "training" or context.preset ~= "Bronze" or context.level ~= LEVEL or context.hiddenColumns ~= 1 then
    bot:fail("the match was not evaluated as Invisible Area's setup")
  end

  menus.leaveSetup(bot, "CharacterSelectVsSelf", "SpecialMissionsMenu")
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("TrainingMenu", 60)
  if not bot:selectEntry("Garbage Pattern", {exact = true}) then
    bot:fail("no Garbage Pattern entry")
  end
  for _ = 1, 10 do
    local pattern = bot:entryValue()
    if pattern and pattern.presetId == "factory" then
      break
    end
    bot:tap("right", 15)
  end
  menus.chooseEntry(bot, "go_", true)
  bot:waitForScene("CharacterSelectVsSelf", 60)
  menus.startMatch(bot, "CharacterSelectVsSelf", "GameBase")
  menus.checkClockRuns(bot)
  local factoryStack = localStack(bot)
  bot:log("factory hidden columns " .. tostring(factoryStack.hiddenColumns))
  if factoryStack.hiddenColumns ~= 0 then
    bot:fail("a plain training after Invisible Area should cover nothing")
  end
  bot:shot("factory-match")
  bot:quit()
end
