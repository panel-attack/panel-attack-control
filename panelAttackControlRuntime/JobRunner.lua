local class = require("common.lib.class")

-- Runs queued scripts one at a time, resetting the game before each and recording the result.
---@class JobRunner
---@field deps JobRunnerDeps
---@field state "idle"|"preparing"|"running"
---@field job Job? the job being prepared or run
---@field idleFrames integer frames since the queue was last looked at
---@overload fun(deps: JobRunnerDeps): JobRunner
local JobRunner = class(
  ---@param self JobRunner
  ---@param deps JobRunnerDeps
  function(self, deps)
    self.deps = deps
    self.state = "idle"
    self.job = nil
    self.idleFrames = deps.pollFrames
  end)

---@class JobRunnerDeps
---@field queue JobQueue
---@field runner table ScriptRunner
---@field slate CleanSlate
---@field loadScript fun(path: string): script: fun(bot: ScriptBot)|nil, loadError: string|nil
---@field setShots fun(dir: string)
---@field log fun(path: string, message: string)
---@field isRunOver fun(): boolean whether the tool has no more scripts for this run
---@field startOver fun() restarts the game, which then waits for the tool's next run
---@field pollFrames integer how often an idle game looks for a script

-- Ends the current job with a result and goes back to waiting
---@param result ScriptResult
function JobRunner:finish(result)
  self.deps.queue:finish(assert(self.job, "no job is being run"), result)
  self.job = nil
  self.state = "idle"
  self.idleFrames = self.deps.pollFrames
end

-- Starts the prepared job's script, or fails the job when the script cannot be loaded
function JobRunner:start()
  local job = assert(self.job, "no job was prepared")
  local runner = self.deps.runner
  runner.logPath = job.logPath
  runner.args = job.scriptArgs
  self.deps.setShots(job.shots)

  local script, loadError = self.deps.loadScript(job.script)
  if not script then
    self.deps.log(job.logPath, "FAILED on frame 0: " .. tostring(loadError))
    self:finish({status = 1, frames = 0, message = tostring(loadError)})
    return
  end
  runner.start(script)
  self.state = "running"
end

-- Advances by one frame
function JobRunner:update()
  if self.state == "idle" then
    self.idleFrames = self.idleFrames + 1
    if self.idleFrames >= self.deps.pollFrames then
      self.idleFrames = 0
      self.job = self.deps.queue:claim()
      if self.job then
        self.deps.slate:begin()
        self.state = "preparing"
      elseif self.deps.isRunOver() then
        self.deps.startOver()
      end
    end
  elseif self.state == "preparing" then
    if self.deps.slate:update() then
      self:start()
    end
  elseif self.state == "running" then
    local runner = self.deps.runner
    runner.update()
    if not runner.isRunning() then
      runner.releaseHeld()
      self:finish(runner.result or {status = 1, frames = runner.frame, message = "the command ended without a result"})
    end
  end
end

-- Fails the job a crash interrupted, so the tool reports it rather than waiting for it
---@param message string
function JobRunner:crash(message)
  local job = self.job
  if not job then
    return
  end
  self.deps.log(job.logPath, "FAILED crashed: " .. message)
  self.deps.queue:finish(job, {status = 1, frames = self.deps.runner.frame or 0, message = "crashed: " .. message})
  self.job = nil
end

return JobRunner
