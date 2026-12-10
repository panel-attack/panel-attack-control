local Champion = require("tools.panelAttackControlRuntime.cpu.debugger.Champion")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- The champion is seated the way seatChampion.sh seats it, once; unloading the working copy's folder leaves the
-- champion's loaded.

local ROOT = love.filesystem.getSaveDirectory() .. "/debuggerChampionTests"
-- the working copy's CPU folder, as the debugger command's --cpu names it
local WORKING = "StateBasedCPU"

-- Writes a file under ROOT, making its folder first
---@param path string
---@param text string
local function write(path, text)
  diskFiles.makeDirectory(string.match(path, "^(.*)/[^/]+$"))
  assert(diskFiles.writeFile(path, text), "cannot write " .. path)
end

local function makeLeague()
  os.execute("rm -rf " .. diskFiles.quoteForShell(ROOT))
  write(ROOT .. "/league/state.lua", 'return {champion = "Modem-99"}\n')
  local sealed = ROOT .. "/league/sealed/Modem-99/cpu/Modem"
  write(sealed .. "/Modem.lua", 'local Board = require("common.engine.computerPlayers.Modem.Board")\nreturn {}\n')
  write(sealed .. "/parts/Board.lua", 'return require("common.engine.computerPlayers.ModemX.Other")\n')
  write(sealed .. "/notes.txt", "common.engine.computerPlayers.Modem.Board\n")
  diskFiles.makeDirectory(ROOT .. "/checkout/" .. Champion.PLAYERS)
end

local function testTheChampionIsReadFromTheLeagueState()
  makeLeague()
  local champion = Champion.findCurrent(ROOT .. "/league")
  assert(champion and champion.entry == "Modem-99" and champion.folder == "Modem99")
  assert(Champion.findCurrent(ROOT .. "/nowhere") == nil)
end

local function testSeatingRewritesOwnRequiresAndAddsTheShim()
  makeLeague()
  local folder, changed = Champion.installEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  assert(folder == "Modem99" and changed)
  local seated = ROOT .. "/checkout/" .. Champion.PLAYERS .. "/Modem99"
  assert(diskFiles.readFile(seated .. "/Modem.lua") == 'local Board = require("common.engine.computerPlayers.Modem99.Board")\nreturn {}\n')
  assert(diskFiles.readFile(seated .. "/parts/Board.lua") == 'return require("common.engine.computerPlayers.ModemX.Other")\n',
         "only the CPU's own folder is pointed at the seat")
  assert(diskFiles.readFile(seated .. "/notes.txt") == "common.engine.computerPlayers.Modem.Board\n", "only Lua is rewritten")
  assert(diskFiles.readFile(seated .. "/Modem99.lua") == 'return require("common.engine.computerPlayers.Modem99.Modem")\n')
end

local function testAChampionAlreadySeatedIsLeftAlone()
  makeLeague()
  Champion.installEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  local _, changed = Champion.installEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  assert(not changed, "a current seat is not written again")
  write(ROOT .. "/checkout/" .. Champion.PLAYERS .. "/Modem99/Modem.lua", "edited\n")
  _, changed = Champion.installEntry("Modem-99", ROOT .. "/league", ROOT .. "/checkout")
  assert(changed, "a seat that differs from the sealed entry is seated again")
end

-- An entry copied from a folder named other than the entry, Haste-5 from StateBasedCPU, is seated from that folder.
local function testAnEntryIsSeatedFromTheFolderItsManifestNames()
  makeLeague()
  local sealed = ROOT .. "/league/sealed/Haste-5"
  write(sealed .. "/manifest.lua", 'return {name = "Haste", folder = "StateBasedCPU", number = 5}\n')
  write(sealed .. "/cpu/StateBasedCPU/StateBasedCPU.lua",
        'local Board = require("common.engine.computerPlayers.StateBasedCPU.Board")\nreturn {}\n')
  local folder = Champion.installEntry("Haste-5", ROOT .. "/league", ROOT .. "/checkout")
  assert(folder == "Haste5", "the seat is named after the entry, got " .. tostring(folder))
  local seated = ROOT .. "/checkout/" .. Champion.PLAYERS .. "/Haste5"
  assert(diskFiles.readFile(seated .. "/StateBasedCPU.lua")
         == 'local Board = require("common.engine.computerPlayers.Haste5.Board")\nreturn {}\n',
         "its own requires point at the seat")
  assert(diskFiles.readFile(seated .. "/Haste5.lua") == 'return require("common.engine.computerPlayers.Haste5.StateBasedCPU")\n',
         "the shim loads the CPU's own file")
end

local function testUnloadingDropsOnlyThatFolder()
  package.loaded["common.engine.computerPlayers." .. WORKING .. ".DebuggerFake"] = {}
  package.loaded["common.engine.computerPlayers.Modem99.DebuggerFake"] = {}
  package.loaded["common.engine.computerPlayers." .. WORKING .. "X.DebuggerFake"] = {}
  Champion.unload(WORKING)
  assert(package.loaded["common.engine.computerPlayers." .. WORKING .. ".DebuggerFake"] == nil)
  assert(package.loaded["common.engine.computerPlayers.Modem99.DebuggerFake"] ~= nil, "the champion stays loaded")
  assert(package.loaded["common.engine.computerPlayers." .. WORKING .. "X.DebuggerFake"] ~= nil)
  package.loaded["common.engine.computerPlayers.Modem99.DebuggerFake"] = nil
  package.loaded["common.engine.computerPlayers." .. WORKING .. "X.DebuggerFake"] = nil
end

local function testOnlyCpuParticipantsGetAFolder()
  assert(Champion.prepareCpuName("working", nil, WORKING) == WORKING)
  assert(Champion.prepareCpuName("player", nil, WORKING) == nil)
  assert(Champion.prepareCpuName("recorded", nil, WORKING) == nil)
  assert(Champion.prepareCpuName("entry", nil, WORKING) == nil, "an entry participant needs its entry")
end

local function testTheWorkingCopyNeedsItsCpuNamed()
  assert(not pcall(Champion.prepareCpuName, "working"), "a working participant with no CPU named is refused, not defaulted")
end

testTheChampionIsReadFromTheLeagueState()
testSeatingRewritesOwnRequiresAndAddsTheShim()
testAChampionAlreadySeatedIsLeftAlone()
testAnEntryIsSeatedFromTheFolderItsManifestNames()
testUnloadingDropsOnlyThatFolder()
testOnlyCpuParticipantsGetAFolder()
testTheWorkingCopyNeedsItsCpuNamed()
os.execute("rm -rf " .. diskFiles.quoteForShell(ROOT))
