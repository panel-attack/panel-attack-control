--- Film the notifications confirming an action, frame by frame at a steady 60 frames a second
--- Writes the game canvas as a PNG every frame into --out, with frames.tsv beside them: one line per
--- frame holding a caption for what is happening. The game's clock is held to the film's, one 60th of
--- a second per frame, so the notifications move on film as they do when played however long a shot takes.
--- @required out the absolute directory the frames go into
--- @required clip screenshot, copy, stack or sceneChange
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local holdClockToFilm = require("tools.panelAttackControlRuntime.scripts.lib.filmClock")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local LEAD_FRAMES = 40
local TAIL_FRAMES = 40
local GONE_FRAMES = 60 * 10
local GARBAGE_FRAMES = 10

---@param bot ScriptBot
local function waitForNotificationsToLeave(bot)
  if not bot:waitForState(function()
    return #GAME.notificationCenter.notifications == 0 and #GAME.notificationCenter.waiting == 0
  end, GONE_FRAMES) then
    bot:fail("the notifications did not leave on their own")
  end
end

---@param bot ScriptBot
local function copyStack(bot)
  bot:sendKeyDown("lctrl")
  bot:wait(2)
  bot:tap("c", 2)
  bot:sendKeyUp("lctrl")
end

local function filmScreenshot(bot, film)
  menus.waitForMainMenu(bot)
  film:start("Main menu")
  bot:wait(LEAD_FRAMES)
  film.caption = "F2 takes a screenshot: the notification slides in from the right, holds and slides back out"
  bot:tap("f2", 0)
  waitForNotificationsToLeave(bot)
end

local function filmCopy(bot, film)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  menus.checkClockRuns(bot)
  film:start("Vs Self match")
  bot:wait(LEAD_FRAMES)
  film.caption = "Ctrl+C copies the stack info: the notification confirms it while play goes on"
  copyStack(bot)
  waitForNotificationsToLeave(bot)
end

local function filmStack(bot, film)
  menus.waitForMainMenu(bot)
  film:start("Main menu")
  bot:wait(LEAD_FRAMES)
  film.caption = "F2 pressed five times: three notifications slide in one after another, the other two wait their turn"
  for _ = 1, 5 do
    bot:tap("f2", 4)
  end
  bot:wait(60 * 3)
  film.caption = "Each keeps its place; once one has slid out, a waiting notification slides into that place"
  waitForNotificationsToLeave(bot)
end

local function filmSceneChange(bot, film)
  menus.waitForMainMenu(bot)
  -- the replays entry is highlighted before filming, as the main menu does not move along its rows on the film's clock
  local entry = "mm_replay_browser"
  if menus.isMainMenuNested() then
    menus.goBackToHome(bot)
    entry = "menu_replays"
  end
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no " .. entry .. " entry, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  film:start("Main menu")
  bot:wait(LEAD_FRAMES)
  film.caption = "F2 on the main menu, then straight into Replays: the notification stays up across the scene change"
  bot:tap("f2", 20)
  bot:tapSelect(10)
  bot:waitForScene("ReplayBrowserScene", menus.SCENE_FRAMES)
  film.caption = "Replays: the notification from the main menu finishes its hold here and leaves"
  waitForNotificationsToLeave(bot)
end

local clips = {
  screenshot = filmScreenshot,
  copy = filmCopy,
  stack = filmStack,
  sceneChange = filmSceneChange,
}

return function(bot)
  local out = bot:getArg("out")
  if not out or out:sub(1, 1) ~= "/" then
    bot:fail("--out must be an absolute directory")
  end
  local clip = clips[bot:getArg("clip")]
  if not clip then
    bot:fail("--clip must be screenshot, copy, stack or sceneChange")
  end
  diskFiles.makeDirectory(out)
  local tsv = assert(io.open(out .. "/frames.tsv", "w"))
  local film = {recording = false, frame = 0, caption = ""}
  -- holding the clock from the start would keep the game from claiming a device in character select
  function film:start(caption)
    self.caption = caption
    self.recording = true
    self.releaseClock = holdClockToFilm()
  end
  bot:watch(function()
    if not film.recording then
      return
    end
    film.frame = film.frame + 1
    bot:takeShot(string.format("%s/%05d.png", out, film.frame))
    tsv:write(film.frame, "\t", film.caption, "\n")
    -- each shot leaves an 8 MB image the collector cannot see the size of
    if film.frame % GARBAGE_FRAMES == 0 then
      collectgarbage("collect")
    end
  end)

  clip(bot, film)
  bot:wait(TAIL_FRAMES)
  film.recording = false
  tsv:close()
  film.releaseClock()
  bot:log("filmed " .. film.frame .. " frames into " .. out)
  bot:quit()
end
