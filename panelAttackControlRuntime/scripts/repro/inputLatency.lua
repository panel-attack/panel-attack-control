--- One-off: records, in mach nanoseconds, when each loop frame starts, when each controller event reaches the game's handlers and when
--- each frame is presented, so a kernel-timestamped HID log taken alongside can be lined up against them. Play with the controller while it runs.
--- @arg seconds  how long to record (default 90)
--- @arg out      absolute path of the file to write
local ffi = require("ffi")
local CustomRun = require("client.src.CustomRun")

ffi.cdef [[
  typedef struct { uint32_t numer; uint32_t denom; } pac_mach_timebase_info;
  uint64_t mach_absolute_time(void);
  int mach_timebase_info(pac_mach_timebase_info *info);
]]

local timebase = ffi.new("pac_mach_timebase_info")
ffi.C.mach_timebase_info(timebase)
local NUMER, DENOM = tonumber(timebase.numer), tonumber(timebase.denom)

local function nowNs()
  return tonumber(ffi.C.mach_absolute_time()) * NUMER / DENOM
end

local JOYSTICK_EVENTS = {"joystickpressed", "joystickreleased", "joystickhat", "gamepadpressed", "gamepadreleased"}

return function(bot)
  local seconds = tonumber(bot:arg("seconds", "90"))
  local path = bot:arg("out", nil)
  if not path then
    bot:fail("--out is required")
  end
  local lines = {}
  local frame = 0

  local originalHandlers = {}
  for _, name in ipairs(JOYSTICK_EVENTS) do
    local original = love.handlers[name]
    originalHandlers[name] = original
    love.handlers[name] = function(joystick, a, b, ...)
      lines[#lines + 1] = string.format("E %.0f %d %s %s %s", nowNs(), frame, name, tostring(a), tostring(b))
      return original(joystick, a, b, ...)
    end
  end

  local originalPresent = love.graphics.present
  love.graphics.present = function(...)
    local start = nowNs()
    originalPresent(...)
    lines[#lines + 1] = string.format("P %.0f %.0f %d", start, nowNs(), frame)
  end

  local originalRunInternal = love.runInternal
  love.runInternal = function(...)
    frame = frame + 1
    local start = nowNs()
    local result = originalRunInternal(...)
    local m = CustomRun.runMetrics
    lines[#lines + 1] = string.format("F %d %.0f %.3f %.3f %.3f %.3f %.3f", frame, start, m.dt * 1000, m.updateDuration * 1000,
      m.drawDuration * 1000, m.presentDuration * 1000, m.sleepDuration * 1000)
    return result
  end

  bot:log("recording for " .. seconds .. "s, play with the controller")
  bot:waitSeconds(seconds)

  love.runInternal = originalRunInternal
  love.graphics.present = originalPresent
  for name, original in pairs(originalHandlers) do
    love.handlers[name] = original
  end

  local file = assert(io.open(path, "w"))
  file:write(table.concat(lines, "\n"), "\n")
  file:close()
  bot:log("wrote " .. #lines .. " lines to " .. path)
  bot:quit()
end
