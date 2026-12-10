-- Reads a git diff -U0 on standard input and names each function it adds that breaks the naming rules in CONTRIBUTING.md.
--   luajit lint/lintFunctionNames.lua            exits 1 when one does, for the pre-commit hook and the pull request check
--   luajit lint/lintFunctionNames.lua --github   also writes each as a GitHub error on its line
-- Every function in the repository follows the rules, so the check runs on a diff of every Lua file:
--   git diff -U0 4b825dc642cb6eb9a060e54bf8d69288fbee4904 HEAD -- '*.lua' | luajit lint/lintFunctionNames.lua
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local FunctionNameLint = require("FunctionNameLint")

local isForGithub = arg[1] == "--github"
local problems = FunctionNameLint.findProblems(io.read("*a"))

for _, problem in ipairs(problems) do
  if isForGithub then
    io.stdout:write(string.format("::error file=%s,line=%d,title=Function name::%s %s\n", problem.path, problem.line,
      problem.name, problem.message))
  end
  io.stderr:write(string.format("%s:%d: %s %s\n", problem.path, problem.line, problem.name, problem.message))
end

if #problems > 0 then
  io.stderr:write("function names: " .. #problems .. " functions break the naming rules in CONTRIBUTING.md; rename them\n")
  os.exit(1)
end
