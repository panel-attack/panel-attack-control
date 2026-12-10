--- Check the puzzle set and mission achievements unlock from the player's puzzle records
--- solve: writes a one puzzle set to the profile's puzzles folder, opens the Puzzle menu and checks nothing unlocked
--- on loading it, then plays the puzzle with the player's keys and checks "Complete a puzzle set" unlocked once it was
--- solved while no mission row did.
--- records: saves a solved record for every Beginner mission of the default library through GAME.scores, standing in
--- for solving all of them, then opens the Puzzle menu and checks loading it unlocked the Beginner row and no other
--- section's.
--- Both clear the profile's puzzle records and achievements first, and the records check clears its records again.
--- @arg check solve (the default) or records
local json = require("common.lib.dkjson")
local achievements = require("tools.panelAttackControlRuntime.scripts.lib.achievements")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleGames = require("tools.panelAttackControlRuntime.scripts.lib.puzzleGames")
local PuzzleLibrary = require("client.src.PuzzleLibrary")

local SET_NAME = "Achievement Mission Check"
local PUZZLE_FILE = "puzzles/AchievementMissionCheck.json"

local function clearPuzzleRecords()
  GAME.scores.puzzleRecords = {}
  GAME.scores:saveToFile()
end

-- one puzzle: swapping the 0 and the 1 at row 1 column 3 lines up three 1s
local function writePuzzleSet()
  local puzzle = {
    ["Puzzle Type"] = "moves",
    ["StartTiming"] = "Immediately",
    ["Moves"] = 1,
    ["Stack"] = "110100",
    ["CursorStartLeft"] = {Row = 1, Column = 5},
  }
  local file = {["Version"] = 3, ["Puzzle Sets"] = {{["Set Name"] = SET_NAME, ["Puzzles"] = {puzzle}}}}
  love.filesystem.createDirectory("puzzles")
  love.filesystem.write(PUZZLE_FILE, json.encode(file))
end

---@param bot ScriptBot
local function checkSolve(bot)
  writePuzzleSet()
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  if achievements.logUnlocks(bot, "after loading the puzzle menu")["complete-a-puzzle-set"] then
    bot:fail("loading the menu with no records unlocked complete-a-puzzle-set")
  end

  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = menus.getClaimedKeys(bot)
  menus.chooseEntry(bot, SET_NAME)
  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:wait(60)
  puzzleGames.movePuzzleCursorTo(bot, keys, 1, 3)
  bot:tap(keys.swap, 4)
  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 900) then
    bot:fail("the puzzle never ended: " .. bot:summarizeState())
  end
  bot:takeShot("mission-check-solved")
  bot:log("result " .. tostring(bot:getState().resultText))
  local unlocked = achievements.logUnlocks(bot, "after solving")
  if not unlocked["complete-a-puzzle-set"] then
    bot:fail("solving the set's only puzzle did not unlock complete-a-puzzle-set")
  end
  if unlocked["solve-every-beginner-mission"] then
    bot:fail("a set outside the missions unlocked solve-every-beginner-mission")
  end
end

---@param bot ScriptBot
local function checkRecords(bot)
  local library = PuzzleLibrary(GAME.scores):getDefaultPuzzleSet()
  local beginner
  for _, set in ipairs(library.puzzleSets) do
    if set.setName == "puzzle_set_name_mission" then
      for _, section in ipairs(set.puzzleSets) do
        if section.setName == "puzzle_set_name_beginner" then
          beginner = section
        end
      end
    end
  end
  if not beginner then
    bot:fail("the default library has no beginner mission section")
  end
  local count = 0
  for _, subset in ipairs(beginner.puzzleSets) do
    for _, puzzle in ipairs(subset.puzzles) do
      GAME.scores:savePuzzleRecord(puzzle, "", to_UTC(os.time()), true)
      count = count + 1
    end
  end
  bot:log("saved solved records for " .. count .. " beginner missions")

  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  bot:takeShot("mission-check-menu")
  local unlocked = achievements.logUnlocks(bot, "after loading the puzzle menu")
  clearPuzzleRecords()
  if not (unlocked["solve-every-beginner-mission"] and unlocked["complete-a-puzzle-set"]) then
    bot:fail("loading the menu with every beginner mission solved did not unlock its rows")
  end
  if unlocked["solve-every-novice-mission"] then
    bot:fail("the beginner records unlocked solve-every-novice-mission")
  end
end

return function(bot)
  achievements.forgetUnlocks()
  love.filesystem.remove("puzzles/AchievementGarbageCheck.json")
  love.filesystem.remove(PUZZLE_FILE)
  clearPuzzleRecords()
  menus.waitForMainMenu(bot)

  local check = bot:getArg("check") or "solve"
  if check == "solve" then
    checkSolve(bot)
  elseif check == "records" then
    checkRecords(bot)
  else
    bot:fail("no check " .. check)
  end
  bot:quit()
end
