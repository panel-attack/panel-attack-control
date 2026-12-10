-- Writes the files the translation capture puts in the save directory for a while to reach texts a fresh profile never shows:
-- replays saved on every month and weekday and in the states the replay browser names, puzzles of the goals the missions
-- don't have, and a panel set the player downloaded into a folder of its own. Each is taken away again with removeTree.
local json = require("common.lib.dkjson")
local consts = require("common.engine.consts")

local stagedFiles = {}

-- the folder the staged replays go in, which the capture's replay browser lists in place of the replays folder
stagedFiles.REPLAYS_FOLDER = "translationCapture/replays"
-- the folder of the save directory the staged replays' folder is in, removed whole afterwards
stagedFiles.TOP_FOLDER = "translationCapture"
-- the year the staged replays were saved in, past the replays any capture saves
local REPLAY_YEAR = 2025
-- the first days of January, which hold every weekday and the days written as 1st, 2nd and 3rd
local JANUARY_DAYS = 7
-- every month, so each month's name is shown whichever month the capture runs in
local MONTHS_SHOWN = 12
-- the hours of the day the staged replays were saved at: January's days in the morning and the other months' firsts at noon,
-- so the times show both halves of a 12 hour clock whatever time the capture runs at
local MORNING_HOUR, NOON_HOUR = 9, 12
-- a replay version newer than the game's, which the browser lists but can't watch
local NEWER_ENGINE_VERSION = "999"
-- the folder of the save directory's puzzles and the files staged in it
local PUZZLES_FOLDER = "puzzles"
local PUZZLE_FILES = {PUZZLES_FOLDER .. "/translationCaptureV3.json", PUZZLES_FOLDER .. "/translationCaptureV4.json"}
-- whether the puzzles folder was made for the staged puzzles, so it goes with them
local madePuzzlesFolder = false
-- a stack with nothing to clear, so a staged puzzle neither wins nor loses until the capture leaves it
local IDLE_STACK = "000000000000000000000000000000000000000000000000000000000000000000010110"
-- the panel set copied as the player's download, into a folder of its own so the folder holds one mod
local PANEL_SOURCE = "client/assets/default_data/panels/Panel Attack Simple"
stagedFiles.PANEL_FOLDER = "panels/Translation Capture"
local PANEL_SET_ID = "translation-capture-panels"

-- Removes the file or the folder with everything in it
---@param path string
function stagedFiles.removeTree(path)
  local info = love.filesystem.getInfo(path)
  if not info then
    return
  end
  if info.type == "directory" then
    for _, item in ipairs(love.filesystem.getDirectoryItems(path)) do
      stagedFiles.removeTree(path .. "/" .. item)
    end
  end
  love.filesystem.remove(path)
end

-- Writes the table as JSON into the file, making its folders
---@param path string
---@param data table
local function writeJson(path, data)
  love.filesystem.createDirectory(path:match("^(.*)/[^/]*$"))
  assert(love.filesystem.write(path, json.encode(data)))
end

-- Returns a copy of the replay saved on the day at the hour, in the player's time zone
---@param replay table a replay file's contents
---@param year integer
---@param month integer
---@param day integer
---@param hour integer
---@return table
local function copyReplayToDate(replay, year, month, day, hour)
  local copy = json.decode(json.encode(replay))
  copy.metadata.timestamp = to_UTC(os.time({year = year, month = month, day = day, hour = hour}))
  return copy
end

-- Writes a copy of the replay saved on the day at the hour into the day's folder of a versus pair, named as the game names it
---@param replay table
---@param month integer
---@param day integer
---@param hour integer
local function writeDayReplay(replay, month, day, hour)
  local folder = string.format("%s/v%s/%d/%02d/%02d/Rattles-vs-Esme", stagedFiles.REPLAYS_FOLDER, consts.ENGINE_VERSION,
                               REPLAY_YEAR, month, day)
  writeJson(string.format("%s/v%s-%d-%02d-%02d-%02d-00-00.json", folder, consts.ENGINE_VERSION, REPLAY_YEAR, month, day, hour),
            copyReplayToDate(replay, REPLAY_YEAR, month, day, hour))
end

-- Returns the contents of a versus replay of this game version in the folder or a folder in it, nil if there is none
---@param folder string
---@return table?
local function findVersusReplayIn(folder)
  local items = love.filesystem.getDirectoryItems(folder)
  table.sort(items)
  for _, item in ipairs(items) do
    local path = folder .. "/" .. item
    local info = love.filesystem.getInfo(path)
    local replay
    if info and info.type == "directory" then
      replay = findVersusReplayIn(path)
    elseif item:match("%.json$") then
      local decoded = json.decode(love.filesystem.read(path) or "")
      if type(decoded) == "table" and decoded.metadata and decoded.metadata.gameModeName == "VS" then
        replay = decoded
      end
    end
    if replay then
      return replay
    end
  end
