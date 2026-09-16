-- KeyDataEncoding builds its alphabet with procat, which the game defines as a global in
-- common/lib/util. Requiring it here is what the game does, so the test measures the real
-- encoding rather than a stand-in for it.
require("common.lib.util")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local InputTranslator = require("tools.panelAttackControlRuntime.scripts.league.InputTranslator")

-- The engine takes a per frame picture of what is held; the real client takes key events, which are
-- the edges of that picture. Everything here is about turning one into the other without inventing
-- or losing an edge, because a lost release leaves a key held down for the rest of the match.
local function names(list)
  table.sort(list)
  return table.concat(list, ",")
end

local translator = InputTranslator.new()

-- Nothing held, nothing pressed
local pressed, released = translator:step(KeyDataEncoding.idle)
assert(names(pressed) == "" and names(released) == "", "idle presses nothing")

-- A direction appears: one press, no release
pressed, released = translator:step(KeyDataEncoding.left)
assert(names(pressed) == "Left", "a fresh direction is pressed")
assert(names(released) == "", "nothing was released")

-- Held across frames: the key stays down, so no further edges at all. Re-pressing every frame is
-- what makes the engine treat a hold as a stream of fresh taps, which is not what the input says.
pressed, released = translator:step(KeyDataEncoding.left)
assert(names(pressed) == "" and names(released) == "", "a held direction produces no new edge")

-- Let go: one release
pressed, released = translator:step(KeyDataEncoding.idle)
assert(names(pressed) == "", "nothing new was pressed")
assert(names(released) == "Left", "letting go releases the key")

-- Swapping while moving is a single encoded value with two bits set, and has to come out as two
-- separate keys or the swap is silently dropped.
local both = KeyDataEncoding.base64encode[1 + 2 + 16]
pressed, released = translator:step(both)
assert(names(pressed) == "Left,Swap1", "a combined input presses every action it names")

-- Changing one bit while another stays held moves only the one that changed
pressed, released = translator:step(KeyDataEncoding.swap)
assert(names(pressed) == "", "swap was already held")
assert(names(released) == "Left", "only the direction that went away is released")

-- Every action the engine understands has a name the input configuration can be asked for
local expected = {
  [KeyDataEncoding.left] = "Left",
  [KeyDataEncoding.right] = "Right",
  [KeyDataEncoding.up] = "Up",
  [KeyDataEncoding.down] = "Down",
  [KeyDataEncoding.swap] = "Swap1",
  [KeyDataEncoding.raise] = "Raise1",
}
for encoded, action in pairs(expected) do
  local fresh = InputTranslator.new()
  local down = fresh:step(encoded)
  assert(names(down) == action, encoded .. " must press " .. action)
end

-- Whatever is still held has to be releasable, or a run that ends mid press leaves the key down and
-- the next match starts with a direction stuck on.
local stuck = InputTranslator.new()
stuck:step(KeyDataEncoding.base64encode[1 + 2 + 16])
local remaining = stuck:release()
assert(names(remaining) == "Left,Swap1", "releasing lets go of everything still held")
local nothingLeft = stuck:release()
assert(names(nothingLeft) == "", "releasing twice releases nothing the second time")

-- An unknown value must not be guessed at
local ok = pcall(function()
  InputTranslator.new():step("~")
end)
assert(ok == false, "an input the encoding does not define is an error, not an idle frame")
