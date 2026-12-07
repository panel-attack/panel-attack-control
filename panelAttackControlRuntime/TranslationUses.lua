local json = require("common.lib.dkjson")

-- Records which localization keys each screenshot shows and where, for the translation audit. While recording, every loc call
-- is remembered with the text it returned. A shot then lists the visible labels that translate a key, the visible labels whose
-- text holds a remembered translation (text translated before it reached the label, as a replay's subtitle is), and the keys
-- translated while the shot was drawn (text drawn without a label, as a game's HUD is).
local TranslationUses = {
  isRecording = false,
}

-- the shortest translation matched inside a label's text; shorter ones, such as a lone letter, match by chance
local SHORTEST_MATCHED_TEXT = 2

---@class TranslationUse
---@field key string
---@field rect number[]? x, y, width and height on the canvas; nil for text drawn without a label
---@field how "label"|"text"|"draw" a label translating the key, a label whose text holds its translation, or drawn text

---@class TranslationShot
---@field file string the shot's file name in the capture folder
---@field scene string the scene on top when it was taken
---@field uses TranslationUse[]

local originalLoc
-- each key's translations returned while recording, by the translated text
local keysByText = {}
-- the keys translated since the current shot started drawing, nil outside a shot
local drawnKeys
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
end

-- Starts remembering every loc call and recording the shots taken into the folder, clearing what earlier recordings collected
---@param directory string
function TranslationUses.start(directory)
  keysByText, shots, drawnKeys, captureDirectory = {}, {}, nil, directory
  if not originalLoc then
    originalLoc = loc
    loc = function(key, ...)
      local text = originalLoc(key, ...)
      remember(key, text)
      return text
    end
  end
  TranslationUses.isRecording = true
end

-- Stops remembering loc calls and puts the game's loc back
function TranslationUses.stop()
  if originalLoc then
    loc = originalLoc
    originalLoc = nil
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
local function shownRect(element, canvasWidth, canvasHeight)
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

-- Returns the keys whose remembered translations the text holds, the text itself first
---@param text string
---@return string[]
local function keysInText(text)
  local found = {}
  local exact = keysByText[text]
  if exact then
    for key in pairs(exact) do
      found[#found + 1] = key
    end
    return found
  end
  for translated, keys in pairs(keysByText) do
    if #translated >= SHORTEST_MATCHED_TEXT and translated:find("%a") and text:find(translated, 1, true) then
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
    local rect = shownRect(element, canvasWidth, canvasHeight)
    if rect then
      if element.translate then
        uses[#uses + 1] = {key = element.text, rect = rect, how = "label"}
      else
        for _, key in ipairs(keysInText(element.shownText)) do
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
function TranslationUses.visibleUses()
  local uses = {}
  local root = GAME and GAME.uiRoot
  if root and isShown(root) then
    root:layOut()
    local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
    addLabelUses(root, uses, canvasWidth, canvasHeight)
  end
  return uses
end

-- Starts collecting the keys translated while a shot draws the game
function TranslationUses.beginShot()
  drawnKeys = {}
end

-- Records the shot written to the path with the uses on screen and the keys translated while it was drawn that no label shows
---@param path string?
function TranslationUses.endShot(path)
  local drawn = drawnKeys or {}
  drawnKeys = nil
  if not path or path:sub(1, #captureDirectory + 1) ~= captureDirectory .. "/" then
    return
  end
  local uses = TranslationUses.visibleUses()
  local shown = {}
  for _, use in ipairs(uses) do
    shown[use.key] = true
  end
  local drawnOnly = {}
  for key in pairs(drawn) do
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
  shots[#shots + 1] = {file = path:match("[^/]*$"), scene = scene and scene.name or "?", uses = uses}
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
