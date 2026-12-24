-- Lets the game load the server's modules, for the unit tests and for checks that run a server beside the game
local util = require("common.lib.util")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local serverModules = {}

-- Returns the size of the file or folder at the path, as lfs.attributes does: alone if it is asked for by name, or else in a table
---@param path string
---@param attributeName "size"?
---@return integer|{size: integer}|nil # nil when nothing is at the path
local function getFileAttributes(path, attributeName)
  assert(attributeName == nil or attributeName == "size", "only the size of a file is known here")
  local handle = io.open(path, "r")
  if not handle then
    return nil
  end
  local size = handle:seek("end")
  handle:close()
  return attributeName and size or {size = size}
end

-- Makes the server's libraries loadable. The checkout's server/lib/lfs.so is built for the Linux server, so a Mac can't load it for
-- server.FileIO. The server only makes, lists and measures files with it, which the shell and io can do just as well.
function serverModules.provideLibraries()
  util.addToCPath("./common/lib/??")
  util.addToCPath("./server/lib/??")
  if love.system.getOS() ~= "OS X" or package.loaded.lfs then
    return
  end

  package.preload.lfs = function()
    return {
      mkdir = function(path)
        return os.execute("mkdir " .. diskFiles.quoteForShell(path) .. " 2>/dev/null")
      end,
      dir = function(path)
        local names = diskFiles.listFileNames(path)
        local i = 0
        return function()
          i = i + 1
          return names[i]
        end
      end,
      attributes = getFileAttributes,
    }
  end
end

return serverModules
