local TranslationUses = require("tools.panelAttackControlRuntime.TranslationUses")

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
  return TranslationUses.watchedDrawnKeys()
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

testTranslationsJoinedInADrawnTextAreAllFound()
testAJapaneseTranslationIsFoundInsideADrawnText()
testALoneCharacterIsNotLookedForInsideAText()
