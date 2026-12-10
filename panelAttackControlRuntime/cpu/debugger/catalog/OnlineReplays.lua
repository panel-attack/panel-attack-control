-- The Online replays branch: the league's saved show matches and lobby sets, by pairing then date
local loveSaveRoot = require("tools.panelAttackControlRuntime.loveSaveRoot")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local OnlineReplays = {}

-- Both show-match clients save every game, so only the left one's copies are listed
OnlineReplays.SHOW_IDENTITIES = {"panel-attack-league-left"}
OnlineReplays.LOBBY_IDENTITIES = {"panel-attack-league-easy", "panel-attack-league-hard", "panel-attack-league-host"}

-- where the game's save directories live, each identity's replays under <identity>/replays/<version>/YYYY/MM/DD/<pairing>/
---@return string
function OnlineReplays.saveRoot()
  return loveSaveRoot()
end

---@class ReplayFile
---@field path string absolute
---@field pairing string the folder the game saved it under, "<P1>-vs-<P2>"
---@field date string "YYYY-MM-DD"
---@field name string the file name without .json

-- Every replay file the identities saved, newest pairing first, then newest date, then oldest file first
---@param identities string[]
---@return ReplayFile[]
local function listReplays(identities)
  local files, seen = {}, {}
  for _, identity in ipairs(identities) do
    local root = OnlineReplays.saveRoot() .. "/" .. identity .. "/replays"
    local listing = io.popen("find " .. diskFiles.quoteForShell(root) .. ' -name "*.json" 2>/dev/null')
    if listing then
      for path in listing:lines() do
        local year, month, day, pairing, name = string.match(path, "/v%d+/(%d+)/(%d+)/(%d+)/([^/]+)/([^/]+)%.json$")
        if year and not seen[name] then
          seen[name] = true
          files[#files + 1] = {path = path, pairing = pairing, date = year .. "-" .. month .. "-" .. day, name = name}
        end
      end
      listing:close()
    end
  end
  return files
end

-- What a replay's name says: the time it was saved, both players with their levels, and who won
---@param name string
---@return string
function OnlineReplays.toReplayLabel(name)
  local hour, minute, second, left, leftLevel, right, rightLevel, winner =
    string.match(name, "^v%d+%-%d+%-%d+%-%d+%-(%d+)%-(%d+)%-(%d+)%-(.-)%-L(%d+)%-(.-)%-L(%d+)%-.-%-P(%d)wins$")
  if not hour then
    return name
  end
  return string.format("%s:%s:%s  %s L%s vs %s L%s, %s won", hour, minute, second, left, leftLevel, right, rightLevel,
                       winner == "1" and left or right)
end

---@param branchId string
---@param file ReplayFile
---@return TreeNode
local function newReplayLeaf(branchId, file)
  local id = string.format("%s/%s/%s/%s", branchId, file.pairing, file.date, file.name)
  local players = string.gsub(file.pairing, "%-vs%-", " vs ")
  local item = {
    kind = "replay",
    id = id,
    title = players .. " " .. file.date .. " " .. file.name,
    tracks = {{name = players, seats = {"recorded", "recorded"}, entries = {string.match(file.pairing, "^(.-)%-vs%-(.+)$")}}},
    replayPath = file.path,
    source = {kind = "replay", replayPath = file.path},
  }
  return {id = id, label = OnlineReplays.toReplayLabel(file.name), item = item}
end

-- Groups files by a key, keeping the order keys were first seen in
---@param files ReplayFile[]
---@param key fun(file: ReplayFile): string
---@return string[] keys
---@return table<string, ReplayFile[]> groups
local function groupBy(files, key)
  local keys, groups = {}, {}
  for _, file in ipairs(files) do
    local value = key(file)
    if not groups[value] then
      groups[value] = {}
      keys[#keys + 1] = value
    end
    table.insert(groups[value], file)
  end
  return keys, groups
end

---@param branchId string
---@param pairing string
---@param files ReplayFile[] of that pairing
---@return TreeNode
local function newPairingNode(branchId, pairing, files)
  local id = branchId .. "/" .. pairing
  return {
    id = id,
    label = string.format("%s  (%d)", string.gsub(pairing, "%-vs%-", " vs "), #files),
    children = function()
      local dates, byDate = groupBy(files, function(file)
        return file.date
      end)
      local nodes = {}
      for _, date in ipairs(dates) do
        local dateFiles = byDate[date]
        nodes[#nodes + 1] = {
          id = id .. "/" .. date,
          label = string.format("%s  (%d)", date, #dateFiles),
          children = function()
            local leaves = {}
            for _, file in ipairs(dateFiles) do
              leaves[#leaves + 1] = newReplayLeaf(branchId, file)
            end
            return leaves
          end,
        }
      end
      return nodes
    end,
  }
end

-- A branch of pairings over the replays of some identities
---@param branchId string
---@param label string
---@param identities string[]
---@return TreeNode
local function newBranchNode(branchId, label, identities)
  return {
    id = branchId,
    label = label,
    children = function()
      local files = listReplays(identities)
      table.sort(files, function(a, b)
        if a.date ~= b.date then
          return a.date > b.date
        end
        return a.name < b.name
      end)
      local pairings, byPairing = groupBy(files, function(file)
        return file.pairing
      end)
      local nodes = {}
      for _, pairing in ipairs(pairings) do
        nodes[#nodes + 1] = newPairingNode(branchId, pairing, byPairing[pairing])
      end
      return nodes
    end,
  }
end

-- The "replays" node
---@return TreeNode
function OnlineReplays.newRootNode()
  return {
    id = "replays",
    label = "Online replays",
    children = function()
      return {
        newBranchNode("replays/show", "Show matches", OnlineReplays.SHOW_IDENTITIES),
        newBranchNode("replays/lobby", "Lobby sets", OnlineReplays.LOBBY_IDENTITIES),
      }
    end,
  }
end

return OnlineReplays
