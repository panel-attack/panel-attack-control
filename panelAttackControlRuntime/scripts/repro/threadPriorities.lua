--- One-off: logs every thread of the game with its mach thread id, name and scheduling priority (macOS only)
--- @arg wait  seconds to wait first so controllers and audio have started their threads (default 3)
--- @arg hold  seconds to stay open afterwards, so the process can be sampled (default 0)
local ffi = require("ffi")

ffi.cdef [[
  typedef unsigned int pac_mach_port_t;
  extern pac_mach_port_t mach_task_self_;
  int getpid(void);
  int task_threads(pac_mach_port_t task, pac_mach_port_t **threads, unsigned int *count);
  int thread_info(pac_mach_port_t thread, int flavor, int *info, unsigned int *count);
  typedef struct { uint64_t thread_id; uint64_t thread_handle; uint64_t dispatch_qaddr; } pac_thread_identifier_info;
  typedef struct {
    uint64_t pth_user_time; uint64_t pth_system_time; int32_t pth_cpu_usage; int32_t pth_policy; int32_t pth_run_state;
    int32_t pth_flags; int32_t pth_sleep_time; int32_t pth_curpri; int32_t pth_priority; int32_t pth_maxpriority; char pth_name[64];
  } pac_thread_extended_info;
]]

local THREAD_IDENTIFIER_INFO = 4
local THREAD_EXTENDED_INFO = 5

local function info(thread, flavor, ctype)
  local value = ffi.new(ctype)
  local count = ffi.new("unsigned int[1]", ffi.sizeof(ctype) / 4)
  local result = ffi.C.thread_info(thread, flavor, ffi.cast("int *", value), count)
  return result == 0 and value or nil
end

return function(bot)
  bot:waitSeconds(tonumber(bot:arg("wait", "3")))
  local threads = ffi.new("pac_mach_port_t *[1]")
  local count = ffi.new("unsigned int[1]")
  assert(ffi.C.task_threads(ffi.C.mach_task_self_, threads, count) == 0)
  for i = 0, count[0] - 1 do
    local identifier = info(threads[0][i], THREAD_IDENTIFIER_INFO, "pac_thread_identifier_info")
    local extended = info(threads[0][i], THREAD_EXTENDED_INFO, "pac_thread_extended_info")
    if identifier and extended then
      bot:log(string.format("thread %s pri %d base %d user %.1fms name '%s'", tostring(identifier.thread_id):gsub("ULL", ""),
        extended.pth_curpri, extended.pth_priority, tonumber(extended.pth_user_time) / 1e6, ffi.string(extended.pth_name)))
    end
  end
  bot:log("pid " .. ffi.C.getpid())
  bot:waitSeconds(tonumber(bot:arg("hold", "0")))
  bot:quit()
end
