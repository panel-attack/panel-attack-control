-- The Vs battle branch: keep-test seeds with the working copy against the champion, and every offline league series by
-- game, its two entries in the seats they played
local GameModes = require("common.data.GameModes")
local logger = require("common.lib.logger")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local Setups = require("tools.panelAttackControlRuntime.cpu.debugger.catalog.Setups")
local loveSaveRoot = require("tools.panelAttackControlRuntime.loveSaveRoot")

local Versus = {}

-- how many of the keep test's seeds the tree lists, from cpuRun.getSeed(1) on as cpu/tournament plays them: a keep
-- decision is measured on 480 or more, so every game it played can be opened
Versus.KEEP_SEEDS = 480
-- keep seeds are listed in pages of this many
Versus.KEEP_PAGE = 60

-- The league's results folder, where each series is results/<champion>-vs-<contender>.lua
---@return string
function Versus.getResultsDir()
  local fromEnvironment = os.getenv("CPU_LEAGUE_RESULTS")
  if fromEnvironment and #fromEnvironment > 0 then
    return fromEnvironment
  end
  return loveSaveRoot() .. "/panel-attack-league/results"
end

-- A two-stack vs battle on a seed, as cpu/tournament and the offline series play it
---@param seed integer
---@param spec TrackSpec
---@param maxFrames integer
---@return MatchSetup
local function buildBattle(seed, spec, maxFrames)
  local match, stacks = Setups.buildGeneratedMatch(GameModes.IDs.TWO_PLAYER_VS, seed, Setups.LEVEL, spec)
  match:addTarget(stacks[1], stacks[2])
  match:addTarget(stacks[2], stacks[1])
  return {match = match, seed = seed, level = Setups.LEVEL, maxFrames = maxFrames}
end

---@param pageId string
---@param index integer game number in its draw, from 1, as cpu/tournament --start=<start> numbers it
---@param start integer the draw's --start
---@return TreeNode
local function keepLeaf(pageId, index, start)
  local id = pageId .. "/" .. index
  local seed = cpuRun.getSeed(start + index)
  local champion = Setups.getChampionName()
  local item = {
    kind = "versus",
    id = id,
    title = string.format("Keep test game %d (seed %d)", index, seed),
    tracks = {{name = "Working copy vs " .. champion, seats = {"working", "champion"}}},
    buildMatch = function(spec)
      return buildBattle(seed, spec, Setups.MAX_FRAMES.keepTest)
    end,
    source = {kind = "versus", mode = "keepTest", seed = seed},
  }
  return {id = id, label = string.format("Game %d  seed %d", index, seed), item = item}
end

