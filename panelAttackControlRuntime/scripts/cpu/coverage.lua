--- Record which lines of a CPU's code a mix of games executes
--- Loads the CPU's own folder (verification excluded) with a counter at the head of every block, then plays the
--- missions, challenge seeds and versus games asked for, the way cpu/missions, cpu/challenge and cpu/fingerprint play
--- them. Writes coverage.json to the results folder: per file, the lines LuaJIT's bytecode can execute, the lines that
--- ran, the functions defined and the functions entered. A line counts as run when the innermost block holding it ran.
--- cpu/coverageReport.py reads it, and merges several. Play is unchanged and nearly as fast: each challenge-dN.json
--- beside it carries the same input hashes a plain sweep does.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg missions  Which missions to play: all, none, or text a mission's name, set or tier contains; all by default
--- @arg difficulties  Challenge difficulties to play, separated by commas, or none; 1,2,3,4,5,6,7,8 by default
--- @arg seeds  Seeds every challenge stage is played on, 1 by default
--- @arg opponent  A folder under common/engine/computerPlayers to play versus games against; none played without it
--- @arg versus  How many versus seeds to play against the opponent, 2 by default
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
local jitUtil = require("jit.util")
local json = require("common.lib.dkjson")
local blockCounter = require("tools.panelAttackControlRuntime.scripts.cpu.blockCounter")
local challenge = require("tools.panelAttackControlRuntime.scripts.cpu.challenge")
local fingerprint = require("tools.panelAttackControlRuntime.scripts.cpu.fingerprint")
local missions = require("tools.panelAttackControlRuntime.scripts.cpu.missions")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local PLAYERS = "common/engine/computerPlayers/"

---Whether a file of the CPU's folder is counted: its Lua, but not the verification it plays without.
---@param path string
---@return boolean
local function isCounted(path)
  return string.sub(path, -4) == ".lua" and not string.find(path, "verification", 1, true)
end

---Every counted file under a folder of the game's filesystem.
---@param folder string
---@param files string[]?
---@return string[]
local function listFilesUnder(folder, files)
  files = files or {}
  for _, item in ipairs(love.filesystem.getDirectoryItems(folder)) do
    local path = folder .. "/" .. item
    local kind = love.filesystem.getInfo(path).type
    if kind == "directory" then
      listFilesUnder(path, files)
    elseif isCounted(path) then
      files[#files + 1] = path
    end
  end
  table.sort(files)

  return files
end

---Every line a compiled chunk's bytecode sits on, walking its nested prototypes the way jit/bc.lua lists them.
---@param proto function|userdata
---@param lines table<integer, true>
local function walk(proto, lines)
  local info = jitUtil.funcinfo(proto)
  for pc = 1, info.bytecodes - 1 do
    local line = jitUtil.funcinfo(proto, pc).currentline
    if line and line > 0 then
      lines[line] = true
    end
  end
  for index = -1, -math.huge, -1 do
    local constant = jitUtil.funck(proto, index)
    if constant == nil then
      break
    end
    if type(constant) == "proto" then
      walk(constant, lines)
    end
  end
end

---The keys of a set, in order.
---@param set table<integer, true>
---@return integer[]
local function listSortedKeys(set)
  local list = {}
  for key in pairs(set) do
    list[#list + 1] = key
  end
  table.sort(list)

  return list
end

---What the folder can execute against what ran, per file.
---@param folder string
---@param counter table
---@return table<string, table>
local function measureCoverage(folder, counter)
  local files = {}
  for _, path in ipairs(listFilesUnder(string.sub(folder, 1, -2))) do
    local lines = {}
    walk(assert(loadstring(love.filesystem.read(path), "@" .. path)), lines)
    local executable = listSortedKeys(lines)
    local hit, functions, entered = blockCounter.findLinesRun(counter, path, executable)
    files[path] = {executable = executable, hit = hit, functions = functions, entered = entered}
  end

  return files
end

---The bot a played command sees: these arguments instead of coverage's own, and its results file renamed so one
---command played twice does not overwrite itself.
---@param bot ScriptBot
---@param args table<string, string>
---@param rename (fun(name: string): string)?
---@return ScriptBot
local function newCommandBot(bot, args, rename)
  local command = setmetatable({}, {__index = bot})
  function command:getArg(name, default)
    local value = args[name]
    if value == nil then
      return default
    end

    return value
  end
  function command:getResultsPath(name)
    return rename and bot:getResultsPath(rename(name))
  end

  return command
end

---Plays one command's games and logs how long they took under the hook.
---@param bot ScriptBot
---@param what string
---@param command fun(bot: ScriptBot)
---@param commandBot ScriptBot
local function runTimed(bot, what, command, commandBot)
  local started = love.timer.getTime()
  command(commandBot)
  bot:log(string.format("coverage: %s took %.0fs", what, love.timer.getTime() - started))
end

---The games asked for, each played by the command that plays it on its own.
---@param bot ScriptBot
---@param cpu string
local function play(bot, cpu)
  local switches = bot:getArg("set")
  local filter = bot:getArg("missions", "all")
  if filter ~= "none" then
    runTimed(bot, "missions", missions, newCommandBot(bot, {cpu = cpu, set = switches, filter = filter ~= "all" and filter or nil}))
  end
  local difficulties = bot:getArg("difficulties", "1,2,3,4,5,6,7,8")
  if difficulties ~= "none" then
    for difficulty in string.gmatch(difficulties, "%d+") do
      runTimed(bot, "challenge difficulty " .. difficulty, challenge,
            newCommandBot(bot, {cpu = cpu, set = switches, difficulty = difficulty, seeds = bot:getArg("seeds", "1")},
                      function(name) return (string.gsub(name, "%.json$", "-d" .. difficulty .. ".json")) end))
    end
  end
  local opponent = bot:getArg("opponent")
  if opponent then
    runTimed(bot, "versus", fingerprint,
             newCommandBot(bot, {cpu = cpu, set = switches, opponent = opponent, seeds = bot:getArg("versus", "2")}))
  else
    bot:log("no --opponent, so no versus games")
  end
end

return function(bot)
  local cpu = bot:getArg("cpu")
  local folder = PLAYERS .. cpu .. "/"
  if not love.filesystem.getInfo(folder, "directory") then
    bot:fail(folder .. " does not exist")
  end

  local counter = blockCounter.install(folder, isCounted)
  if #counter.dropped > 0 then
    bot:log("loaded before counting, so reloaded counted: " .. table.concat(counter.dropped, ", "))
  end
  local started = love.timer.getTime()
  local ok, failure = pcall(play, bot, cpu)
  blockCounter.uninstall(counter)
  if not ok then
    bot:fail(tostring(failure))
  end

  local files = measureCoverage(folder, counter)
  local executable, hit = 0, 0
  for _, file in pairs(files) do
    executable, hit = executable + #file.executable, hit + #file.hit
  end
  bot:log(string.format("coverage of %s: %d of %d executable lines ran, in %.0fs", folder, hit, executable,
                        love.timer.getTime() - started))
  local path = bot:getResultsPath("coverage.json")
  if path then
    assert(diskFiles.writeFile(path, json.encode({cpu = cpu, folder = folder, files = files}, {indent = true})), "cannot write " .. path)
    bot:log("wrote " .. path)
  end
end
