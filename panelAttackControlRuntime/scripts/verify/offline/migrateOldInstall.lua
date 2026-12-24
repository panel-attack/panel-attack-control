--- Check that a first boot beside an old install's save folder copies it and reaches the title screen
--- The old install is a folder made inside the profile's own save directory, so no real one is read.
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local secondGame = require("tools.panelAttackControlRuntime.scripts.lib.secondGame")

local APPDATA = "oldInstallAppdata"
local COPIED_FILE = "oldInstallFile.txt"
-- the folder LÖVE keeps the saves of games that aren't fused in, by system
local LOVE_FOLDERS = {["OS X"] = "LOVE", Linux = "love"}

return function(bot)
  menus.waitForMainMenu(bot)
  local saveDirectory = love.filesystem.getSaveDirectory()
  local oldInstall = APPDATA .. "/" .. LOVE_FOLDERS[love.system.getOS()] .. "/" .. love.filesystem.getIdentity()
  local conf = assert(love.filesystem.read("conf.json"))
  assert(love.filesystem.createDirectory(oldInstall))
  assert(love.filesystem.write(oldInstall .. "/conf.json", conf))
  assert(love.filesystem.write(oldInstall .. "/" .. COPIED_FILE, "copied"))
  assert(love.filesystem.remove("conf.json"))

  local getAppdataDirectory = love.filesystem.getAppdataDirectory
  love.filesystem.getAppdataDirectory = function()
    return saveDirectory .. "/" .. APPDATA
  end
  local ok, trace = pcall(secondGame.run, function()
    love.load({}, {})
    assert(gameState.getTopGameScene().migrationPath, "the boot scene found no old install to copy")
    bot:log("copied the old install, then booted to " .. secondGame.finishBoot())
  end)
  love.filesystem.getAppdataDirectory = getAppdataDirectory
  local copied = love.filesystem.read(COPIED_FILE)
  love.filesystem.write("conf.json", conf)
  love.filesystem.remove(COPIED_FILE)
  os.execute("rm -rf " .. diskFiles.quoteForShell(saveDirectory .. "/" .. APPDATA))

  assert(ok, trace)
  assert(copied == "copied", "the old install's files were not copied")
  bot:quit()
end
