--- Film each glossary demo's Solution as PNG frames
--- One folder per term under capture/glossary/ in the save folder, drawn by the game's own renderer with Esme's garbage and the player's
--- panels. Run glossary/solve first; a term whose puzzle has no Solution is skipped.
--- @required site  The website checkout, the folder guide.html is in
--- @arg term  Only the term with this id
--- @arg page  glossary, the default, howToPlay for the How to Play steps in guide/howToPlay.js and their boards in
---   guide/howToPlay-puzzles.json, or lessons for the examples of the guide's lessons in guide/lessons.js
local InputCompression = require("common.data.InputCompression")
local json = require("common.lib.dkjson")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local demoMatch = require("tools.panelAttackControlRuntime.scripts.glossary.demoMatch")
local filming = require("tools.panelAttackControlRuntime.scripts.lib.filming")
local glossaryData = require("tools.panelAttackControlRuntime.scripts.glossary.glossaryData")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

return function(bot)
  local site = bot:getArg("site")
  local only = bot:getArg("term")
  local page = glossaryData.getPage(bot:getArg("page"))
  local data = glossaryData.readPuzzleFile(site, page.name)
  local filmed = 0

  for _, term in ipairs(glossaryData.readEntries(site, page.name)) do
    local puzzle = (not only or term.id == only) and term.clip and glossaryData.loadPuzzle(data, term.id)
    if puzzle and puzzle.solution then
      local inputs = InputCompression.decompressInputString2(puzzle.solution)
        .. string.rep(KeyDataEncoding.idle, term.clip.tail or demoMatch.DEFAULT_TAIL)
      local directory = "capture/" .. page.name .. "/" .. term.id
      -- a shorter film than the last would otherwise leave the old one's last frames behind it
      for _, name in ipairs(love.filesystem.getDirectoryItems(directory)) do
        love.filesystem.remove(directory .. "/" .. name)
      end
      local frames
      quietLogging.runQuietly(function()
        local match = demoMatch.start(puzzle, term.clip)
        local stack = matchStacks.getPlayerStack(match)
        local displacement = stack.engine.displacement
        local watcher = demoMatch.watch(stack.engine)
        -- the telegraph above the board as the game draws it, and the stop time and health bars
        -- beside it only for a term about them
        local withMultibar = term.clip.multibar == true
        frames = filming.record(match, inputs, directory, {withMultibar = withMultibar, withTelegraph = true, withEndFrame = true})
        -- where the board's cells are in a frame, so a clip can be cropped to rows rather than
        -- pixels, and what happened on which frame, so a caption can be timed to it
        love.filesystem.write(directory .. "/frame.json", json.encode({
          scale = stack.gfxScale,
          panelX = stack.panelOriginXOffset,
          panelY = stack.panelOriginYOffset,
          above = filming.getSpaceAbove(filming.findSender(match, stack)),
          left = filming.getSpaceLeft(stack, withMultibar),
          displacement = displacement,
          events = watcher.events,
        }))
      end)
      bot:log(string.format("%s: %d frames", term.id, frames))
      filmed = filmed + 1
    end
  end

  bot:log("frames written under " .. love.filesystem.getSaveDirectory() .. "/capture/" .. page.name)
  if filmed == 0 then
    bot:fail("no term " .. (only and ("named " .. only .. " ") or "") .. "has a solved demo to film")
  end
end
