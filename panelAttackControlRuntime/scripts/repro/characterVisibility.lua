--- One-off: log why each character is or isn't on the character select grid, then photograph Vs Self character select
--- Logs the save directory, the theme's characters.txt, the blacklist, every loaded character with its path and
--- visible flag, and the ids the grid draws, so a mod that hides other characters can be traced to the filter that did it.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local tableUtils = require("common.lib.tableUtils")

local KEYS = menus.PLAYER_KEYS[1]

local function sortedKeys(t)
  local keys = {}
  for key in pairs(t) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  return keys
end

return function(bot)
  menus.toMainMenu(bot)
  bot:log("save directory: " .. love.filesystem.getSaveDirectory())
  bot:log("theme: " .. config.theme .. " at " .. themes[config.theme].path)
  local themeList = themes[config.theme].path .. "/characters.txt"
  if love.filesystem.getInfo(themeList) then
    bot:log("theme characters.txt: " .. love.filesystem.read(themeList):gsub("\n", ", "))
  else
    bot:log("theme characters.txt: none")
  end
  bot:log("blacklist: " .. (love.filesystem.read("characters/blacklist.txt") or "none"))

  for _, id in ipairs(sortedKeys(allCharacters)) do
    local character = allCharacters[id]
    bot:log(string.format("character %s: path %s, isVisible %s, enabled %s, visible %s", id, character.path,
      tostring(character.isVisible), tostring(characters[id] ~= nil), tostring(tableUtils.contains(visibleCharacters, id))))
  end
  bot:log("config.character: " .. tostring(config.character))
  bot:log("visibleCharacters: " .. table.concat(visibleCharacters, ", "))

  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {KEYS.swap})
  bot:wait(30)
  bot:shot("character-select")
  bot:quit()
end
