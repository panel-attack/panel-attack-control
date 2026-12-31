-- Loads the game and installs the runtime callbacks.
-- These manage the window, run queued scripts, and report crashes before exiting.
local runConfig = require("tools.panelAttackControlRuntime.runConfig")
local hooks = require("tools.panelAttackControlRuntime.hooks")
local window = require("tools.panelAttackControlRuntime.window")
local windowReuse = require("tools.panelAttackControlRuntime.windowReuse")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local run = runConfig.read(os.getenv(runConfig.ENVIRONMENT))

-- before any module that loads game code: the game's UI reads fonts as it loads, which needs the stand-in graphics
if window.isNone(run.window) then
  require("tools.panelAttackControlRuntime.windowless").install(love)
  hooks.silenceAudio(love.audio)
end

windowReuse.trackThreads(love.thread)

local ScriptRunner = require("tools.panelAttackControlRuntime.ScriptRunner")
local DebugShot = require("tools.panelAttackControlRuntime.DebugShot")
local JobQueue = require("tools.panelAttackControlRuntime.JobQueue")
local JobRunner = require("tools.panelAttackControlRuntime.JobRunner")
local CleanSlate = require("tools.panelAttackControlRuntime.CleanSlate")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")
local secondGame = require("tools.panelAttackControlRuntime.scripts.lib.secondGame")

-- how often an idle game looks for a queued script
local POLL_FRAMES = 15

local repository = love.filesystem.getWorkingDirectory()
local title = "Panel Attack " .. run.identity

---@type JobRunner?
local jobRunner = nil

-- Reports a crash on the script it interrupted
---@param message string
local function reportCrash(message)
  if jobRunner then
    jobRunner:crash((message:gsub("^FAILED crashed: ", "")))
  end
end

local startupCrash = hooks.wrapUnattendedCrash(nil, reportCrash)
love.errorhandler = startupCrash

sceneNames.findOlderModules(package.loaders, love.filesystem)

secondGame.rememberStartingGlobals()

-- loaded by its full path, because this folder's own main.lua is the one love.filesystem sees first
assert(loadfile(repository .. "/main.lua"))()

if love.errorhandler ~= startupCrash then
  love.errorhandler = hooks.wrapUnattendedCrash(love.errorhandler, reportCrash)
end

-- Puts the window back where the tool asked for it
local function parkWindow()
  if love.window.getFullscreen() then
    love.window.setFullscreen(false)
  end
  window.park(run.window, title)
end

-- The runner that takes queued scripts
---@return JobRunner
local function createJobRunner()
  return JobRunner({
    queue = JobQueue(JobQueue.mountQueueFiles(run.queue), run.queue, run.jobs),
    runner = ScriptRunner,
    slate = CleanSlate({
      game = function()
        return GAME
      end,
      config = function()
        return config
      end,
      writeConfig = function()
        write_conf_file()
      end,
      pushEvent = function(...)
        love.event.push(...)
      end,
      parkWindow = parkWindow,
    }),
    loadScript = ScriptRunner.load,
    setShots = function(dir)
      DebugShot.shotsDirectory = dir
    end,
    log = ScriptRunner.appendLine,
    isRunOver = function()
      return not diskFiles.doesFileExist(os.getenv(runConfig.ENVIRONMENT))
    end,
    startOver = windowReuse.startOver,
    pollFrames = POLL_FRAMES,
  })
end

love.load = hooks.wrapLoad(love.load, parkWindow, function()
  hooks.shareScriptDriving(require, ScriptRunner.isRunning)
  jobRunner = createJobRunner()
  windowReuse.rememberRenderer(config)
end)
love.update = hooks.wrapUpdate(love.update, function()
  if jobRunner then
    jobRunner:update()
  end
end)
love.focus = hooks.wrapFocus(love.focus)
