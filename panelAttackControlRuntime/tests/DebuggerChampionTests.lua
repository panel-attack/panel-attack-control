local Champion = require("tools.panelAttackControlRuntime.debugger.Champion")

-- The champion is seated the way seatChampion.sh seats it, once; the working copy reloads on its own.

local ROOT = love.filesystem.getSaveDirectory() .. "/debuggerChampionTests"

---@param path string
---@param text string
local function write(path, text)
  os.execute("mkdir -p '" .. string.match(path, "^(.*)/[^/]+$") .. "'")
  local file = assert(io.open(path, "wb"))
  file:write(text)
  file:close()
end

---@param path string
---@return string?
local function read(path)
  local file = io.open(path, "rb")
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  return text
end

local function makeLeague()
  os.execute("rm -rf '" .. ROOT .. "'")
  write(ROOT .. "/league/state.lua", 'return {champion = "Modem-99"}\n')
  local sealed = ROOT .. "/league/sealed/Modem-99/cpu/Modem"
  write(sealed .. "/Modem.lua", 'local Board = require("common.engine.computerPlayers.Modem.Board")\nreturn {}\n')
  write(sealed .. "/parts/Board.lua", 'return require("common.engine.computerPlayers.ModemX.Other")\n')
  write(sealed .. "/notes.txt", "common.engine.computerPlayers.Modem.Board\n")
  os.execute("mkdir -p '" .. ROOT .. "/checkout/" .. Champion.PLAYERS .. "'")
end

local function testTheChampionIsReadFromTheLeagueState()
  makeLeague()
  local champion = Champion.current(ROOT .. "/league")
  assert(champion and champion.entry == "Modem-99" and champion.folder == "Modem99")
  assert(Champion.current(ROOT .. "/nowhere") == nil)
end

local function testSeatingRewritesOwnRequiresAndAddsTheShim()
  makeLeague()
  local folder, changed = Champion.seatEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  assert(folder == "Modem99" and changed)
  local seated = ROOT .. "/checkout/" .. Champion.PLAYERS .. "/Modem99"
  assert(read(seated .. "/Modem.lua") == 'local Board = require("common.engine.computerPlayers.Modem99.Board")\nreturn {}\n')
  assert(read(seated .. "/parts/Board.lua") == 'return require("common.engine.computerPlayers.ModemX.Other")\n',
         "only the CPU's own folder is pointed at the seat")
  assert(read(seated .. "/notes.txt") == "common.engine.computerPlayers.Modem.Board\n", "only Lua is rewritten")
  assert(read(seated .. "/Modem99.lua") == 'return require("common.engine.computerPlayers.Modem99.Modem")\n')
end

local function testAChampionAlreadySeatedIsLeftAlone()
  makeLeague()
  Champion.seatEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  local _, changed = Champion.seatEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  assert(not changed, "a current seat is not written again")
  write(ROOT .. "/checkout/" .. Champion.PLAYERS .. "/Modem99/Modem.lua", "edited\n")
  _, changed = Champion.seatEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  assert(changed, "a seat that differs from the sealed entry is seated again")
end

local function testReloadingDropsOnlyTheWorkingCopy()
  package.loaded["common.engine.computerPlayers.Modem.DebuggerFake"] = {}
  package.loaded["common.engine.computerPlayers.Modem99.DebuggerFake"] = {}
  package.loaded["common.engine.computerPlayers.ModemX.DebuggerFake"] = {}
  Champion.reloadWorkingCopy()
  assert(package.loaded["common.engine.computerPlayers.Modem.DebuggerFake"] == nil)
  assert(package.loaded["common.engine.computerPlayers.Modem99.DebuggerFake"] ~= nil, "the champion stays loaded")
  assert(package.loaded["common.engine.computerPlayers.ModemX.DebuggerFake"] ~= nil)
  package.loaded["common.engine.computerPlayers.Modem99.DebuggerFake"] = nil
  package.loaded["common.engine.computerPlayers.ModemX.DebuggerFake"] = nil
end

local function testOnlyCpuParticipantsGetAFolder()
  assert(Champion.cpuNameFor("working") == "Modem")
  assert(Champion.cpuNameFor("player") == nil)
  assert(Champion.cpuNameFor("recorded") == nil)
  assert(Champion.cpuNameFor("entry") == nil, "an entry participant needs its entry")
end

testTheChampionIsReadFromTheLeagueState()
testSeatingRewritesOwnRequiresAndAddsTheShim()
testAChampionAlreadySeatedIsLeftAlone()
testReloadingDropsOnlyTheWorkingCopy()
testOnlyCpuParticipantsGetAFolder()
os.execute("rm -rf '" .. ROOT .. "'")
