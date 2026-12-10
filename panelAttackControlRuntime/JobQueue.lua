local class = require("common.lib.class")
local json = require("common.lib.dkjson")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- Claims queued script requests and writes their results for the panelAttackControl CLI.
-- Moving a request from queue to jobs marks it as claimed.
---@class JobQueue
---@field files JobFiles
---@field queueDir string
---@field jobsDir string
---@overload fun(files: JobFiles, queueDir: string, jobsDir: string): JobQueue
local JobQueue = class(
  ---@param self JobQueue
  ---@param files JobFiles
  ---@param queueDir string
  ---@param jobsDir string
  function(self, files, queueDir, jobsDir)
    self.files = files
    self.queueDir = queueDir
    self.jobsDir = jobsDir
  end)

---@class JobFiles
---@field list fun(dir: string): string[]
---@field read fun(path: string): string?
---@field write fun(path: string, text: string)
---@field rename fun(from: string, to: string): boolean

---@class Job
---@field id string
---@field dir string
---@field script string
---@field scriptArgs table<string, string>
---@field logPath string
---@field shots string

-- The files a running game shares with the tool. love.filesystem lists the queue folder through a
-- mount, and plain io reads and writes there because love only writes inside its save directory.
---@param queueDir string
---@return JobFiles
function JobQueue.mountQueueFiles(queueDir)
  local mountPoint = "panelAttackControlQueue"
  assert(love.filesystem.mountFullPath(queueDir, mountPoint, "read"), "could not mount the queue at " .. queueDir)

  return {
    list = function()
      return love.filesystem.getDirectoryItems(mountPoint)
    end,
    read = diskFiles.readFile,
    write = function(path, text)
      assert(diskFiles.writeFile(path, text), "cannot write " .. path)
    end,
    rename = function(from, to)
      return os.rename(from, to) ~= nil
    end,
  }
end

-- Claims the first valid request in filename order. Returns nil if none can be claimed.
---@return Job?
function JobQueue:claim()
  local names = {}
  for _, name in ipairs(self.files.list(self.queueDir)) do
    if name:match("%.json$") then
      names[#names + 1] = name
    end
  end
  table.sort(names)

  for _, name in ipairs(names) do
    local id = name:gsub("%.json$", "")
    local dir = self.jobsDir .. "/" .. id
    local path = self.queueDir .. "/" .. name
    local text = self.files.read(path)
    -- The tool may cancel a job after the directory listing.
    if text and self.files.rename(path, dir .. "/job.json") then
      local job = {id = id, dir = dir, logPath = dir .. "/command.log", shots = dir .. "/shots"}
      local decoded = json.decode(text)
      if type(decoded) == "table" and type(decoded.script) == "string" then
        job.script = decoded.script
        job.scriptArgs = decoded.scriptArgs or {}
        return job
      end
      self:finish(job, {status = 1, frames = 0, message = "unreadable job: " .. text})
    end
  end

  return nil
end

-- Writes how a job ended, in one move so the tool never reads half of it
---@param job Job
---@param result ScriptResult
function JobQueue:finish(job, result)
  local temporary = job.dir .. "/result.tmp"
  self.files.write(temporary, json.encode(result))
  self.files.rename(temporary, job.dir .. "/result.json")
end

return JobQueue
