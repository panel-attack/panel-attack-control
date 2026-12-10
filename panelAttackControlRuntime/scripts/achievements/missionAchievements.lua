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
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local PuzzleLibrary = require("client.src.PuzzleLibrary")

local SET_NAME = "Achievement Mission Check"
local PUZZLE_FILE = "puzzles/AchievementMissionCheck.json"

---@return table<string, boolean> unlocked
local function readSavedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

---@param bot ScriptBot
---@return table<string, boolean> unlocked
local function logUnlocks(bot, when)
  local unlocked = readSavedUnlocks()
  local ids = {}
  for id in pairs(unlocked) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  bot:log("unlocked " .. when .. ": " .. table.concat(ids, ", "))
  return unlocked
end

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
---@return table keys
local function getClaimedKeys(bot)
  local player = GAME.battleRoom and GAME.battleRoom.players[1]
  for index, configuration in ipairs(GAME.input.inputConfigurations) do
    if player and player.inputConfiguration == configuration and index <= #menus.PLAYER_KEYS then
      return menus.PLAYER_KEYS[index]
    end
  end
  bot:fail("the puzzle player holds no keyboard configuration: " .. bot:summarizeState())
  return menus.PLAYER_KEYS[1]
end

---@param bot ScriptBot
local function movePuzzleCursorTo(bot, keys, row, column)
  for _ = 1, 24 do
    local state = bot:getState()
    if state.cursorRow == row and state.cursorColumn == column then
      return
    end
    if state.cursorRow ~= row then
      bot:tap(state.cursorRow > row and keys.down or keys.up, 6)
    else
      bot:tap(state.cursorColumn > column and keys.left or keys.right, 6)
    end
  end
  bot:fail("the puzzle cursor never reached row " .. row .. " column " .. column .. ": " .. bot:summarizeState())
end

---@param bot ScriptBot
local function solve(bot)
  writePuzzleSet()
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  if logUnlocks(bot, "after loading the puzzle menu")["complete-a-puzzle-set"] then
    bot:fail("loading the menu with no records unlocked complete-a-puzzle-set")
  end

  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = getClaimedKeys(bot)
  menus.chooseEntry(bot, SET_NAME)
  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:wait(60)
  movePuzzleCursorTo(bot, keys, 1, 3)
  bot:tap(keys.swap, 4)
  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 900) then
    bot:fail("the puzzle never ended: " .. bot:summarizeState())
  end
  bot:takeShot("mission-check-solved")
  bot:log("result " .. tostring(bot:getState().resultText))
  local unlocked = logUnlocks(bot, "after solving")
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
  local unlocked = logUnlocks(bot, "after loading the puzzle menu")
  clearPuzzleRecords()
  if not (unlocked["solve-every-beginner-mission"] and unlocked["complete-a-puzzle-set"]) then
    bot:fail("loading the menu with every beginner mission solved did not unlock its rows")
  end
  if unlocked["solve-every-novice-mission"] then
    bot:fail("the beginner records unlocked solve-every-novice-mission")
  end
end

return function(bot)
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}
  love.filesystem.remove("puzzles/AchievementGarbageCheck.json")
  love.filesystem.remove(PUZZLE_FILE)
  clearPuzzleRecords()
  menus.toMainMenu(bot)

  local check = bot:getArg("check") or "solve"
  if check == "solve" then
    solve(bot)
  elseif check == "records" then
    checkRecords(bot)
  else
    bot:fail("no check " .. check)
  end
  bot:quit()
end
