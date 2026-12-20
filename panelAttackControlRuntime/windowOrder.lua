-- Opens the game's window behind every other window, so a run doesn't cover what the player is doing.
-- SDL's hints, which the tool sets in the game's environment, keep the game from becoming the active app, but macOS
-- still puts the window of an inactive app on top of the others when SDL orders it front.
local ffi = require("ffi")

local windowOrder = {}

ffi.cdef([[
void *objc_getClass(const char *name);
void *sel_registerName(const char *name);
void *class_getInstanceMethod(void *class, void *selector);
void method_exchangeImplementations(void *first, void *second);
]])

-- Makes AppKit send a window to the back wherever it is asked to bring one to the front. Call it before LÖVE opens the
-- window and only once in a process, since a second exchange undoes the first; does nothing outside macOS
function windowOrder.keepWindowsBehind()
  if ffi.os ~= "OSX" then
    return
  end
  local windowClass = ffi.C.objc_getClass("NSWindow")
  local orderFront = ffi.C.class_getInstanceMethod(windowClass, ffi.C.sel_registerName("orderFront:"))
  local orderBack = ffi.C.class_getInstanceMethod(windowClass, ffi.C.sel_registerName("orderBack:"))
  ffi.C.method_exchangeImplementations(orderFront, orderBack)
end

return windowOrder
