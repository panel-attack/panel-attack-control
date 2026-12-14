--- Walk the puzzle menu through a path of entries and photograph it with the last one highlighted
--- Opens each entry of the path but the last, highlights the last, and takes a screenshot of the menu with its preview.
--- @required path  Entries to walk, separated by commas, such as "Missions,Intermediate,Intermediate Inserts,4"
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

---Splits the path argument into its entries.
---@param text string
---@return string[]
local function splitPathEntries(text)
  local entries = {}
  for entry in string.gmatch(text, "[^,]+") do
    entries[#entries + 1] = entry
  end

  return entries
end

---Lists the labels of the focused menu, one press down at a time, for a failure message.
---@return string
local function walkMenuLabels(bot)
  local seen = {}
  for _ = 1, 30 do
    local text = tostring(bot:getSelectedEntryLabel())
    if seen[1] == text then
      break
    end
    seen[#seen + 1] = text
    bot:press("down", 2)
    bot:wait(8)
  end

  return table.concat(seen, " | ")
end

---Highlights an entry of the focused menu or fails naming the entries it has.
local function highlight(bot, text)
  if not bot:selectEntry(text, {exact = true}) then
    bot:log("menu at failure: " .. tostring(bot:takeShot("missing")))
    bot:fail("no entry '" .. text .. "', entries: " .. walkMenuLabels(bot))
  end
end

return function(bot)
  local entries = splitPathEntries(bot:getArg("path"))
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {"z"})
  for i = 1, #entries - 1 do
    highlight(bot, entries[i])
    bot:tapSelect(20)
  end
  highlight(bot, entries[#entries])
  bot:wait(20)
  bot:log("screenshot at " .. tostring(bot:takeShot("menu")))
  bot:quit()
end
