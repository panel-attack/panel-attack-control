--- Play Vs Self matches back to back, swapping constantly, until the game is closed
--- Playing badly is the point: panels clear and chains happen, so a match's analytics have real content. Start is never pressed during a
--- match, since it pauses.
--- @arg input  keyboard or pad, keyboard by default
--- @arg play  random to mash, or cpu to read the grid and swap on purpose through CpuPlanner, random by default
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local cpuPlay = require("tools.panelAttackControlRuntime.scripts.session.cpuPlay")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

return function(bot)
  local driver = inputDrivers.create(bot, bot:getArg("input", "keyboard") == "pad")
  local takeTurn = bot:getArg("play", "random") == "cpu" and cpuPlay.takePlannedTurn or cpuPlay.takeMashingTurn
  bot:log("driving with the " .. driver.kind .. " playing " .. bot:getArg("play", "random"))

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")

  local matchNumber = 0
  while true do
    matchNumber = matchNumber + 1

    -- the device overlay wants a button held down to assign that device to the player, and it eats
    -- every press until it has one
    bot:repeatUntil(function()
      driver.press("Start", 40)
    end, function(state)
      return not state.overlayActive and state.hasDevice
    end, 8, 45)

    -- selecting whatever else is under the cursor is how a bot leaves a room by accident, so walk
    -- to the ready button first and only then press
    local onReady = bot:repeatUntil(function()
      driver.press("Up", 10)
    end, function(state)
      return state.cursorElement == "readyButton"
    end, 8, 20)
    if not onReady then
      bot:log("could not get the cursor onto the ready button: " .. bot:summarizeState())
    end

    -- Swap1 is select on every checkout; only older ones take Start as one too
    bot:repeatUntil(function()
      driver.press("Swap1")
    end, function(state)
      return state.wantsReady == true
    end, 5, 45)

    if bot:getSceneName() == "CharacterSelectVsSelfScene" then
      bot:waitForState(function(state)
        return state.scene ~= "CharacterSelectVsSelfScene"
      end, 600)
    end

    bot:waitForScene("VsSelfGameScene", menus.SCENE_FRAMES)
    bot:log(string.format("match %d started on frame %d | %s", matchNumber, bot:getFrame(), bot:summarizeState()))

    local swaps = 0
    while bot:getSceneName() == "VsSelfGameScene" and not bot:hasMatchEnded() do
      swaps = swaps + takeTurn(bot, driver, swaps)
    end

    bot:log(string.format("match %d ended on frame %d after %d swaps", matchNumber, bot:getFrame(), swaps))

    bot:waitSeconds(1.5)
    while bot:getSceneName() == "VsSelfGameScene" do
      bot:tapSelect(30)
    end

    bot:waitForScene("CharacterSelectVsSelfScene", 600)
  end
end
