-- Loads the game's configuration under the control run's save identity.
-- LÖVE starts in this runtime folder, with the game checkout as the working directory. Mounting the
-- checkout makes the game's modules and assets available, and mounting this folder over
-- tools/panelAttackControlRuntime gives every checkout this runtime, whether or not it has a copy.
-- conf.lua runs this, telling it whether the game reuses the window of an earlier command.
local isReusingWindow = ...

-- loaded from this folder directly, since LÖVE before 12 cannot mount it where the requires look
local loveVersion = love.filesystem.load("loveVersion.lua")()
local versionProblem = loveVersion.findProblem(love.getVersion())
if versionProblem then
  io.stderr:write(versionProblem .. "\n")
  os.exit(1)
end

-- LÖVE mounts a folder only once and this one is already the source, so its parent goes in at tools
local toolFolder = love.filesystem.getSource():match("^(.*)/[^/]+/?$")
assert(love.filesystem.mountFullPath(toolFolder, "tools", "read", false), "could not mount the runtime from " .. toolFolder)

local runConfig = require("tools.panelAttackControlRuntime.runConfig")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
local hooks = require("tools.panelAttackControlRuntime.hooks")
local window = require("tools.panelAttackControlRuntime.window")
local windowOrder = require("tools.panelAttackControlRuntime.windowOrder")
-- older LÖVE 12 builds, such as the one the checks run on, load this only after conf.lua
require("love.system")
-- no script can be running this early, so a crash here only has stderr to report to
love.errorhandler = hooks.wrapUnattendedCrash(nil, function() end)
-- no run ever opens one of the game's links in the player's browser
hooks.blockLinks(love.system, function(message)
  io.stderr:write(message .. "\n")
end)

local repository = love.filesystem.getWorkingDirectory()
assert(love.filesystem.mountFullPath(repository, "", "read", true), "could not mount the repository at " .. repository)
hooks.redirectSource(love.filesystem, repository)

local run = runConfig.read(os.getenv(runConfig.ENVIRONMENT))
hooks.redirectIdentity(love.filesystem, run.identity)
love.filesystem.setIdentity(run.identity)

if isReusingWindow then
  diskFiles.sendOutputTo(run.log)
elseif run.behind then
  windowOrder.keepWindowsBehind()
end

-- the game's own flag for a developer's build, which the game's code checks from its first require on
DEBUG_ENABLED = run.debug == true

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
  if window.isNone(run.window) then
    -- LÖVE opens no window for false; set raw, so the language server keeps reading t.window as the table above
    rawset(t, "window", false)
  end
end
