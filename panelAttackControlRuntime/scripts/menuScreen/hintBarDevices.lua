--- Check that the navigation stack's one hint bar follows the device the player used last, on Settings
--- Opens Settings, then presses a button of a controller the first configuration binds back and open to, then a key, then moves
--- the mouse. The bar has to name the controller's buttons, then keys, then hide. A windowless run has no controller plugged in,
--- so the controller's press is the one a joystick event makes, given to the input manager directly.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local inputManager = require("client.src.inputManager")
local UIKeyPress = require("client.src.input.UIKeyPress")

-- a controller no joystick is plugged in for, so the bar names its buttons by their numbers
local CONTROLLER = "hintBarLiveGuid:1:"
local SETTLE_FRAMES = 10

-- Returns what the bar shows, for the log: its draw state and each shown hint's action and buttons
---@param bar table the HintBar
---@return string
local function describe(bar)
  local parts = {"state=" .. bar:getCurrentDrawState()}
  for _, hint in ipairs(bar.hints) do
    if hint.isVisible then
      local names = {}
      for i, glyph in ipairs(hint.glyphs) do
        names[i] = glyph.label.text .. "(" .. glyph:getCurrentDrawState() .. ")"
      end
      parts[#parts + 1] = hint.action .. ":" .. table.concat(names, "+")
    end
  end
  return table.concat(parts, " ")
end

-- Returns the hints the bar shows and whether every glyph of them is drawn in the state
---@param bar table the HintBar
---@param glyphState string
---@return integer shownHints
---@return boolean isEveryGlyphInState
local function countShownHints(bar, glyphState)
  local shown, isEveryGlyphInState = 0, true
  for _, hint in ipairs(bar.hints) do
    if hint.isVisible then
      shown = shown + 1
      for _, glyph in ipairs(hint.glyphs) do
        isEveryGlyphInState = isEveryGlyphInState and glyph:getCurrentDrawState() == glyphState
      end
    end
  end
  return shown, isEveryGlyphInState
end

---@param bot ScriptBot
return function(bot)
  menus.waitForMainMenu(bot)
  local bar = GAME.navigationStack.hintBar
  if not bar then
    bot:fail("this checkout's navigation stack has no hint bar")
  end
  menus.openRows(bot, {"menu_settings"})
  bot:wait(SETTLE_FRAMES)
  bot:log("obs settings after the keyboard opened it: " .. describe(bar))

  local configuration = inputManager.inputConfigurations[1]
  local selectKey, backKey = UIKeyPress.SELECT.keyName, UIKeyPress.BACK.keyName
  local savedSelect, savedBack = configuration[selectKey], configuration[backKey]
  configuration[selectKey], configuration[backKey] = CONTROLLER .. "3", CONTROLLER .. "4"
  inputManager:updateKeyMaps()
  local ok, err = pcall(function()
    -- a button the configuration's controller has but binds to nothing, so the press does nothing on Settings
    inputManager:pressControllerKey(CONTROLLER .. "9")
    bot:wait(2)
    -- what a joystick's release does to the button's key
    inputManager.allKeys.isUp[CONTROLLER .. "9"] = 1
    bot:wait(SETTLE_FRAMES)
    bot:takeShot("controller")
    bot:log("obs settings after a controller's button: " .. describe(bar))
    local shown, isController = countShownHints(bar, "controllerButton")
    if bar:getCurrentDrawState() ~= "default" or shown ~= 2 or not isController then
      bot:fail("after a controller's button the bar should name its back and open buttons: " .. describe(bar))
    end
    if bar.hints[1].glyphs[1].label.text ~= "4" or bar.hints[2].glyphs[1].label.text ~= "3" then
      bot:fail("the bar should name the configuration's back button 4 and open button 3: " .. describe(bar))
    end
  end)
  configuration[selectKey], configuration[backKey] = savedSelect, savedBack
  inputManager:updateKeyMaps()
  if not ok then
    error(err, 0)
  end

  bot:tap("down", SETTLE_FRAMES)
  bot:takeShot("keyboard")
  bot:log("obs settings after a key: " .. describe(bar))
  local shown, isKeys = countShownHints(bar, "keycap")
  if bar:getCurrentDrawState() ~= "default" or shown ~= 2 or not isKeys then
    bot:fail("after a key the bar should name the keys for back and open: " .. describe(bar))
  end

  love.event.push("mousemoved", 200, 200, 5, 5, false)
  bot:wait(SETTLE_FRAMES)
  bot:takeShot("mouse")
  bot:log("obs settings after the mouse moved: " .. describe(bar))
  shown = countShownHints(bar, "keycap")
  if bar:getCurrentDrawState() ~= "hidden" or shown ~= 0 then
    bot:fail("after the mouse the bar should hide: " .. describe(bar))
  end
  bot:log("the bar named the controller's buttons, then the keys, then hid for the mouse")
end
