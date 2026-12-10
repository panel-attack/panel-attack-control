local json = require("common.lib.dkjson")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")

-- Records which localization keys each screenshot shows and where, for the translation audit. While recording, every loc call
-- is remembered with the text it returned. A shot then lists the visible labels that translate a key, the visible labels whose
-- text holds a remembered translation (text translated before it reached the label, as a replay's subtitle is), and the keys
-- of text drawn without a label while the shot was drawn (as a game's HUD and result are): those translated during the draw and
-- those whose remembered translation the drawn text holds.
local TranslationUses = {
  isRecording = false,
  -- the capture's step the next shot is taken at, recorded with it so the same step's shots can be matched across languages
  shotStep = nil,
}

-- the shortest translation matched inside a label's text, in characters; shorter ones, such as a lone letter, match by chance
local SHORTEST_MATCHED_TEXT = 2

-- Returns whether the translation is worth looking for inside a longer text: at least two characters, one of them a letter, where
-- any character outside ASCII, as in Japanese or Thai, counts as a letter
---@param translated string
---@return boolean
local function isMatchedInsideText(translated)
  -- a UTF-8 character is one byte below 128 or 192 and up, followed by its continuation bytes from 128 to 191
  local characterCount = #translated:gsub("[\128-\191]", "")
  return characterCount >= SHORTEST_MATCHED_TEXT and translated:find("[%a\192-\255]") ~= nil
end

---@class TranslationUse
---@field key string
---@field rect number[]? x, y, width and height on the canvas; nil for text drawn without a label
---@field how "label"|"text"|"draw" a label translating the key, a label whose text holds its translation, or drawn text

---@class TranslationShot
---@field file string the shot's file name in the capture folder
---@field scene string the scene on top when it was taken
---@field uses TranslationUse[]
---@field step integer? the capture's step it was taken at, the same step in every language

local originalLoc
local originalPrint, originalPrintf
-- each key's translations returned while recording, by the translated text
local keysByText = {}
-- the keys translated and the texts drawn since the current shot started drawing, nil outside a shot
local drawnKeys, drawnTexts
-- the keys translated and the texts drawn since watchFrame, nil when nothing watches
local watchedKeys, watchedTexts
---@type TranslationShot[]
local shots = {}
-- the folder whose shots are recorded; shots a script's helpers take elsewhere, such as a result screen's, are not
local captureDirectory

-- Remembers the key and the text loc returned for it
---@param key string
---@param text string
local function remember(key, text)
  if type(key) ~= "string" or type(text) ~= "string" then
    return
  end
  local keys = keysByText[text]
  if not keys then
    keys = {}
    keysByText[text] = keys
  end
  keys[key] = true
  if drawnKeys then
    drawnKeys[key] = true
  end
  if watchedKeys then
    watchedKeys[key] = true
  end
end

-- Remembers the translations filled into the text as shown with it, so a short one, such as a Japanese weekday in a date, is
-- found where the text is although it is too short to look for alone. Only values with a letter count.
---@param text string the translation the values were filled into
---@param ... any the values filled in
local function rememberFilledIn(text, ...)
  if type(text) ~= "string" then
    return
  end
  for i = 1, select("#", ...) do
    local value = select(i, ...)
    -- a value without a letter, such as an hour, could be any number that happens to equal a translation
    local keys = type(value) == "string" and value:find("[%a\192-\255]") and keysByText[value]
    if keys and text:find(value, 1, true) then
      for key in pairs(keys) do
        remember(key, text)
      end
    end
  end
end

-- Remembers the text as a translation of the key, for a translation the game reads without loc, as the language list reads each
-- language's name
---@param key string
---@param text string
function TranslationUses.rememberTranslation(key, text)
  remember(key, text)
end

-- Returns the text love.graphics.print or printf was given, joining the strings of a colored text
---@param text string|table
---@return string?
local function toPlainText(text)
  if type(text) == "string" then
    return text
  elseif type(text) == "table" then
    local parts = {}
    for _, part in ipairs(text) do
      if type(part) == "string" then
        parts[#parts + 1] = part
      end
    end
    return table.concat(parts)
  end
end

-- Remembers the text drawn for the shot being drawn and the frame being watched
---@param text string|table
local function rememberDrawnText(text)
  if not drawnTexts and not watchedTexts then
    return
  end
  local plain = toPlainText(text)
  if plain and plain ~= "" then
    if drawnTexts then
      drawnTexts[plain] = true
    end
    if watchedTexts then
      watchedTexts[plain] = true
    end
  end
end

-- Starts remembering every loc call and recording the shots taken into the folder, clearing what earlier recordings collected
---@param directory string
function TranslationUses.start(directory)
  keysByText, shots, captureDirectory = {}, {}, directory
  drawnKeys, drawnTexts, watchedKeys, watchedTexts = nil, nil, nil, nil
  if not originalLoc then
    originalLoc = loc
    loc = function(key, ...)
      local text = originalLoc(key, ...)
      remember(key, text)
      rememberFilledIn(text, ...)
      return text
    end
  end
  if not originalPrint then
    originalPrint, originalPrintf = love.graphics.print, love.graphics.printf
    love.graphics.print = function(text, ...)
      rememberDrawnText(text)
      return originalPrint(text, ...)
    end
    love.graphics.printf = function(text, ...)
      rememberDrawnText(text)
      return originalPrintf(text, ...)
    end
  end
  TranslationUses.isRecording = true
end

-- Stops remembering loc calls and drawn text, and puts the game's loc and love's print back
function TranslationUses.stop()
  if originalLoc then
    loc = originalLoc
    originalLoc = nil
  end
  if originalPrint then
    love.graphics.print, love.graphics.printf = originalPrint, originalPrintf
    originalPrint, originalPrintf = nil, nil
  end
  TranslationUses.isRecording = false
end

-- Returns whether the element and every element it is in are visible
---@param element UiElement
---@return boolean
local function isShown(element)
  while element do
    if element.isVisible == false then
      return false
    end
    element = element.parent
  end
  return true
end

-- Returns the part of the element's rect on the canvas that every element clipping it and the canvas leave showing, nil when
-- none of it shows
---@param element UiElement
---@param canvasWidth number
---@param canvasHeight number
---@return number[]?
local function getShownRect(element, canvasWidth, canvasHeight)
  local x, y = element:getScreenPos()
  local left, top = x, y
  local right, bottom = x + element.layoutRect.width, y + element.layoutRect.height
  left, top, right, bottom = math.max(left, 0), math.max(top, 0), math.min(right, canvasWidth), math.min(bottom, canvasHeight)
  local ancestor = element.parent
  while ancestor do
    local clip = ancestor.layoutRules and ancestor.layoutRules.clip
    if clip and ancestor.layoutRect then
      local ax, ay = ancestor:getScreenPos()
      if clip.horizontal then
        left, right = math.max(left, ax), math.min(right, ax + ancestor.layoutRect.width)
      end
      if clip.vertical then
        top, bottom = math.max(top, ay), math.min(bottom, ay + ancestor.layoutRect.height)
      end
    end
    ancestor = ancestor.parent
  end
  if right - left < 1 or bottom - top < 1 then
    return nil
  end
  return {left, top, right - left, bottom - top}
end

-- Returns the keys whose remembered translations the text holds, as they are or with their line breaks as spaces, the text
-- itself first
---@param text string
---@return string[]
local function findKeysInText(text)
  local found = {}
  local exact = keysByText[text]
  if exact then
    for key in pairs(exact) do
      found[#found + 1] = key
    end
    return found
  end
  for translated, keys in pairs(keysByText) do
    -- a text may put a translation of several lines on one line, as the lobby's note does
    if isMatchedInsideText(translated)
       and (text:find(translated, 1, true) or text:find((translated:gsub("\n", " ")), 1, true)) then
      for key in pairs(keys) do
        found[#found + 1] = key
      end
    end
  end
  table.sort(found)
  return found
end

-- Adds the uses of the visible labels under the element
---@param element UiElement
---@param uses TranslationUse[]
---@param canvasWidth number
---@param canvasHeight number
local function addLabelUses(element, uses, canvasWidth, canvasHeight)
  if element.isVisible == false then
    return
  end
  local isLabel = type(element.shownText) == "string" and type(element.text) == "string"
  if isLabel and element.text ~= "" and element.layoutRect then
    local rect = getShownRect(element, canvasWidth, canvasHeight)
    if rect then
      if element.translate then
        uses[#uses + 1] = {key = element.text, rect = rect, how = "label"}
      else
        for _, key in ipairs(findKeysInText(element.shownText)) do
          uses[#uses + 1] = {key = key, rect = rect, how = "text"}
        end
      end
    end
  end
  for _, child in ipairs(element.children or {}) do
    addLabelUses(child, uses, canvasWidth, canvasHeight)
  end
end

-- Returns the uses on the game's screen as it stands: its visible labels' keys
---@return TranslationUse[]
function TranslationUses.listVisibleUses()
  local uses = {}
  local root = GAME and GAME.uiRoot
  if root and isShown(root) then
    root:layOut()
    local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
    addLabelUses(root, uses, canvasWidth, canvasHeight)
  end
  return uses
end

-- Returns the keys of text drawn without a label: the keys translated while drawing, and those whose translations the drawn texts
-- that no visible label shows hold
---@param keys table<string, boolean> the keys translated while drawing
---@param texts table<string, boolean> the texts drawn
---@param labelTexts table<string, boolean> the texts the visible labels show
---@return table<string, boolean>
local function findUnlabeledDrawnKeys(keys, texts, labelTexts)
  local found = {}
  for key in pairs(keys) do
    found[key] = true
  end
  for text in pairs(texts) do
    if not labelTexts[text] then
      for _, key in ipairs(findKeysInText(text)) do
        found[key] = true
      end
    end
  end
  return found
end

-- Returns the texts the visible labels under the game's root show
---@return table<string, boolean>
local function getVisibleLabelTexts()
  local texts = {}
  local function add(element)
    if element.isVisible == false then
      return
    end
    if type(element.shownText) == "string" then
      texts[element.shownText] = true
    end
    for _, child in ipairs(element.children or {}) do
      add(child)
    end
  end
  if GAME and GAME.uiRoot then
    add(GAME.uiRoot)
  end
  return texts
end

-- Starts collecting the keys translated and the texts drawn while a shot draws the game
function TranslationUses.beginShot()
  drawnKeys, drawnTexts = {}, {}
end

-- Starts collecting the keys translated and the texts drawn until watchedDrawnKeys, to tell what a frame drew without a label
function TranslationUses.watchFrame()
  watchedKeys, watchedTexts = {}, {}
end

-- Returns the keys of text drawn without a label since watchFrame and stops watching
---@return string[]
function TranslationUses.endFrameWatch()
  local found = findUnlabeledDrawnKeys(watchedKeys or {}, watchedTexts or {}, getVisibleLabelTexts())
  watchedKeys, watchedTexts = nil, nil
  local keys = {}
  for key in pairs(found) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  return keys
end

-- Records the shot written to the path with the uses on screen and the keys of text drawn without a label that no label shows
---@param path string?
function TranslationUses.endShot(path)
  local keys, texts = drawnKeys or {}, drawnTexts or {}
  drawnKeys, drawnTexts = nil, nil
  if not path or path:sub(1, #captureDirectory + 1) ~= captureDirectory .. "/" then
    return
  end
  local uses = TranslationUses.listVisibleUses()
  local shown = {}
  for _, use in ipairs(uses) do
    shown[use.key] = true
  end
  local drawnOnly = {}
  for key in pairs(findUnlabeledDrawnKeys(keys, texts, getVisibleLabelTexts())) do
    if not shown[key] then
      drawnOnly[#drawnOnly + 1] = key
    end
  end
  table.sort(drawnOnly)
  for _, key in ipairs(drawnOnly) do
    uses[#uses + 1] = {key = key, how = "draw"}
  end
  local stack = GAME.navigationStack
  local scene = stack and stack.scenes and stack.scenes[#stack.scenes]
  shots[#shots + 1] = {file = path:match("[^/]*$"), scene = sceneNames.getName(scene) or "?", uses = uses, step = TranslationUses.shotStep}
  TranslationUses.shotStep = nil
end

-- Writes the shots recorded so far into index.json in the folder, with the language and the canvas's size they were taken at
---@param directory string
---@param language string
function TranslationUses.writeIndex(directory, language)
  local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
  local file = assert(io.open(directory .. "/index.json", "w"))
  file:write(json.encode({language = language, canvas = {width = canvasWidth, height = canvasHeight}, shots = shots}))
  file:close()
end

return TranslationUses
