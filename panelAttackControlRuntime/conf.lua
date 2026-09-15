-- Loads the game's configuration under the control run's save identity.
-- LÖVE starts in this runtime folder. Mounting the repository makes game assets available,
-- while package.path resolves modules from the repository working directory.
local runConfig = require("tools.panelAttackControlRuntime.runConfig")
local hooks = require("tools.panelAttackControlRuntime.hooks")
local window = require("tools.panelAttackControlRuntime.window")
local loveVersion = require("tools.panelAttackControlRuntime.loveVersion")

io.stdout:setvbuf("line")

local versionProblem = loveVersion.problem(love.getVersion())
if versionProblem then
  io.stderr:write(versionProblem .. "\n")
  os.exit(1)
end
-- no script can be running this early, so a crash here only has stderr to report to
love.errorhandler = hooks.unattendedCrash(nil, function() end)

local repository = love.filesystem.getWorkingDirectory()
assert(love.filesystem.mountFullPath(repository, "", "read", true), "could not mount the repository at " .. repository)

local run = runConfig.read(os.getenv(runConfig.ENVIRONMENT))
hooks.redirectIdentity(love.filesystem, run.identity)
love.filesystem.setIdentity(run.identity)

-- loaded by its full path, because this folder's own conf.lua is the one love.filesystem sees first
assert(loadfile(repository .. "/conf.lua"))()

local gameConf = love.conf

-- The game's configuration with the run's identity, and a window opened at the size the tool asked
-- for rather than wherever the testing profile's config last left one
---@diagnostic disable-next-line: duplicate-set-field
function love.conf(t)
  gameConf(t)
  t.identity = run.identity
  t.window.width, t.window.height, t.window.x, t.window.y = window.resolve(run.window)
  t.window.fullscreen = false
end