-- One page of keep seeds, first to last
---@param parentId string
---@param first integer
---@param last integer
---@param start integer the draw's --start
---@return TreeNode
local function keepPage(parentId, first, last, start)
  local id = string.format("%s/%d-%d", parentId, first, last)
  return {
    id = id,
    label = string.format("Games %d-%d", first, last),
    children = function()
      local nodes = {}
      for index = first, last do
        nodes[#nodes + 1] = keepLeaf(id, index, start)
      end
      return nodes
    end,
  }
end

-- The pages of one draw of keep seeds
---@param parentId string
---@param start integer
---@param count integer
---@return TreeNode[]
local function keepPages(parentId, start, count)
  local nodes = {}
  for first = 1, count, Versus.KEEP_PAGE do
    nodes[#nodes + 1] = keepPage(parentId, first, math.min(first + Versus.KEEP_PAGE - 1, count), start)
  end
  return nodes
end

-- The hill climb's seed log, where every keep test's --start is drawn: HILLCLIMB_SEEDS, which panelAttackControl
-- sets to its own neighbour unless already set
---@return string
function Versus.getSeedLogPath()
  return os.getenv("HILLCLIMB_SEEDS") or ""
end

-- Every keep test's seed draw in the seed log, newest first: drawn, purpose, start, count, tab separated
---@return {purpose: string, start: integer, count: integer}[]
function Versus.keepDraws()
  local draws = {}
  local file = io.open(Versus.getSeedLogPath(), "r")
  if not file then
    return draws
  end
  for line in file:lines() do
    local purpose, start, count = string.match(line, "^[^\t]*\t([^\t]* keep [^\t]*)\t(%d+)\t(%d+)")
    if purpose then
      table.insert(draws, 1, {purpose = purpose, start = tonumber(start), count = tonumber(count)})
    end
  end
  file:close()
  return draws
end

-- A series record, or nil when the file cannot be read or holds no seeded games (online series record none)
---@param path string
---@return table?
function Versus.readSeries(path)
  local chunk = loadfile(path)
  if not chunk then
    return nil
  end
  setfenv(chunk, {})
  local ok, record = pcall(chunk)
  if not ok or type(record) ~= "table" or type(record.games) ~= "table" then
    return nil
  end
  for _, game in pairs(record.games) do
    if type(game) == "table" and type(game.seed) == "number" then
      return record
    end
  end
  return nil
end

-- The series files in the results folder, by name
---@return string[]
local function listSeriesFiles()
  local names = {}
  local listing = io.popen('ls "' .. Versus.getResultsDir() .. '" 2>/dev/null')
  if not listing then
    return names
  end
  for name in listing:lines() do
    if string.match(name, "%-vs%-.+%.lua$") then
      names[#names + 1] = name
    end
  end
  listing:close()
  table.sort(names)
  return names
end

---@param seriesName string
---@param path string
---@param record table
---@param number integer
---@param game table {seed, championSeat, winner}
---@return TreeNode
local function newSeriesGameLeaf(seriesName, path, record, number, game)
  local id = string.format("versus/series/%s/%d", seriesName, number)
  local left, right = record.champion, record.contender
  if game.championSeat == "right" then
    left, right = right, left
  end
  local winner = game.winner == "champion" and record.champion or game.winner == "contender" and record.contender or "draw"
  local item = {
    kind = "versus",
    id = id,
    title = string.format("%s game %d (seed %d)", seriesName, number, game.seed),
    tracks = {{name = left .. " vs " .. right, seats = {"entry", "entry"}, entries = {left, right}}},
    buildMatch = function(spec)
      return buildBattle(game.seed, spec, Setups.MAX_FRAMES.series)
    end,
    source = {kind = "versus", mode = "series", series = path, gameIndex = number, seed = game.seed},
  }
  local label = string.format("Game %d  seed %d  %s left  %s", number, game.seed, left,
                              winner == "draw" and "drawn" or winner .. " won")
  return {id = id, label = label, item = item}
end

---@param name string file name
---@return TreeNode?
local function loadSeriesNode(name)
  local path = Versus.getResultsDir() .. "/" .. name
  local record = Versus.readSeries(path)
  if not record or not record.champion or not record.contender then
    return nil
  end
  local seriesName = string.gsub(name, "%.lua$", "")
  local id = "versus/series/" .. seriesName
  local count = 0
  for _ in pairs(record.games) do
    count = count + 1
  end
  local label = string.format("%s vs %s  %d games%s", record.champion, record.contender, count,
                              record.winner and ("  " .. record.winner .. " kept") or "")
  return {
    id = id,
    label = label,
    children = function()
      local numbers = {}
      for number, game in pairs(record.games) do
        if type(game) == "table" and type(game.seed) == "number" then
          numbers[#numbers + 1] = number
        end
      end
      table.sort(numbers)
      local nodes = {}
      for _, number in ipairs(numbers) do
        nodes[#nodes + 1] = newSeriesGameLeaf(seriesName, path, record, number, record.games[number])
      end
      return nodes
    end,
  }
end

-- The "versus" node
---@return TreeNode
function Versus.newRootNode()
  return {
    id = "versus",
    label = "Vs battle",
    children = function()
      return {
        {
          id = "versus/keep",
          label = "Keep-test seeds",
          children = function()
            local nodes = keepPages("versus/keep", 0, Versus.KEEP_SEEDS)
            for _, draw in ipairs(Versus.keepDraws()) do
              local id = "versus/keep/" .. draw.start
              local first, count = draw.start, draw.count
              nodes[#nodes + 1] = {
                id = id,
                label = string.format("%s  (start %d)", draw.purpose, draw.start),
                children = function()
                  return keepPages(id, first, count)
                end,
              }
            end
            return nodes
          end,
        },
        {
          id = "versus/series",
          label = "League series",
          children = function()
            local nodes = {}
            for _, name in ipairs(listSeriesFiles()) do
              local node = loadSeriesNode(name)
              if node then
                nodes[#nodes + 1] = node
              else
                logger.debug("debugger catalog: no seeded games in " .. name)
              end
            end
            return nodes
          end,
        },
      }
    end,
  }
end

return Versus
