local TranslationUses = require("tools.panelAttackControlRuntime.TranslationUses")
local json = require("common.lib.dkjson")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- Returns whether the list holds the key
---@param keys string[]
---@param key string
---@return boolean
local function holds(keys, key)
  for _, listed in ipairs(keys) do
    if listed == key then
      return true
    end
  end
  return false
end

-- Returns the keys of the text drawn with love's printf while recording, as a frame drawing it would give them
---@param text string
---@return string[]
local function keysOfDrawn(text)
  TranslationUses.watchFrame()
  love.graphics.printf(text, 0, 0, 1280, "center")
  return TranslationUses.endFrameWatch()
end

-- A result or heading is drawn as one text joining translations, as the challenge recap joins its congratulations and the
-- difficulty beaten
local function testTranslationsJoinedInADrawnTextAreAllFound()
  TranslationUses.start("/tmp/translation-uses-tests")
  local text = loc("challenge_congratulations") .. "\n" .. loc("challenge_beaten", "Breezy")
  local keys = keysOfDrawn(text)
  TranslationUses.stop()

  assert(holds(keys, "challenge_congratulations"), table.concat(keys, ", "))
  assert(holds(keys, "challenge_beaten"), table.concat(keys, ", "))
end

-- A translation without a Latin letter, as Japanese ones are, is found inside a longer text as an English one is
local function testAJapaneseTranslationIsFoundInsideADrawnText()
  TranslationUses.start("/tmp/translation-uses-tests")
  TranslationUses.rememberTranslation("rp_level", "レベル10")
  local keys = keysOfDrawn("プレイヤー1 レベル10")
  TranslationUses.stop()

  assert(holds(keys, "rp_level"), table.concat(keys, ", "))
end

-- A lone character in a translation matches inside any text by chance, so it is not looked for
local function testALoneCharacterIsNotLookedForInsideAText()
  TranslationUses.start("/tmp/translation-uses-tests")
  TranslationUses.rememberTranslation("rp_level", "秒")
  local keys = keysOfDrawn("30秒")
  TranslationUses.stop()

  assert(not holds(keys, "rp_level"), table.concat(keys, ", "))
end

-- A translation of several lines is found in a text that put it on one line, as the lobby's note does with the welcome
local function testATranslationPutOnOneLineIsFound()
  TranslationUses.start("/tmp/translation-uses-tests")
  TranslationUses.rememberTranslation("lb_user_update", "Your name was updated.\nOld name: A")
  local keys = keysOfDrawn("Your name was updated. Old name: A")
  TranslationUses.stop()

  assert(holds(keys, "lb_user_update"), table.concat(keys, ", "))
end

-- A translation filled into another, as a Japanese date takes its weekday, counts where the other is found, however short
local function testATranslationFilledIntoAnotherIsFoundWithIt()
  local languageIndex = Localization.lang_index
  for index, code in ipairs(Localization.codes) do
    if code == "JP" then
      Localization.lang_index = index
    end
  end
  TranslationUses.start("/tmp/translation-uses-tests")
  local text = loc("date_day", loc("date_weekday_short_4"), loc("date_month_short_1"), 1, 1)
  local keys = keysOfDrawn("リプレイ " .. text)
  TranslationUses.stop()
  Localization.lang_index = languageIndex

  assert(holds(keys, "date_weekday_short_4"), table.concat(keys, ", "))
  assert(holds(keys, "date_day"), table.concat(keys, ", "))
end

-- A number filled into a translation is not taken for a translation that happens to read the same, as an hour of 12 reads as
-- the clock's 12 hours
local function testANumberFilledInIsNotTakenForATranslation()
  TranslationUses.start("/tmp/translation-uses-tests")
  TranslationUses.rememberTranslation("date_clock_hours", "12")
  local text = loc("date_time", "12", "00", "PM")
  local keys = keysOfDrawn("Replay · " .. text)
  TranslationUses.stop()

  assert(not holds(keys, "date_clock_hours"), table.concat(keys, ", "))
end

-- A shot is listed with the capture's step it was taken at, which every language's capture counts the same, so the build can
-- find another language's shot of the step English shows a key at
local function testAShotIsListedWithItsStep()
  local directory = "/tmp/translation-uses-tests"
  diskFiles.makeDirectory(directory)
  TranslationUses.start(directory)
  TranslationUses.shotStep = 7
  TranslationUses.beginShot()
  TranslationUses.endShot(directory .. "/0001-MainMenuScene.png")
  TranslationUses.writeIndex(directory, "EN")
  TranslationUses.stop()
  local index = json.decode(assert(diskFiles.readFile(directory .. "/index.json")))
  os.remove(directory .. "/index.json")

  assert(index.shots[1].step == 7, tostring(index.shots[1].step))
end

testTranslationsJoinedInADrawnTextAreAllFound()
testAJapaneseTranslationIsFoundInsideADrawnText()
testALoneCharacterIsNotLookedForInsideAText()
testATranslationPutOnOneLineIsFound()
testATranslationFilledIntoAnotherIsFoundWithIt()
testANumberFilledInIsNotTakenForATranslation()
testAShotIsListedWithItsStep()