end

-- Returns the contents of a versus replay of this game version the save directory holds, as the capture's local versus saves
---@return table
function stagedFiles.findVersusReplay()
  return assert(findVersusReplayIn("replays/v" .. consts.ENGINE_VERSION), "the save directory holds no versus replay")
end

-- Writes copies of the replay, a versus replay, saved on the mornings of the first seven days of January and at noon on the
-- first of each other month: each weekday and month name, and the days written as an ordinal. A folder of its own holds a ranked copy
-- played
-- by the player of the name, whom the browser calls You, a copy of a newer version and a file that isn't a replay, as a
-- versus pair's folder of every day is walked once; another folder holds nothing.
---@param replay table a versus replay file's contents
---@param ownName string the player's name
function stagedFiles.writeDatedReplays(replay, ownName)
  stagedFiles.removeTree(stagedFiles.TOP_FOLDER)
  for day = 1, JANUARY_DAYS do
    writeDayReplay(replay, 1, day, MORNING_HOUR)
  end
  for month = 2, MONTHS_SHOWN do
    writeDayReplay(replay, month, 1, NOON_HOUR)
  end
  local kept = stagedFiles.REPLAYS_FOLDER .. "/Kept"
  local ranked = copyReplayToDate(replay, REPLAY_YEAR, 1, 1, NOON_HOUR)
  ranked.metadata.ranked = true
  ranked.metadata.stacks[1].name = ownName
  writeJson(kept .. "/ranked.json", ranked)
  local newer = copyReplayToDate(replay, REPLAY_YEAR, 1, 2, NOON_HOUR)
  newer.engineVersion = NEWER_ENGINE_VERSION
  writeJson(kept .. "/newer.json", newer)
  assert(love.filesystem.write(kept .. "/broken.json", "{ not a replay"))
  love.filesystem.createDirectory(stagedFiles.REPLAYS_FOLDER .. "/Empty")
end

-- Returns a puzzle entry of the type, which a version 3 file names in a word and a version 4 file lists as goals
---@param puzzleType string|string[]
---@param moves integer swaps allowed, 0 for no limit
---@return table
local function buildPuzzleEntry(puzzleType, moves)
  return {["Puzzle Type"] = puzzleType, StartTiming = "Immediately", Moves = moves, Stack = IDLE_STACK}
end

-- Writes puzzles of the goal boxes and help the missions have none of, none of them with a solution: a version 3 chain
-- puzzle, a swap puzzle without a swap limit, and a puzzle asking for an empty board and the same chain twice in a few swaps
function stagedFiles.writePuzzles()
  madePuzzlesFolder = love.filesystem.getInfo(PUZZLES_FOLDER) == nil
  writeJson(PUZZLE_FILES[1], {Version = 3, ["Puzzle Sets"] = {{["Set Name"] = "puzzle_set_name_classic",
                                                               Puzzles = {buildPuzzleEntry("chain", 0)}}}})
  writeJson(PUZZLE_FILES[2], {Version = 4, ["Puzzle Sets"] = {{["Set Name"] = "puzzle_set_name_classic", Puzzles = {
    buildPuzzleEntry({"Empty Board"}, 0),
    buildPuzzleEntry({"Empty Board", "x2", "x2"}, 5),
  }}}})
end

-- Removes the staged puzzles, and the puzzles folder if it was made for them
function stagedFiles.removePuzzles()
  for _, path in ipairs(PUZZLE_FILES) do
    love.filesystem.remove(path)
  end
  if madePuzzlesFolder then
    love.filesystem.remove(PUZZLES_FOLDER)
  end
end

-- Copies the game's simple panel set into a folder of the panels folder under its own id, as a player's download is
function stagedFiles.writePanelSet()
  stagedFiles.removeTree(stagedFiles.PANEL_FOLDER)
  local destination = stagedFiles.PANEL_FOLDER .. "/Capture Panels"
  love.filesystem.createDirectory(destination)
  for _, item in ipairs(love.filesystem.getDirectoryItems(PANEL_SOURCE)) do
    local contents = assert(love.filesystem.read(PANEL_SOURCE .. "/" .. item))
    if item == "config.json" then
      local config = json.decode(contents)
      config.id = PANEL_SET_ID
      config.name = "Capture Panels"
      contents = json.encode(config)
    end
    assert(love.filesystem.write(destination .. "/" .. item, contents))
  end
end

return stagedFiles
