local JobQueue = require("tools.panelAttackControlRuntime.JobQueue")
local json = require("common.lib.dkjson")

-- a folder tree in a table, standing in for the files the tool and the game share
local function fakeFiles(files)
  local fs = {files = files or {}}
  fs.list = function(dir)
    local names = {}
    for path in pairs(fs.files) do
      local name = path:match("^" .. dir:gsub("%p", "%%%0") .. "/([^/]+)$")
      if name then
        names[#names + 1] = name
      end
    end

    return names
  end
  fs.read = function(path)
    return fs.files[path]
  end
  fs.write = function(path, text)
    fs.files[path] = text
  end
  fs.rename = function(from, to)
    if not fs.files[from] then
      return false
    end
    fs.files[to] = fs.files[from]
    fs.files[from] = nil

    return true
  end

  return fs
end

local function job(script, scriptArgs)
  return json.encode({script = script, scriptArgs = scriptArgs or {}})
end

-- Claims the next job of a queue that has one
---@param queue JobQueue
---@return Job
local function claimJob(queue)
  return assert(queue:claim(), "the queue had no job to claim")
end

local function testAnEmptyQueueHasNothingToClaim()
  local queue = JobQueue(fakeFiles(), "/q", "/j")
  assert(queue:claim() == nil)
end

local function testTheOldestJobIsClaimedFirst()
  local fs = fakeFiles({["/q/20260913-2.json"] = job("b.lua"), ["/q/20260913-1.json"] = job("a.lua")})
  local claimed = claimJob(JobQueue(fs, "/q", "/j"))
  assert(claimed.id == "20260913-1", claimed.id)
  assert(claimed.script == "a.lua")
end

local function testAFileStillBeingWrittenIsNotAJob()
  local fs = fakeFiles({["/q/20260913-1.tmp"] = "{"})
  assert(JobQueue(fs, "/q", "/j"):claim() == nil)
end

-- a claimed job leaves the queue, so the tool can tell waiting from running by where the file is
local function testClaimingMovesTheJobIntoItsOwnFolder()
  local fs = fakeFiles({["/q/7.json"] = job("a.lua", {entry = "mm_options"})})
  local claimed = claimJob(JobQueue(fs, "/q", "/j"))
  assert(fs.files["/q/7.json"] == nil)
  assert(fs.files["/j/7/job.json"] ~= nil)
  assert(claimed.scriptArgs.entry == "mm_options")
  assert(claimed.logPath == "/j/7/command.log", claimed.logPath)
  assert(claimed.shots == "/j/7/shots", claimed.shots)
end

local function testFinishingWritesTheResultTheToolWaitsFor()
  local fs = fakeFiles({["/q/7.json"] = job("a.lua")})
  local queue = JobQueue(fs, "/q", "/j")
  local claimed = claimJob(queue)
  queue:finish(claimed, {status = 1, frames = 30, message = "boom"})
  local result = json.decode(fs.files["/j/7/result.json"])
  assert(result.status == 1 and result.frames == 30 and result.message == "boom")
end

-- close removes waiting jobs, and the game must not fail over a job that vanished under it
local function testAJobThatCannotBeMovedIsSkipped()
  local fs = fakeFiles({["/q/1.json"] = job("a.lua"), ["/q/2.json"] = job("b.lua")})
  local rename = fs.rename
  fs.rename = function(from, to)
    if from == "/q/1.json" then
      return false
    end
    return rename(from, to)
  end
  local claimed = claimJob(JobQueue(fs, "/q", "/j"))
  assert(claimed.id == "2", claimed.id)
end

local function testAnUnreadableJobIsFailedAndSkipped()
  local fs = fakeFiles({["/q/1.json"] = "not json", ["/q/2.json"] = job("b.lua")})
  local claimed = claimJob(JobQueue(fs, "/q", "/j"))
  assert(claimed.id == "2")
  local result = json.decode(fs.files["/j/1/result.json"])
  assert(result.status == 1 and result.message:find("unreadable", 1, true), fs.files["/j/1/result.json"])
end

testAnEmptyQueueHasNothingToClaim()
testTheOldestJobIsClaimedFirst()
testAFileStillBeingWrittenIsNotAJob()
testClaimingMovesTheJobIntoItsOwnFolder()
testFinishingWritesTheResultTheToolWaitsFor()
testAJobThatCannotBeMovedIsSkipped()
testAnUnreadableJobIsFailedAndSkipped()
