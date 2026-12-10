local blockCounter = require("tools.panelAttackControlRuntime.scripts.cpu.blockCounter")

local PICK = [[
local M = {}
function M.pick(x)
  if x then
    return "yes"
  else
    return "no"
  end
end
return M
]]
-- the lines of PICK its bytecode sits on
local PICK_EXECUTABLE = {1, 2, 3, 4, 6, 9}

---Loads a source through the counters: what its chunk returned, the counter that sees it run, and a function putting
---back the global the counters write to.
---@param source string
---@return any module, table counter, function restore
local function loadCounted(source)
  local instrumented, blocks = blockCounter.instrument(source, 1)
  local counter = {files = {["pick.lua"] = blocks}, ran = {}}
  local previous = rawget(_G, blockCounter.GLOBAL)
  rawset(_G, blockCounter.GLOBAL, counter.ran)
  local module = assert(loadstring(instrumented, "@pick.lua"))()

  return module, counter, function()
    rawset(_G, blockCounter.GLOBAL, previous)
  end
end

local function testInstrumentingKeepsEveryLineWhereItWas()
  local instrumented = blockCounter.instrument(PICK, 1)
  local _, before = string.gsub(PICK, "\n", "")
  local _, after = string.gsub(instrumented, "\n", "")
  assert(before == after, before .. " lines became " .. after)
end

local function testAKeywordInAStringOrCommentOpensNoBlock()
  local _, blocks = blockCounter.instrument("local a = \"if x then\" -- do end\nlocal b = [[repeat]]\n", 1)
  assert(#blocks == 0, #blocks .. " blocks")
end

local function testOnlyTheBranchTakenCountsAsRun()
  local module, counter, restore = loadCounted(PICK)
  module.pick(true)
  restore()
  local hit = blockCounter.findLinesRun(counter, "pick.lua", PICK_EXECUTABLE)
  assert(table.concat(hit, ",") == "1,2,3,4,9", table.concat(hit, ","))
end

local function testAFunctionNeverCalledIsNotEntered()
  local _, counter, restore = loadCounted(PICK)
  restore()
  local _, functions, entered = blockCounter.findLinesRun(counter, "pick.lua", PICK_EXECUTABLE)
  assert(#functions == 1 and functions[1][1] == 2 and functions[1][2] == 8, "functions " .. #functions)
  assert(#entered == 0, #entered .. " entered")
end

testInstrumentingKeepsEveryLineWhereItWas()
testAKeywordInAStringOrCommentOpensNoBlock()
testOnlyTheBranchTakenCountsAsRun()
testAFunctionNeverCalledIsNotEntered()
