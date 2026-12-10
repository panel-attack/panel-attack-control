--- Run the tests of panelAttackControl itself
--- @arg filter  Run only the test files whose name contains this text
--- @flag withoutCpu  Leave out the CPU tests, for a checkout without a computer player for them to load
local Launcher = require("tools.panelAttackControlRuntime.Launcher")

-- The folders of test files, each file a module whose loading runs its tests and fails by raising an error
local TEST_FOLDERS = {"tests"}
local CPU_TEST_FOLDERS = {"cpu/tests"}

-- The module names of every test file in the folders, in name order
---@param folders string[] folders under the runtime
---@return string[]
local function findTestModules(folders)
  local modules = {}
  for _, folder in ipairs(folders) do
    local path = "tools/panelAttackControlRuntime/" .. folder
    for _, file in ipairs(love.filesystem.getDirectoryItems(path)) do
      local name = file:match("^(.+Tests)%.lua$")
      if name then
        modules[#modules + 1] = ("tools.panelAttackControlRuntime." .. folder .. "." .. name):gsub("/", ".")
      end
    end
  end
  table.sort(modules)
  return modules
end

return function(bot)
  local filter = bot:getArg("filter")
  local folders = {unpack(TEST_FOLDERS)}
  if not bot:getArg("withoutCpu") then
    for _, folder in ipairs(CPU_TEST_FOLDERS) do
      folders[#folders + 1] = folder
    end
  end
  local ran, failed = 0, 0
  -- fresh copies of the runtime, so ScriptRunnerTests drives its own runner instead of the one running this script
  Launcher.isolateModules("tools.panelAttackControlRuntime.", function()
    for _, name in ipairs(findTestModules(folders)) do
      if not filter or string.find(name, filter, 1, true) then
        ran = ran + 1
        local ok, message = pcall(require, name)
        if not ok then
          failed = failed + 1
          bot:log("FAILED " .. name .. ": " .. tostring(message))
        end
      end
    end
  end)

  if ran == 0 then
    bot:fail("no test matches " .. tostring(filter))
  end
  bot:log(string.format("%d of %d test files passed", ran - failed, ran))
  if failed > 0 then
    bot:fail(failed .. " test files failed")
  end
end
