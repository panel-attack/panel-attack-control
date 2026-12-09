--- Photograph the new menu's parts laid out like the menu screen over the main menu
--- Puts a top bar, rows of each kind, a focused preview pane, a scroll chevron and a hint bar in each button style on the
--- main menu's root, lets the selected row's animation run, and photographs it. For checking how the parts draw before
--- a screen uses them.
local inputManager = require("client.src.inputManager")
local ui = require("client.src.ui")
local Layout = require("client.src.ui.Layout")

-- Pins the element at a point of the cover, out of its flow, at a fixed width and a fixed height or the height it fits
---@param element table
---@param x number
---@param y number
---@param width number
---@param height number?
local function place(element, x, y, width, height)
  element:setLayoutRule("floating", {attachTo = "parent", offset = {x = x, y = y}})
  element:setLayoutRule("sizing", {width = Layout.fixed(width), height = height and Layout.fixed(height) or nil})
end

---@param bot ScriptBot
return function(bot)
  bot:waitForScene("MainMenuScene", 600)
  local scenes = GAME.navigationStack.scenes
  local root = scenes[#scenes].uiRoot
  local cover = ui.UiElement({layoutRules = {sizing = Layout.fixedSize(1280, 720), floating = {attachTo = "parent"}}})
  root:addChild(cover)

  local bar = ui.TopBar({})
  bar:setPath({"mm_options", "op_general"})
  place(bar, 40, 18, 1200, 52)
  cover:addChild(bar)

  local setting = {fps = false, volume = 40, replays = "name"}
  local rows = {
    ui.MenuRow({icon = "singlePlayer", title = "Single Player", subtitle = "Play on your own", translate = false}),
    ui.MenuRow({icon = "settings", title = "Settings", subtitle = "Controls, display, audio and more", translate = false}),
    ui.ToggleRow({title = "Show FPS", translate = false, get = function() return setting.fps end,
                  set = function(value) setting.fps = value end}),
    ui.ToggleRow({title = "Enable analytics", translate = false, get = function() return true end, set = function(_) end}),
    ui.SliderRow({title = "Music volume", translate = false, min = 0, max = 100, step = 5,
                  get = function() return setting.volume end, set = function(value) setting.volume = value end}),
    ui.ChoiceRow({title = "Save replays publicly", translate = false, get = function() return setting.replays end,
                  set = function(value) setting.replays = value end,
                  choices = {{value = "name", text = "With my name", translate = false}, {value = "anonymous", text = "Anonymously", translate = false}}}),
    ui.MenuRow({title = "A row whose title is far too long to fit in the row it sits in", translate = false}),
  }
  for i, row in ipairs(rows) do
    place(row, 40, 86 + (i - 1) * 78, 470)
    cover:addChild(row)
  end
  rows[1]:setSelected(true)
  rows[2]:setOpened(true)

  local chevron = ui.ScrollChevron({menu = {hasHiddenItems = function(_, _) return true end}, direction = "down"})
  place(chevron, 251, 634, 48, 16)
  cover:addChild(chevron)
  local upChevron = ui.ScrollChevron({menu = {hasHiddenItems = function(_, _) return true end}, direction = "up"})
  place(upChevron, 251, 66, 48, 16)
  cover:addChild(upChevron)

  local pane = ui.PreviewPane({})
  pane:setContent({eyebrow = "NEW", title = "Single Player", body = "Play on your own, against the clock, the CPU or a puzzle. This line runs on to show the body wrapping inside the pane.", translate = false})
  pane:setFocused(true)
  place(pane, 536, 86, 704, 470)
  cover:addChild(pane)

  local styles = {"keyboard", "xbox", "playstation", "switch", "unknown"}
  for i, style in ipairs(styles) do
    local hints = ui.HintBar({})
    hints:setActions({"back", "open"})
    hints.updateSelf = function(_, _) end
    hints:showStyle(style)
    place(hints, 536, 720 - i * 52, 704, i > 1 and 48 or nil)
    cover:addChild(hints)
  end
  inputManager.lastDeviceKind = "keyboard"

  bot:wait(90)
  bot:shot("menuParts")
  bot:quit()
end
