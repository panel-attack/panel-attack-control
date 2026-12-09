--- Photograph a menu screen over the main menu, on a level with a pane of setting rows, before and after entering the pane
--- Builds a MenuScreen like the new menu's Settings, with General's settings in the pane, photographs it with General
--- selected, enters the pane and photographs it again. For comparing the screen with the menu branch's shots before
--- the main menu uses it.
local inputManager = require("client.src.inputManager")
local ui = require("client.src.ui")
local Layout = require("client.src.ui.Layout")

---@param bot ScriptBot
return function(bot)
  bot:waitForScene("MainMenuScene", 600)
  local scenes = GAME.navigationStack.scenes
  local root = scenes[#scenes].uiRoot
  local cover = ui.UiElement({layoutRules = {sizing = Layout.fixedSize(1280, 720), floating = {attachTo = "parent"}}})
  root:addChild(cover)

  local setting = {fps = false, info = true, analytics = true, replays = "name"}
  local function toggle(title, key)
    return {title = title, setting = {kind = "toggle", get = function() return setting[key] end,
                                      set = function(value) setting[key] = value end}}
  end
  local general = {title = "General", rows = {
    toggle("Show FPS", "fps"),
    toggle("Show informations during gameplay", "info"),
    toggle("Enable analytics", "analytics"),
    {title = "Save replays publicly", setting = {kind = "choice", get = function() return setting.replays end,
                                                set = function(value) setting.replays = value end,
                                                choices = {{value = "name", text = "With my name", translate = false},
                                                           {value = "anonymous", text = "Anonymously", translate = false}}}},
  }}
  local settings = {title = "Settings", rows = {
    {icon = "settings", title = "General", subtitle = "FPS, in-game info, analytics, replays", pane = general},
    {icon = "graphics", title = "Graphics", subtitle = "Theme, scale, effects"},
    {icon = "graphics", title = "Fullscreen", subtitle = "Switch with Alt+Enter too"},
    {icon = "audio", title = "Audio", subtitle = "Volume and music"},
    {icon = "controls", title = "Controls", subtitle = "Keys and controllers"},
    {icon = "singlePlayer", title = "Profile", subtitle = "Your name"},
    {icon = "language", title = "Language", subtitle = "The language of the game"},
    {icon = "about", title = "About", subtitle = "Credits and licences"},
  }}
  local home = {title = "Panel Attack", rows = {{icon = "settings", title = "Settings", level = settings}}}
  local screen = ui.MenuScreen({rootLevel = home, translate = false})
  cover:addChild(screen)
  screen:openLevel(settings)
  inputManager.lastDeviceKind = "keyboard"

  bot:wait(60)
  bot:shot("generalPreviewed")
  screen:openRow(settings.rows[1])
  bot:wait(60)
  bot:shot("generalEntered")
  bot:quit()
end
