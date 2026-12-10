--- Replay recorded server games and fail if any no longer end the way they did
--- Checks the server replays in the profile's save folder, deleting each one that passes, and lists
--- the faulty ones. Run it with run --queue: a game of its own has a separate save folder.
--- @arg replay  Check only this replay, a path inside the save folder
local Launcher = require("tools.panelAttackControlRuntime.Launcher")
local json = require("common.lib.dkjson")
-- loaded here so its counters are the ones the launcher uses and are still readable after it ends
local verifier = require("common.tests.engine.IntegrityVerification")

local LAUNCHER = "verificationLauncher.lua"
local OUTPUT = "problematicReplays/faulty.json"

-- The folder the launcher checks, read from the launcher so the two cannot disagree
---@return string
local function readReplayFolder()
  local source = love.filesystem.read(LAUNCHER) or ""

  return source:match('VERIFICATION_PATH%s*=%s*"([^"]+)"') or ("the folder VERIFICATION_PATH names in " .. LAUNCHER)
end

return function(bot)
  local single = bot:getArg("replay")
  local args = single and {"debug", single} or {}
  local saveDirectory = love.filesystem.getSaveDirectory()
  love.filesystem.remove(OUTPUT)
  local processedBefore = verifier.processed

  local status = Launcher.run(bot, LAUNCHER, args)
  if status ~= 0 then
    bot:fail(LAUNCHER .. " ended with exit status " .. status)
  end

  -- a bulk run over a missing or empty folder finishes cleanly having checked nothing
  local processed = verifier.processed - processedBefore
  if not single and processed == 0 then
    bot:fail("no replays were checked: put server replays in " .. saveDirectory .. "/" .. readReplayFolder())
  end

  local text = love.filesystem.read(OUTPUT)
  if not text then
    bot:fail("no " .. OUTPUT .. " was written in " .. saveDirectory)
  end
  local faulty = json.decode(text) or {}
  for _, replay in ipairs(faulty) do
    bot:log("faulty " .. tostring(replay.path) .. ": " .. tostring(replay.reason))
  end
  if #faulty > 0 then
    bot:fail(#faulty .. " faulty replays, listed in " .. saveDirectory .. "/" .. OUTPUT)
  end
  bot:log(single and ("checked " .. single) or ("checked " .. processed .. " replays, none faulty"))
end
