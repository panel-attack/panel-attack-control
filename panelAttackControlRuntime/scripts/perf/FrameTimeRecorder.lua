-- Times frames and samples where they spend it, for one scenario of a performance run.
local class = require("common.lib.class")
local ffi = require("ffi")
local profiler = require("jit.profile")

local MILLIS = 1000
local BYTES_PER_MB = 1024 * 1024
-- how many of the most sampled functions a summary lists
local TOP_FUNCTIONS = 15
local VM_STATES = {N = "compiled", I = "interpreted", C = "C function", G = "garbage collector", J = "JIT compiler"}

---@class FrameTimeRecorder
---@field frameMillis number[] each measured frame's time in milliseconds, in the order they ran
---@field functionSamples table<string, integer> samples by the innermost function, as path:name
---@field stateSamples table<string, integer> samples by what the VM was doing, as VM_STATES names it
---@field sampleCount integer
---@field isMeasuring boolean whether a frame is being measured, so samples outside one are dropped
---@overload fun(): FrameTimeRecorder
local FrameTimeRecorder = class(
  ---@param self FrameTimeRecorder
  function(self)
    self.frameMillis = {}
    self.functionSamples = {}
    self.stateSamples = {}
    self.sampleCount = 0
    self.isMeasuring = false
  end
)

---The value at or below which a share q of a sorted list lies, by nearest rank. 0 for an empty list.
---@param sorted number[]
---@param q number between 0 and 1
---@return number
function FrameTimeRecorder.getQuantile(sorted, q)
  if #sorted == 0 then
    return 0
  end

  return sorted[math.max(1, math.ceil(q * #sorted))]
end

---Starts jit.profile, which keeps only the samples taken inside a measured frame. One recorder samples at a time.
---@param intervalMillis integer how often to sample
function FrameTimeRecorder:startSampling(intervalMillis)
  profiler.start("fi" .. intervalMillis, function(thread, samples, vmstate)
    if not self.isMeasuring then
      return
    end
    local place = profiler.dumpstack(thread, "pF", 1)
    local state = VM_STATES[vmstate] or vmstate
    self.functionSamples[place] = (self.functionSamples[place] or 0) + samples
    self.stateSamples[state] = (self.stateSamples[state] or 0) + samples
    self.sampleCount = self.sampleCount + samples
  end)
end

---Stops jit.profile, ending the sampling startSampling began.
function FrameTimeRecorder:stopSampling()
  profiler.stop()
end

---Runs one frame's work and records how long it took.
---@param frame fun()
function FrameTimeRecorder:measure(frame)
  self.isMeasuring = true
  local startedAt = love.timer.getTime()
  frame()
  self.frameMillis[#self.frameMillis + 1] = (love.timer.getTime() - startedAt) * MILLIS
  self.isMeasuring = false
end

---Frame time percentiles, in milliseconds.
---@return {frames: integer, p50: number, p99: number, max: number, mean: number}
function FrameTimeRecorder:getFrameStats()
  local sorted = {}
  local total = 0
  for index, millis in ipairs(self.frameMillis) do
    sorted[index] = millis
    total = total + millis
  end
  table.sort(sorted)

  return {
    frames = #sorted,
    p50 = FrameTimeRecorder.getQuantile(sorted, 0.5),
    p99 = FrameTimeRecorder.getQuantile(sorted, 0.99),
    max = sorted[#sorted] or 0,
    mean = total / math.max(1, #sorted),
  }
end

---Frame time percentiles of the frames measured so far, which are then forgotten so the next play starts empty.
---Samples are kept.
---@return {frames: integer, p50: number, p99: number, max: number, mean: number}
function FrameTimeRecorder:takeFrameStats()
  local stats = self:getFrameStats()
  self.frameMillis = {}

  return stats
end

---Rows of name and share of all samples, most sampled first, ties by name.
---@param counts table<string, integer>
---@param total integer
---@param limit integer?
---@return {name: string, share: number}[]
local function listShares(counts, total, limit)
  local rows = {}
  for name, count in pairs(counts) do
    rows[#rows + 1] = {name = name, count = count}
  end
  table.sort(rows, function(a, b)
    if a.count ~= b.count then
      return a.count > b.count
    end
    return a.name < b.name
  end)
  local shares = {}
  for index, row in ipairs(rows) do
    if limit and index > limit then
      break
    end
    shares[index] = {name = row.name, share = row.count / math.max(1, total)}
  end

  return shares
end

---The most sampled functions and what the VM was doing, as shares of the samples taken.
---@return {samples: integer, topFunctions: {name: string, share: number}[], vmStates: {name: string, share: number}[]}
function FrameTimeRecorder:summarizeSamples()
  return {
    samples = self.sampleCount,
    topFunctions = listShares(self.functionSamples, self.sampleCount, TOP_FUNCTIONS),
    vmStates = listShares(self.stateSamples, self.sampleCount),
  }
end

---The Lua heap after two full collections, in MB, so garbage waiting to be collected is not counted.
---@return number
function FrameTimeRecorder.measureSettledLuaHeapMB()
  collectgarbage("collect")
  collectgarbage("collect")

  return collectgarbage("count") / 1024
end

local footprintBuffer
---The process's physical footprint in MB, as Activity Monitor counts it, or nil off macOS.
---@return number?
function FrameTimeRecorder.measureFootprintMB()
  if ffi.os ~= "OSX" then
    return nil
  end
  if not footprintBuffer then
    -- struct rusage_info_v2 from <libproc.h>: a 16-byte uuid, then uint64 fields with ri_phys_footprint the eighth
    pcall(ffi.cdef, "int getpid(void); int proc_pid_rusage(int pid, int flavor, void *buffer);")
    footprintBuffer = ffi.new("uint8_t[512]")
  end
  local RUSAGE_INFO_V2, PHYS_FOOTPRINT_OFFSET = 2, 16 + 7 * 8
  if ffi.C.proc_pid_rusage(ffi.C.getpid(), RUSAGE_INFO_V2, footprintBuffer) ~= 0 then
    return nil
  end

  return tonumber(ffi.cast("uint64_t *", footprintBuffer + PHYS_FOOTPRINT_OFFSET)[0]) / BYTES_PER_MB
end

return FrameTimeRecorder
