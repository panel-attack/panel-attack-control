--- Photograph the new menu's parts laid out like the menu screen over the main menu
--- Puts a top bar, rows of each kind, a focused preview pane, a scroll chevron and a hint bar in each button style on the
--- main menu's root, lets the selected row's animation run, and photographs it. For checking how the parts draw before
--- a screen uses them.
local inputManager = require("client.src.inputManager")
local ui = require("client.src.ui")

---@param bot ScriptBot
return function(bot)
  bot:waitForScene("MainMenu", 600)
  local scenes = GAME.navigationStack.scenes
  local root = scenes[#scenes].uiRoot
  local cover = ui.UiElement({layoutRules = {width = 1280, height = 720, attach = {point = "topLeft"}}})
  root:addChild(cover)

  local bar = ui.TopBar({})
  bar:setPath({"mm_options", "op_general"})
  bar:setLayoutRule("width", 1200)
  bar:setLayoutRule("height", 52)
  bar:setLayoutRule("attach", {point = "topLeft", x = 40, y = 18})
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
    row:setLayoutRule("width", 470)
    row:setLayoutRule("attach", {point = "topLeft", x = 40, y = 86 + (i - 1) * 78})
    cover:addChild(row)
  end
  rows[1]:setSelected(true)
  rows[2]:setOpened(true)

  local chevron = ui.ScrollChevron({menu = {hasHiddenItems = function(_, _) return true end}, direction = "down"})
  chevron:setLayoutRule("width", 48)
  chevron:setLayoutRule("height", 16)
  chevron:setLayoutRule("attach", {point = "topLeft", x = 251, y = 634})
  cover:addChild(chevron)
  local upChevron = ui.ScrollChevron({menu = {hasHiddenItems = function(_, _) return true end}, direction = "up"})
  upChevron:setLayoutRule("width", 48)
  upChevron:setLayoutRule("height", 16)
  upChevron:setLayoutRule("attach", {point = "topLeft", x = 251, y = 66})
  cover:addChild(upChevron)

  local pane = ui.PreviewPane({})
  pane:setContent({eyebrow = "NEW", title = "Single Player", body = "Play on your own, against the clock, the CPU or a puzzle. This line runs on to show the body wrapping inside the pane.", translate = false})
  pane:setFocused(true)
  pane:setLayoutRule("width", 704)
  pane:setLayoutRule("height", 470)
  pane:setLayoutRule("attach", {point = "topLeft", x = 536, y = 86})
  cover:addChild(pane)

  local styles = {"keyboard", "xbox", "playstation", "switch", "unknown"}
  for i, style in ipairs(styles) do
    local hints = ui.HintBar({})
    hints:setActions({"back", "open"})
    hints.updateSelf = function(_, _) end
    hints:showStyle(style)
    hints:setLayoutRule("width", 704)
    hints:setLayoutRule("attach", {point = "topLeft", x = 536, y = 720 - i * 52})
    if i > 1 then
      hints:setLayoutRule("height", 48)
    end
    cover:addChild(hints)
  end
  inputManager.lastDeviceKind = "keyboard"

  bot:wait(90)
  bot:shot("menuParts")
  bot:quit()
end
