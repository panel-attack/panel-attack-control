-- KeyDataEncoding builds its alphabet with procat, which the game defines as a global in
-- common/lib/util. Requiring it here is what the game does, so the test reads the real encoding
-- rather than a stand-in for it.
require("common.lib.util")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local cpuFilm = require("tools.panelAttackControlRuntime.scripts.cpu.cpuFilm")

-- A mission's name becomes a directory name. Every mission carries the puzzle set prefix, which
-- says nothing about which puzzle it is and only makes the directories harder to tell apart.
assert(cpuFilm.toSlug("puzzle_set_name_mission") == "mission", "the puzzle set prefix is dropped")
assert(cpuFilm.toSlug("Tier 3: Chains") == "Tier-3-Chains", "a run of anything but letters and digits is one dash")
assert(cpuFilm.toSlug("!leading and trailing!") == "leading-and-trailing", "a name neither starts nor ends with a dash")

-- Only the frames the swap button was down on are decisions; everything else is the cursor
-- travelling, and a film of a version standing still is what those frames look like.
local idle, swap = KeyDataEncoding.idle, KeyDataEncoding.swap
assert(#cpuFilm.listSwapFrames(idle .. idle .. idle) == 0, "a line that never swaps has no decisions")
local frames = cpuFilm.listSwapFrames(idle .. swap .. idle .. swap)
assert(#frames == 2 and frames[1] == 2 and frames[2] == 4, "the swap frames are counted from one")

-- A swap pressed on the same frame as a direction is a single encoded value with both bits set, and
-- is still a decision: missing it drops exactly the frames where the version was doing two things.
local both = KeyDataEncoding.base64encode[1 + 2 + 16]
local combined = cpuFilm.listSwapFrames(idle .. both)
assert(#combined == 1 and combined[1] == 2, "a swap that moves at the same time is a decision")
